# Rebase, verify in WSL under the global verification lock, fast-forward <BranchPrefix>/<Feature>,
# and mark the ticket resolved under tracker.lock.
# Exit codes: 0 merged, 20 rebase conflict, 21 verification failed, 24 precondition, 25 unexpected, 124 lock timeout.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-z0-9]+(-[a-z0-9]+)*$')][string]$Feature,
    [Parameter(Mandatory)][ValidatePattern('^[0-9]+-[a-z0-9]+(-[a-z0-9]+)*$')][string]$Ticket,
    [string]$VerifyEntry = 'scripts/verify.sh',
    [ValidateRange(0, 1440)][int]$WaitMinutes = 30,
    [switch]$AllowUncheckedAc,
    [switch]$KeepWorktree,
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
$ticketBranch = "$Feature/$Ticket"
$featureTree = Join-Path $repo ".worktrees/$featureBranch"
$ticketTree = Join-Path $repo ".worktrees/$ticketBranch"
$issues = Join-Path $featureRoot 'issues'
$ticketFile = Join-Path $issues "$Ticket.md"
$statusPattern = '(?m)^(?:\*\*Status:\*\*|Status:)[ \t]+([a-z-]+)[ \t]*\r?$'
$wavePattern = '(?m)^(?:\*\*Wave:\*\*|Wave:)[ \t]+([^\r\n]+)'

class MergeExitException : System.Exception {
    [int]$Code
    MergeExitException([int]$code, [string]$message) : base($message) { $this.Code = $code }
}

function Fail([int]$Code, [string]$Message) {
    throw [MergeExitException]::new($Code, $Message)
}

function Read-Status([string]$Body) {
    $rows = [regex]::Matches($Body, $statusPattern)
    if ($rows.Count -ne 1) { Fail 24 'Expected exactly one Status field on ticket' }
    return $rows[0].Groups[1].Value
}

function Save-Ticket([string]$Body) {
    $temp = "$ticketFile.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        [IO.File]::WriteAllText($temp, $Body, [Text.UTF8Encoding]::new($false))
        [IO.File]::Move($temp, $ticketFile, $true)
    }
    finally {
        if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
    }
}

function Assert-Blockers([string]$Body) {
    $row = [regex]::Match($Body, '(?m)^(?:\*\*Blocked by:\*\*|Blocked by:)[ \t]*(.+?)\r?$')
    if (-not $row.Success) { Fail 24 'Missing Blocked by field on ticket' }
    $deps = $row.Groups[1].Value.Trim()
    if ($deps -match '^None\b') { return }
    foreach ($item in ($deps -split '[,，、]')) {
        $trimmed = $item.Trim()
        if ([string]::IsNullOrWhiteSpace($trimmed)) { continue }
        if ($trimmed -notmatch '(?<!\d)0*(\d+)(?!\d)') { Fail 24 "Unrecognized blocker: $trimmed" }
        $num = [int]$Matches[1]
        $files = @(Get-ChildItem -LiteralPath $issues -File -Filter '*.md' | Where-Object { $_.Name -match "^0*$num-" })
        if ($files.Count -ne 1 -or (Read-Status ([IO.File]::ReadAllText($files[0].FullName))) -ne 'resolved') {
            Fail 24 "Unresolved or missing blocker: $trimmed"
        }
    }
}

function Assert-AcceptanceCriteria([string]$Body) {
    if ($AllowUncheckedAc) { return }
    $header = ($Body -split '(?m)^##\s+Comments[ \t]*\r?$')[0]
    $unchecked = [regex]::Matches($header, '(?m)^[ \t]*-[ \t]+\[[ \t]\][ \t]+').Count
    if ($unchecked -gt 0) {
        Fail 24 "Ticket still has $unchecked unchecked Acceptance Criteria box(es). Tick completed items via scripts/_ticket.ps1 -Feature $Feature -Ticket $Ticket -Action tick-ac -AllAc (or pass -AllowUncheckedAc if intentionally deferred)."
    }
}

function Set-Done([string]$Body, [string]$Sha) {
    $body = [regex]::Replace($Body, $statusPattern, '**Status:** resolved')
    Save-Ticket ($body.TrimEnd() + [Environment]::NewLine + "- $(Get-Date -Format yyyy-MM-dd) done. Integrated $Sha." + [Environment]::NewLine)
}

function Invoke-TicketCleanup {
    if ($KeepWorktree) { return }
    $warnings = [System.Collections.Generic.List[string]]::new()
    try {
        if (Test-Path -LiteralPath $ticketTree) {
            Assert-WorktreePath $ticketTree
            & git -C $repo worktree remove $ticketTree
            if ($LASTEXITCODE -ne 0) { $warnings.Add("git worktree remove failed for $ticketTree") }
        }
    }
    catch {
        $warnings.Add("worktree removal error: $($_.Exception.Message)")
    }
    try {
        $branchExists = & git -C $featureTree branch --list $ticketBranch
        if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace(($branchExists -join ''))) {
            # Run from $featureTree so HEAD is $featureBranch and safe -d verifies ancestry against the integration branch.
            & git -C $featureTree branch -d $ticketBranch
            if ($LASTEXITCODE -ne 0) { $warnings.Add("git -C $featureTree branch -d $ticketBranch failed") }
        }
    }
    catch {
        $warnings.Add("branch deletion error: $($_.Exception.Message)")
    }
    try {
        & wsl.exe -d $distro --cd $repo --exec bash scripts/_verify-worktree.sh "tickets/$ticketBranch" cleanup
        if ($LASTEXITCODE -ne 0) { $warnings.Add("WSL mirror cleanup failed for tickets/$ticketBranch") }
    }
    catch {
        $warnings.Add("WSL mirror cleanup error: $($_.Exception.Message)")
    }
    if ($warnings.Count -eq 0) {
        Write-Host "Cleaned up worktree, branch, and WSL mirror for $ticketBranch"
    }
    else {
        [Console]::Error.WriteLine("CLEANUP WARNING (merge already succeeded): " + ($warnings -join '; '))
    }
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
    if (-not (Test-Path -LiteralPath $ticketFile -PathType Leaf)) {
        Fail 24 "Ticket file not found: $ticketFile"
    }

    $wavesInfo = if (Get-Command Read-WavesFile -ErrorAction SilentlyContinue) {
        Read-WavesFile -FeatureRoot $featureRoot
    }
    else {
        [pscustomobject]@{ Exists = $false; Path = ''; Mode = 'sequential'; BranchPrefix = 'feat'; Waves = @(); ByNumber = @{}; Errors = @() }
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
    $featureBranch = "$resolvedPrefix/$Feature"
    $featureTree = Join-Path $repo ".worktrees/$featureBranch"

    if ($wavesInfo.Exists) {
        if ($wavesInfo.Errors.Count -gt 0) {
            Fail 24 ("Invalid waves.md: " + ($wavesInfo.Errors -join '; '))
        }
        $initialText = [IO.File]::ReadAllText($ticketFile)
        $initialStatus = Read-Status $initialText
        $waveMatch = [regex]::Match($initialText, $wavePattern)
        $wave1OpenSequential = $wavesInfo.Mode -eq 'sequential' -and $wavesInfo.ByNumber.ContainsKey(1) -and $wavesInfo.ByNumber[1].status -eq 'open'
        if ($waveMatch.Success -and $waveMatch.Groups[1].Value.Trim() -match '^[1-9]\d*$') {
            $ticketWave = [int]$waveMatch.Groups[1].Value.Trim()
        }
        elseif (-not $waveMatch.Success -and $wave1OpenSequential -and $initialStatus -in @('claimed', 'resolved')) {
            $ticketWave = 1
            Write-Host 'Ticket omits **Wave:**; defaulting to active sequential Wave 1.'
        }
        else {
            Fail 24 'Ticket is missing a valid positive integer **Wave:** header (required when waves.md is present)'
        }
        if (-not $wavesInfo.ByNumber.ContainsKey($ticketWave)) {
            Fail 24 "Ticket Wave $ticketWave is not declared in waves.md"
        }
        if ($initialStatus -ne 'resolved') {
            $activeWave = @($wavesInfo.Waves | Where-Object { $_.status -eq 'open' }) | Select-Object -First 1
            if ($null -eq $activeWave) {
                Fail 24 "All waves in waves.md are already merged; cannot integrate Wave $ticketWave"
            }
            if ($ticketWave -ne [int]$activeWave.number) {
                Fail 24 "Ticket belongs to Wave $ticketWave, but active open wave is Wave $($activeWave.number)"
            }
        }
        $featureBranch = Get-WaveIntegrationBranch -Feature $Feature -Mode $wavesInfo.Mode -Wave $ticketWave -BranchPrefix $resolvedPrefix
        $featureTree = Join-Path $repo ".worktrees/$featureBranch"
    }

    & $locker -Lock verification -WaitMinutes $WaitMinutes -Action {
        Assert-WorktreePath $featureTree
        Assert-WorktreePath $ticketTree
        Assert-Checkout $featureTree $featureBranch
        $featureTip = Read-Git $featureTree @('rev-parse', 'HEAD')
        $saved = [IO.File]::ReadAllText($ticketFile)

        # Recovery path: fast-forward already landed before process exited
        $record = [regex]::Matches($saved, '(?m)^- merge candidate ([a-f0-9]{40,64}) onto ([a-f0-9]{40,64})\.\r?$') | Select-Object -Last 1
        if ($record -and (Test-Ancestor $featureTree $record.Groups[1].Value $featureTip)) {
            $sha = $record.Groups[1].Value
            & $locker -Lock tracker -WaitMinutes $WaitMinutes -Action {
                $current = [IO.File]::ReadAllText($ticketFile)
                if ($saved -cne $current) { Fail 24 'Ticket changed during recovery' }
                switch (Read-Status $current) {
                    'claimed' { Assert-Blockers $current; Set-Done $current $sha }
                    'resolved' { }
                    default { Fail 24 'Ticket was retired or released' }
                }
            }
            if ($LASTEXITCODE -eq 124) { Fail 124 'Tracker lock timed out' }
            Write-Host "Integrated $sha"
            Invoke-TicketCleanup
            return
        }

        Assert-Checkout $ticketTree $ticketBranch
        $kind = [regex]::Match($saved, '(?m)^(?:\*\*Type:\*\*|Type:)[ \t]+([^\r\n]+)')
        if ($kind.Success -and $kind.Groups[1].Value.Trim().ToLowerInvariant() -ne 'implementation') {
            Fail 24 'Expected an implementation ticket'
        }
        if ((Read-Status $saved) -ne 'claimed') { Fail 24 'Ticket must be claimed' }
        Assert-Blockers $saved
        Assert-AcceptanceCriteria $saved

        if (-not (Test-Ancestor $ticketTree $featureTip 'HEAD')) {
            & git -C $ticketTree rebase $featureTip
            if ($LASTEXITCODE -ne 0) {
                $gitDir = Read-Git $ticketTree @('rev-parse', '--absolute-git-dir')
                if ((Test-Path "$gitDir/rebase-merge") -or (Test-Path "$gitDir/rebase-apply")) {
                    Read-Git $ticketTree @('rebase', '--abort')
                }
                Fail 20 'Rebase failed; inspect conflicts (stop 20)'
            }
        }

        $candidate = Read-Git $ticketTree @('rev-parse', 'HEAD')
        if ($candidate -eq $featureTip) { Fail 24 'No ticket commits to integrate' }

        $hasException = $saved -match '(?m)^\*\*Test exception:\*\* no-test-entry[ \t]*\r?$'
        if ($hasException -and
            -not (Test-Path -LiteralPath (Join-Path $featureTree $VerifyEntry)) -and
            -not (Test-Path -LiteralPath (Join-Path $ticketTree $VerifyEntry))) {
            Write-Host 'Verification omitted under recorded no-test-entry exception.'
        }
        else {
            & wsl.exe -d $distro --cd $repo --exec bash scripts/_verify-worktree.sh "tickets/$ticketBranch" incremental $VerifyEntry
            if ($LASTEXITCODE -ne 0) { Fail 21 'Candidate verification failed (stop 21)' }
        }

        & $locker -Lock tracker -WaitMinutes $WaitMinutes -Action {
            $current = [IO.File]::ReadAllText($ticketFile)
            if ($saved -cne $current) { Fail 24 'Ticket changed during verification; recheck before integration' }
            Assert-Blockers $current
            Assert-Checkout $ticketTree $ticketBranch
            Assert-Checkout $featureTree $featureBranch
            if ((Read-Git $ticketTree @('rev-parse', 'HEAD')) -ne $candidate -or
                (Read-Git $featureTree @('rev-parse', 'HEAD')) -ne $featureTip) {
                Fail 24 'Branch tip changed during verification'
            }
            $prepared = $current.TrimEnd() + [Environment]::NewLine + "- merge candidate $candidate onto $featureTip." + [Environment]::NewLine
            Save-Ticket $prepared
            Read-Git $featureTree @('merge', '--ff-only', $candidate)
            Set-Done $prepared $candidate
        }
        if ($LASTEXITCODE -eq 124) { Fail 124 'Tracker lock timed out' }
        Write-Host "Integrated $candidate"
        Invoke-TicketCleanup
    }
    if ($LASTEXITCODE -eq 124) { exit 124 }
}
catch [MergeExitException] {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit $_.Exception.Code
}
catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 25
}
