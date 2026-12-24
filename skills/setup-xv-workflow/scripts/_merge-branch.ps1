# Rebase an ad-hoc (non-ticket) branch onto <BranchPrefix>/<Feature> (default feat/<Feature>),
# verify in WSL under the machine-wide verification lock, and fast-forward <BranchPrefix>/<Feature>.
# Exit codes: 0 merged, 20 rebase conflict, 21 verification failed, 24 precondition, 25 unexpected, 124 lock timeout.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-z0-9]+(-[a-z0-9]+)*$')][string]$Feature,
    [Parameter(Mandatory)][ValidatePattern('^[a-z0-9][a-z0-9/_-]*$')][string]$Branch,
    [string]$Worktree = '',
    [string]$VerifyEntry = 'scripts/verify.sh',
    [ValidateRange(0, 1440)][int]$WaitMinutes = 30,
    [switch]$SkipVerify,
    [ValidatePattern('^$|^[a-z0-9-]+$')][string]$BranchPrefix = ''
)

$ErrorActionPreference = 'Stop'
$env:WSL_UTF8 = '1'
$distro = '__DISTRO__'

. "$PSScriptRoot/_worktree.ps1"
$wavesHelper = Join-Path $PSScriptRoot '_waves.ps1'
if ([System.IO.File]::Exists($wavesHelper)) {
    . $wavesHelper
}
$locker = Join-Path $PSScriptRoot '_with-lock.ps1'
$featureRoot = Join-Path $repo ".scratch/$Feature"
$featureBranch = "feat/$Feature"
$featureTree = Join-Path $repo ".worktrees/$featureBranch"

class MergeBranchExitException : System.Exception {
    [int]$Code
    MergeBranchExitException([int]$code, [string]$message) : base($message) { $this.Code = $code }
}

function Fail([int]$Code, [string]$Message) {
    throw [MergeBranchExitException]::new($Code, $Message)
}

function Resolve-BranchWorktree([string]$TargetBranch) {
    if (-not [string]::IsNullOrWhiteSpace($Worktree)) {
        return [IO.Path]::GetFullPath($Worktree)
    }
    $lines = Read-Git $repo @('worktree', 'list', '--porcelain')
    $currentPath = ''
    foreach ($line in $lines) {
        if ($line -match '^worktree\s+(.+)$') {
            $currentPath = $Matches[1].Trim()
        }
        elseif ($line -match '^branch\s+refs/heads/(.+)$') {
            if ($Matches[1].Trim() -ceq $TargetBranch) {
                return [IO.Path]::GetFullPath($currentPath)
            }
        }
    }
    Fail 24 "No checked-out worktree found for branch $TargetBranch (pass -Worktree or create one under .worktrees/)"
}

function Test-ReservedFeatureSlug([string]$RepoDir, [string]$Slug) {
    $reserved = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    [void]$reserved.Add('main')
    [void]$reserved.Add('master')
    $prevEap = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $pbLines = @(& git -C $RepoDir symbolic-ref --short HEAD 2>$null)
        if ($LASTEXITCODE -eq 0 -and $pbLines.Count -gt 0 -and -not [string]::IsNullOrWhiteSpace([string]$pbLines[0])) {
            $pb = ([string]$pbLines[0]).Trim()
            if ($pb -match '^feat/(.+)$') { [void]$reserved.Add($Matches[1]) }
            else { [void]$reserved.Add($pb) }
        }
    }
    catch { }
    finally {
        $ErrorActionPreference = $prevEap
    }
    return $reserved.Contains($Slug)
}

try {
    if (Test-ReservedFeatureSlug $repo $Feature) {
        Fail 24 "Reserved feature slug '$Feature' is forbidden (collides with primary branch)."
    }

    $wavesInfo = if (Get-Command Read-WavesFile -ErrorAction SilentlyContinue) {
        Read-WavesFile -FeatureRoot $featureRoot
    }
    else {
        [pscustomobject]@{ Exists = $false; Path = ''; Mode = 'sequential'; BranchPrefix = 'feat'; Waves = @(); ByNumber = @{}; Errors = @() }
    }
    if ($wavesInfo.Exists -and $wavesInfo.Errors.Count -gt 0) {
        Fail 24 ("Invalid waves.md: " + ($wavesInfo.Errors -join '; '))
    }

    if (-not [string]::IsNullOrWhiteSpace($BranchPrefix)) {
        if ($BranchPrefix -cnotmatch '^[a-z0-9-]+$') {
            Fail 24 "Invalid BranchPrefix '$BranchPrefix' (expected lowercase ^[a-z0-9-]+$)."
        }
        $resolvedPrefix = $BranchPrefix
    }
    elseif ($wavesInfo.PSObject.Properties['BranchPrefix'] -and -not [string]::IsNullOrWhiteSpace($wavesInfo.BranchPrefix)) {
        $resolvedPrefix = $wavesInfo.BranchPrefix
    }
    else {
        $resolvedPrefix = 'feat'
    }

    $featureBranch = if (Get-Command Get-WaveIntegrationBranch -ErrorAction SilentlyContinue) {
        Get-WaveIntegrationBranch -Feature $Feature -Mode 'sequential' -BranchPrefix $resolvedPrefix
    }
    else {
        "$resolvedPrefix/$Feature"
    }
    $featureTree = Join-Path $repo ".worktrees/$featureBranch"

    if ($Branch -ceq $featureBranch) {
        Fail 24 "Source branch cannot equal target integration branch $featureBranch"
    }
    $sourceTree = Resolve-BranchWorktree $Branch

    & $locker -Lock verification -WaitMinutes $WaitMinutes -Action {
        Assert-WorktreePath $featureTree
        Assert-WorktreePath $sourceTree
        Assert-Checkout $featureTree $featureBranch
        Assert-Checkout $sourceTree $Branch

        $featureTip = Read-Git $featureTree @('rev-parse', 'HEAD')
        if (-not (Test-Ancestor $sourceTree $featureTip 'HEAD')) {
            & git -C $sourceTree rebase $featureTip
            if ($LASTEXITCODE -ne 0) {
                $gitDir = Read-Git $sourceTree @('rev-parse', '--absolute-git-dir')
                if ((Test-Path "$gitDir/rebase-merge") -or (Test-Path "$gitDir/rebase-apply")) {
                    Read-Git $sourceTree @('rebase', '--abort')
                }
                Fail 20 'Rebase failed; inspect conflicts (stop 20)'
            }
        }

        $candidate = Read-Git $sourceTree @('rev-parse', 'HEAD')
        if ($candidate -eq $featureTip) { Fail 24 'No branch commits to integrate' }

        if (-not $SkipVerify) {
            $worktreesRoot = [IO.Path]::GetFullPath((Join-Path $repo '.worktrees'))
            $relSlot = $sourceTree.Substring($worktreesRoot.Length).TrimStart('\', '/').Replace('\', '/')
            & wsl.exe -d $distro --cd $repo --exec bash scripts/_verify-worktree.sh "branches/$relSlot" incremental $VerifyEntry
            if ($LASTEXITCODE -ne 0) { Fail 21 'Candidate verification failed (stop 21)' }
        }

        Assert-Checkout $sourceTree $Branch
        Assert-Checkout $featureTree $featureBranch
        if ((Read-Git $sourceTree @('rev-parse', 'HEAD')) -ne $candidate -or
            (Read-Git $featureTree @('rev-parse', 'HEAD')) -ne $featureTip) {
            Fail 24 'Branch tip changed during verification'
        }

        Read-Git $featureTree @('merge', '--ff-only', $candidate)
        Write-Host "Integrated $Branch ($candidate) into $featureBranch"
    }
    if ($LASTEXITCODE -eq 124) { exit 124 }
}
catch [MergeBranchExitException] {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit $_.Exception.Code
}
catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 25
}
