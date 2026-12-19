# Post-PR sync and cleanup. Run after a wave PR or final feature PR is merged on GitHub.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-z0-9]+(-[a-z0-9]+)*$')][string]$Feature,
    [Parameter(Mandatory)][ValidateRange(1, 2147483647)][int]$PullRequest,
    [ValidateRange(0, 999)][int]$Wave = 0,
    [switch]$ForceMainVerify,
    [string]$VerifyEntry = 'scripts/verify.sh',
    [ValidateRange(0, 1440)][int]$WaitMinutes = 30
)

$ErrorActionPreference = 'Stop'
$env:WSL_UTF8 = '1'
$distro = '__DISTRO__'
$wslClone = '__WSL_CLONE__' # Optional WSL git clone path, or 'none'

. "$PSScriptRoot/_worktree.ps1"
$wavesHelper = Join-Path $PSScriptRoot '_waves.ps1'
if ([System.IO.File]::Exists($wavesHelper)) {
    . $wavesHelper
}
$locker = Join-Path $PSScriptRoot '_with-lock.ps1'
$featureRoot = Join-Path $repo ".scratch/$Feature"

function Assert-NoLingeringTickets([string]$FeatureName) {
    $ticketBase = Join-Path $repo ".worktrees/$FeatureName"
    if (Test-Path -LiteralPath $ticketBase -PathType Container) {
        $lingering = @(Get-ChildItem -LiteralPath $ticketBase -Force)
        if ($lingering.Count -gt 0) {
            $names = ($lingering | ForEach-Object { $_.Name }) -join ', '
            throw "Lingering ticket worktree(s) under ${ticketBase}: $names. Clean them up before running _merge-sync.ps1."
        }
    }
}

function Remove-IntegrationBranchAndMirror {
    param(
        [Parameter(Mandatory)][string]$BranchName,
        [Parameter(Mandatory)][string]$TreePath,
        [Parameter(Mandatory)][string]$VerifySlot,
        [Parameter(Mandatory)][string]$ExpectedHeadOid,
        [switch]$RemoveTicketBaseIfEmpty
    )

    $remote = Read-Git $repo @('ls-remote', '--heads', 'origin', "refs/heads/$BranchName")
    if ($remote -and ($remote -split '\s+')[0] -ne $ExpectedHeadOid) {
        throw "Remote branch $BranchName advanced after merge"
    }
    $local = Read-Git $repo @('branch', '--list', $BranchName, '--format=%(objectname)')
    if ($local -and $local -ne $ExpectedHeadOid) {
        throw "Local branch $BranchName advanced after merge"
    }

    Assert-NoLingeringTickets $Feature

    if (Test-Path -LiteralPath $TreePath) {
        Assert-Checkout $TreePath $BranchName
        Read-Git $repo @('worktree', 'remove', $TreePath)
    }
    if ($RemoveTicketBaseIfEmpty) {
        $ticketBase = Join-Path $repo ".worktrees/$Feature"
        if (Test-Path -LiteralPath $ticketBase -PathType Container) {
            Remove-Item -LiteralPath $ticketBase -ErrorAction SilentlyContinue
        }
    }
    if ($local) {
        $registered = Read-Git $repo @('worktree', 'list', '--porcelain')
        if ($registered -ccontains "branch refs/heads/$BranchName") {
            throw "Branch $BranchName still checked out"
        }
        Read-Git $repo @('update-ref', '-d', "refs/heads/$BranchName", $ExpectedHeadOid)
    }
    if ($remote) {
        Read-Git $repo @('push', "--force-with-lease=refs/heads/$($BranchName):$($ExpectedHeadOid)", 'origin', ":$BranchName")
    }

    & wsl.exe -d $distro --cd $repo --exec bash scripts/_verify-worktree.sh $VerifySlot cleanup
    if ($LASTEXITCODE -ne 0) { throw "WSL mirror cleanup failed for $VerifySlot" }
}

function Sync-WslClone([string]$BaseBranch) {
    if ($wslClone -and $wslClone -ne 'none') {
        $cmd = "if [ -d '$wslClone/.git' ] && [ -z `"`$(git -C '$wslClone' status --porcelain)`" ] && [ `"`$(git -C '$wslClone' symbolic-ref --short HEAD)`" = '$BaseBranch' ]; then git -C '$wslClone' pull --ff-only; fi"
        & wsl.exe -d $distro --exec bash -lc $cmd
    }
}

function Mark-WaveMergedAtomic([string]$WavesPath, [int]$WaveNumber, [int]$PrNumber) {
    & $locker -Lock tracker -WaitMinutes $WaitMinutes -Action {
        Update-WaveRowStatus -WavesPath $WavesPath -Wave $WaveNumber -Status 'merged' -PrRef "#$PrNumber"
    }
    if ($LASTEXITCODE -eq 124) { throw 'Tracker lock timed out while updating waves.md' }
}

try {
    & $locker -Lock verification -WaitMinutes $WaitMinutes -Action {
        $wavesInfo = if (Get-Command Read-WavesFile -ErrorAction SilentlyContinue) {
            Read-WavesFile -FeatureRoot $featureRoot
        }
        else {
            [pscustomobject]@{ Exists = $false; Path = ''; Mode = 'sequential'; Waves = @(); ByNumber = @{}; Errors = @() }
        }
        if ($wavesInfo.Exists -and $wavesInfo.Errors.Count -gt 0) {
            throw ("Invalid waves.md: " + ($wavesInfo.Errors -join '; '))
        }

        if ($Wave -gt 0) {
            if (-not $wavesInfo.Exists) {
                throw "-Wave $Wave requires .scratch/$Feature/waves.md"
            }
            if (-not $wavesInfo.ByNumber.ContainsKey($Wave)) {
                throw "Wave $Wave is not declared in $($wavesInfo.Path)"
            }
            $activeWave = @($wavesInfo.Waves | Where-Object { $_.status -eq 'open' }) | Select-Object -First 1
            if ($null -eq $activeWave) {
                throw "All waves in $($wavesInfo.Path) are already marked merged"
            }
            if ([int]$activeWave.number -ne $Wave) {
                throw "Wave $Wave cannot be synced out of order; earliest open wave is Wave $($activeWave.number)"
            }
        }
        elseif ($wavesInfo.Exists) {
            $openWaves = @($wavesInfo.Waves | Where-Object { $_.status -eq 'open' })
            if ($wavesInfo.Mode -eq 'sequential' -and $openWaves.Count -gt 0) {
                throw "waves.md is in sequential mode with open wave(s) ($((@($openWaves | ForEach-Object { $_.number })) -join ', ')); pass -Wave $($openWaves[0].number)."
            }
            if ($wavesInfo.Mode -eq 'sub-pr' -and $openWaves.Count -gt 0) {
                throw "sub-pr feature still has open wave(s) ($((@($openWaves | ForEach-Object { $_.number })) -join ', ')); sync each wave with -Wave <N> before final closure."
            }
        }

        $url = Read-Git $repo @('config', '--get', 'remote.origin.url')
        if ($url -notmatch '^(?:https://github\.com/|git@github\.com:|ssh://git@github\.com/)([\w.-]+/[\w.-]+?)(?:\.git)?/?$') {
            throw 'Expected origin to identify a GitHub repository'
        }
        $repoName = $Matches[1]
        $raw = & gh pr view $PullRequest --repo $repoName --json state,baseRefName,headRefName,headRefOid,mergeCommit,isCrossRepository
        if ($LASTEXITCODE -ne 0) { throw 'Cannot confirm merged PR via gh' }
        $pr = $raw | ConvertFrom-Json

        # Case 1: sub-pr intermediate/final wave PR (feat/<Feature>-w<N> -> feat/<Feature>)
        if ($Wave -gt 0 -and $wavesInfo.Mode -eq 'sub-pr') {
            $parentBranch = "feat/$Feature"
            $parentTree = Join-Path $repo ".worktrees/$parentBranch"
            $waveBranch = Get-WaveIntegrationBranch -Feature $Feature -Mode 'sub-pr' -Wave $Wave
            $waveTree = Join-Path $repo ".worktrees/$waveBranch"
            $verifySlot = Get-WaveVerifySlot -Feature $Feature -Mode 'sub-pr' -Wave $Wave

            Assert-WorktreePath $parentTree
            Assert-WorktreePath $waveTree
            if ($pr.state -ne 'MERGED' -or $pr.isCrossRepository -or $pr.headRefName -cne $waveBranch -or $pr.baseRefName -cne $parentBranch -or -not $pr.mergeCommit.oid) {
                throw "PR #$PullRequest does not prove a merge of $waveBranch into $parentBranch"
            }

            Assert-Checkout $parentTree $parentBranch
            Read-Git $parentTree @('fetch', 'origin', "refs/heads/$parentBranch")
            $parentBase = Read-Git $parentTree @('rev-parse', 'FETCH_HEAD')
            if (-not (Test-Ancestor $parentTree $pr.mergeCommit.oid $parentBase) -or -not (Test-Ancestor $parentTree 'HEAD' $parentBase)) {
                throw "Feature worktree $parentTree cannot fast-forward to merged remote $parentBranch"
            }
            Read-Git $parentTree @('merge', '--ff-only', $parentBase)

            Remove-IntegrationBranchAndMirror -BranchName $waveBranch -TreePath $waveTree -VerifySlot $verifySlot -ExpectedHeadOid $pr.headRefOid
            Mark-WaveMergedAtomic -WavesPath $wavesInfo.Path -WaveNumber $Wave -PrNumber $PullRequest

            $laterOpen = @($wavesInfo.Waves | Where-Object { $_.status -eq 'open' -and $_.number -gt $Wave })
            if ($laterOpen.Count -gt 0) {
                $nextWave = [int]$laterOpen[0].number
                $nextBranch = Get-WaveIntegrationBranch -Feature $Feature -Mode 'sub-pr' -Wave $nextWave
                $nextTree = Join-Path $repo ".worktrees/$nextBranch"
                Assert-WorktreePath $nextTree
                Read-Git $repo @('worktree', 'add', '-b', $nextBranch, $nextTree, $parentBranch)
                Write-Host "merge-sync OK (sub-pr wave $Wave merged into $parentBranch as #$PullRequest; created $nextBranch for wave $nextWave)"
            }
            else {
                Write-Host "merge-sync OK (final sub-pr wave $Wave merged into $parentBranch as #$PullRequest; run features/$Feature clean and open final PR $parentBranch -> main)"
            }
            return
        }

        # Case 2 (sequential wave) & Case 3 (single-PR / final sub-pr closure): feat/<Feature> -> main
        $branch = "feat/$Feature"
        $tree = Join-Path $repo ".worktrees/$branch"
        $verifySlot = "features/$Feature"
        Assert-WorktreePath $tree

        if ($pr.state -ne 'MERGED' -or $pr.isCrossRepository -or $pr.headRefName -cne $branch -or -not $pr.mergeCommit.oid) {
            throw 'PR does not prove a merge of this feature branch'
        }

        Assert-Checkout $repo $pr.baseRefName
        $oldBaseTip = Read-Git $repo @('rev-parse', 'HEAD')
        Read-Git $repo @('fetch', 'origin', "refs/heads/$($pr.baseRefName)")
        $base = Read-Git $repo @('rev-parse', 'FETCH_HEAD')
        if (-not (Test-Ancestor $repo $pr.mergeCommit.oid $base) -or -not (Test-Ancestor $repo $oldBaseTip $base)) {
            throw 'Main working tree cannot fast-forward to merged remote base'
        }
        Read-Git $repo @('merge', '--ff-only', $base)

        $laterOpen = @()
        if ($Wave -gt 0) {
            $laterOpen = @($wavesInfo.Waves | Where-Object { $_.status -eq 'open' -and $_.number -gt $Wave })
        }
        $isIntermediateSequential = ($Wave -gt 0 -and $laterOpen.Count -gt 0)

        $runMainClean = $true
        if ($isIntermediateSequential -and -not $ForceMainVerify) {
            $revParents = @(Read-Git $repo @('rev-list', '--parents', '-n', '1', $pr.mergeCommit.oid) -split '\s+')
            $cleanSingleParentAdvance = ($revParents.Count -eq 2) -and ($revParents[1] -eq $oldBaseTip) -and ($base -eq $pr.mergeCommit.oid)
            if ($cleanSingleParentAdvance) {
                $runMainClean = $false
                Write-Host "Skipping redundant main clean verification on unchanged intermediate wave $Wave ($oldBaseTip -> $base; pass -ForceMainVerify to force)."
            }
        }

        if ($runMainClean) {
            & wsl.exe -d $distro --cd $repo --exec bash scripts/_verify-worktree.sh main clean $VerifyEntry
            if ($LASTEXITCODE -ne 0) { throw 'Clean verification on primary branch failed' }
        }

        Remove-IntegrationBranchAndMirror `
            -BranchName $branch `
            -TreePath $tree `
            -VerifySlot $verifySlot `
            -ExpectedHeadOid $pr.headRefOid `
            -RemoveTicketBaseIfEmpty:(-not $isIntermediateSequential)

        Sync-WslClone -BaseBranch $pr.baseRefName

        if ($Wave -gt 0) {
            Mark-WaveMergedAtomic -WavesPath $wavesInfo.Path -WaveNumber $Wave -PrNumber $PullRequest
            if ($laterOpen.Count -gt 0) {
                $nextWave = [int]$laterOpen[0].number
                Read-Git $repo @('worktree', 'add', '-b', $branch, $tree, $pr.baseRefName)
                Write-Host "merge-sync OK (wave $Wave merged as #$PullRequest; recreated $branch at $base for wave $nextWave)"
            }
            else {
                Write-Host "merge-sync OK (final wave $Wave merged as #$PullRequest)"
            }
        }
        else {
            Write-Host 'merge-sync OK'
        }
    }
    if ($LASTEXITCODE -eq 124) { exit 124 }
}
catch {
    Write-Error $_
    exit 1
}
