# Atomic locked ticket CLI for .scratch/<Feature>/issues/<Ticket>.md.
# Eliminates inline PowerShell quoting bugs, mojibake, silent no-ops, and forgotten AC checkboxes.
#
# Examples:
#   pwsh -NoProfile -File scripts/_ticket.ps1 -Feature my-feat -Ticket 01-foo -Action claim
#   pwsh -NoProfile -File scripts/_ticket.ps1 -Feature my-feat -Ticket 01-foo -Action tick-ac -AllAc
#   pwsh -NoProfile -File scripts/_ticket.ps1 -Feature my-feat -Ticket 01-foo -Action tick-ac -AcIndices 1,2
#   pwsh -NoProfile -File scripts/_ticket.ps1 -Feature my-feat -Ticket 01-foo -Action comment -Message "design sources checked up to abc1234."
#   pwsh -NoProfile -File scripts/_ticket.ps1 -Feature my-feat -Ticket 01-foo -Action ready -Commits "abc1234" -Changed "Summary" -Review "Standards 0; Spec 0" -AllAc
#   pwsh -NoProfile -File scripts/_ticket.ps1 -Feature my-feat -Ticket 01-foo -Action stop -Step "Behavior 2" -Uncommitted "none" -Waiting "design decision"
#   pwsh -NoProfile -File scripts/_ticket.ps1 -Feature my-feat -Ticket 01-foo -Action wait-human -Message "SIM E2E verification required during market hours"
#   pwsh -NoProfile -File scripts/_ticket.ps1 -Feature my-feat -Ticket 01-foo -Action resolve -Message "Findings recorded in Comments."
#   pwsh -NoProfile -File scripts/_ticket.ps1 -Feature my-feat -Ticket 01-foo -Action abandon -Message "Worktree cleaned up."
#
# Exit codes: 0 ok, 24 precondition/state failure, 124 tracker lock timeout, 25 unexpected error.
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^[a-z0-9]+(-[a-z0-9]+)*$')]
    [string]$Feature,

    [Parameter(Mandatory)]
    [ValidatePattern('^[0-9]+-[a-z0-9]+(-[a-z0-9]+)*$')]
    [string]$Ticket,

    [Parameter(Mandatory)]
    [ValidateSet('claim', 'comment', 'tick-ac', 'ready', 'stop', 'wait-human', 'resolve', 'abandon')]
    [string]$Action,

    [string]$Message = '',
    [string]$Branch = '',
    [string]$Worktree = '',

    [int[]]$AcIndices = @(),
    [switch]$AllAc,
    [switch]$AllowUnchecked,

    [string]$Commits = '',
    [string]$Changed = '',
    [string]$WatchList = 'none',
    [string]$LeftForLater = 'none',
    [string]$Review = '',

    [string]$Step = '',
    [string]$Uncommitted = 'none',
    [string]$Waiting = '',

    [string]$MainWorktree = (Split-Path -Parent $PSScriptRoot),
    [ValidateRange(0, 1440)]
    [int]$WaitMinutes = 30
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$repo = [IO.Path]::GetFullPath($MainWorktree)
$issues = Join-Path $repo (Join-Path '.scratch' (Join-Path $Feature 'issues'))
$ticketFile = Join-Path $issues "$Ticket.md"
$lockPath = Join-Path $repo '.scratch\.locks\tracker.lock'
$statusPattern = '(?m)^(?:\*\*Status:\*\*|Status:)[ \t]+([a-z-]+)[ \t]*\r?$'

class TicketExitException : System.Exception {
    [int]$Code
    TicketExitException([int]$code, [string]$message) : base($message) { $this.Code = $code }
}

function Fail([int]$Code, [string]$Message) {
    throw [TicketExitException]::new($Code, $Message)
}

function Acquire-TrackerLock {
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $lockPath))
    $timer = [Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        try {
            return [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
        }
        catch [IO.IOException] {
            $win32 = $_.Exception.HResult -band 65535
            if ($win32 -notin 32, 33) { throw }
            if ($timer.Elapsed.TotalMinutes -ge $WaitMinutes) {
                Fail 124 "LOCK TIMEOUT: waited $WaitMinutes minute(s) for $lockPath"
            }
            Start-Sleep -Milliseconds 150
        }
    }
}

function Read-TicketText([string]$Path) {
    return [IO.File]::ReadAllText($Path, [Text.UTF8Encoding]::new($false))
}

function Save-TicketAtomic([string]$Path, [string]$Body) {
    $normalized = ($Body -replace "\r\n", "`n").TrimEnd("`r", "`n") + "`n"
    $temp = "$Path.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        [IO.File]::WriteAllText($temp, $normalized, [Text.UTF8Encoding]::new($false))
        [IO.File]::Move($temp, $Path, $true)
    }
    finally {
        if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
    }
}

function Read-Status([string]$Body) {
    $header = ($Body -split '(?m)^##\s+Comments[ \t]*\r?$')[0]
    $rows = [regex]::Matches($header, $statusPattern)
    if ($rows.Count -ne 1) { Fail 24 'Expected exactly one Status field on ticket' }
    return $rows[0].Groups[1].Value.ToLowerInvariant()
}

function Set-StatusField([string]$Body, [string]$NewStatus) {
    $parts = $Body -split '(?m)(?=^##\s+Comments[ \t]*\r?$)', 2
    $updatedHeader = [regex]::Replace($parts[0], $statusPattern, "**Status:** $NewStatus")
    if ($parts.Count -eq 2) { return $updatedHeader + $parts[1] }
    return $updatedHeader
}

function Append-CommentLine([string]$Body, [string]$Line) {
    $clean = ($Body -replace "\r\n", "`n").TrimEnd("`n")
    if ($clean -notmatch '(?m)^##\s+Comments[ \t]*$') {
        $clean = $clean + "`n`n## Comments"
    }
    return $clean + "`n" + $Line + "`n"
}

function Assert-BlockersResolved([string]$Body) {
    $header = ($Body -split '(?m)^##\s+Comments[ \t]*\r?$')[0]
    $row = [regex]::Match($header, '(?m)^(?:\*\*Blocked by:\*\*|Blocked by:)[ \t]*(.+?)\r?$')
    if (-not $row.Success) { Fail 24 'Missing Blocked by field on ticket' }
    $deps = $row.Groups[1].Value.Trim()
    if ($deps -match '^None\b') { return }
    foreach ($item in ($deps -split '[,\uFF0C\u3001]')) {
        $trimmed = $item.Trim()
        if ([string]::IsNullOrWhiteSpace($trimmed)) { continue }
        if ($trimmed -notmatch '(?<!\d)0*(\d+)(?!\d)') { Fail 24 "Unrecognized blocker: $trimmed" }
        $num = [int]$Matches[1]
        $files = @(Get-ChildItem -LiteralPath $issues -File -Filter '*.md' | Where-Object { $_.Name -match "^0*$num-" })
        if ($files.Count -ne 1 -or (Read-Status (Read-TicketText $files[0].FullName)) -ne 'resolved') {
            Fail 24 "Unresolved or missing blocker: $trimmed"
        }
    }
}

function Get-UncheckedAcCount([string]$Body) {
    $header = ($Body -split '(?m)^##\s+Comments[ \t]*\r?$')[0]
    return [regex]::Matches($header, '(?m)^[ \t]*-[ \t]+\[[ \t]\][ \t]+').Count
}

function Tick-AcceptanceCriteria([string]$Body, [switch]$TickAll, [int[]]$Indices) {
    $parts = ($Body -replace "\r\n", "`n") -split '(?m)(?=^##\s+Comments[ \t]*$)', 2
    $lines = $parts[0] -split "`n"
    $checkboxLineIndices = [System.Collections.Generic.List[int]]::new()
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^[ \t]*-[ \t]+\[[ xX]\][ \t]+') {
            $checkboxLineIndices.Add($i)
        }
    }
    if (-not $TickAll -and $Indices.Count -eq 0) {
        Fail 24 'Specify -AllAc or -AcIndices <1-based numbers> with -Action tick-ac'
    }
    $ticked = 0
    if ($TickAll) {
        foreach ($lineIdx in $checkboxLineIndices) {
            if ($lines[$lineIdx] -match '^([ \t]*-[ \t]+)\[[ \t]\]([ \t]+.*)$') {
                $lines[$lineIdx] = "$($Matches[1])[x]$($Matches[2])"
                $ticked++
            }
        }
    }
    else {
        foreach ($oneBased in $Indices) {
            if ($oneBased -lt 1 -or $oneBased -gt $checkboxLineIndices.Count) {
                Fail 24 "Acceptance criterion index $oneBased out of range (1..$($checkboxLineIndices.Count))"
            }
            $lineIdx = $checkboxLineIndices[$oneBased - 1]
            if ($lines[$lineIdx] -match '^([ \t]*-[ \t]+)\[[ \t]\]([ \t]+.*)$') {
                $lines[$lineIdx] = "$($Matches[1])[x]$($Matches[2])"
                $ticked++
            }
        }
    }
    $newHeader = $lines -join "`n"
    $updated = if ($parts.Count -eq 2) { $newHeader + $parts[1] } else { $newHeader }
    $remaining = Get-UncheckedAcCount $updated
    return [pscustomobject]@{ Body = $updated; Ticked = $ticked; Remaining = $remaining }
}

$lock = $null
try {
    if (-not (Test-Path -LiteralPath $ticketFile -PathType Leaf)) {
        Fail 24 "Ticket file not found: $ticketFile"
    }

    $lock = Acquire-TrackerLock
    $body = Read-TicketText $ticketFile
    $status = Read-Status $body
    $today = Get-Date -Format 'yyyy-MM-dd'

    switch ($Action) {
        'claim' {
            if ($status -eq 'claimed') {
                Fail 24 "Ticket $Ticket is already claimed"
            }
            if ($status -ne 'ready-for-agent') {
                Fail 24 "Ticket $Ticket must be ready-for-agent to claim (got $status)"
            }
            Assert-BlockersResolved $body
            $updated = Set-StatusField $body 'claimed'
            if (-not [string]::IsNullOrWhiteSpace($Message)) {
                $comment = "- $today claimed. $Message"
            }
            else {
                $branchName = if ([string]::IsNullOrWhiteSpace($Branch)) { "$Feature/$Ticket" } else { $Branch }
                $worktreePath = if ([string]::IsNullOrWhiteSpace($Worktree)) { Join-Path $repo ".worktrees\$Feature\$Ticket" } else { $Worktree }
                $comment = "- $today claimed. Branch $branchName. Worktree $worktreePath."
            }
            $updated = Append-CommentLine $updated $comment
            Save-TicketAtomic $ticketFile $updated
            Write-Output "Claimed $Feature/$Ticket"
        }

        'comment' {
            if ([string]::IsNullOrWhiteSpace($Message)) {
                Fail 24 '-Message is required for -Action comment'
            }
            $updated = Append-CommentLine $body "- $today $Message"
            Save-TicketAtomic $ticketFile $updated
            Write-Output "Appended comment to $Feature/$Ticket"
        }

        'tick-ac' {
            $res = Tick-AcceptanceCriteria $body -TickAll:$AllAc -Indices $AcIndices
            Save-TicketAtomic $ticketFile $res.Body
            Write-Output "Ticked $($res.Ticked) acceptance criterion box(es) on $Feature/$Ticket ($($res.Remaining) remaining unchecked)"
        }

        'ready' {
            if ($status -ne 'claimed') {
                Fail 24 "Ticket $Ticket must be claimed before ready-to-merge (got $status)"
            }
            $updated = $body
            if ($AllAc -or $AcIndices.Count -gt 0) {
                $res = Tick-AcceptanceCriteria $updated -TickAll:$AllAc -Indices $AcIndices
                $updated = $res.Body
            }
            $remaining = Get-UncheckedAcCount $updated
            if ($remaining -gt 0 -and -not $AllowUnchecked) {
                Fail 24 "Ticket $Ticket still has $remaining unchecked Acceptance Criteria box(es). Pass -AllAc, run -Action tick-ac first, or pass -AllowUnchecked."
            }
            if (-not [string]::IsNullOrWhiteSpace($Message)) {
                $comment = "- $today ready to merge. $Message"
            }
            else {
                if ([string]::IsNullOrWhiteSpace($Commits) -or [string]::IsNullOrWhiteSpace($Changed)) {
                    Fail 24 'Provide -Commits and -Changed (plus optional -Review/-WatchList/-LeftForLater), or -Message, for -Action ready'
                }
                $revText = if ([string]::IsNullOrWhiteSpace($Review)) { 'clean' } else { $Review }
                $comment = "- $today ready to merge. Commits: $Commits. Changed: $Changed. Watch-list rewritten: $WatchList. Left for later tickets: $LeftForLater. Review: $revText."
            }
            $updated = Append-CommentLine $updated $comment
            Save-TicketAtomic $ticketFile $updated
            Write-Output "Recorded ready to merge on $Feature/$Ticket ($remaining unchecked AC remaining)"
        }

        'stop' {
            if ($status -ne 'claimed') {
                Fail 24 "Ticket $Ticket must be claimed to record a stop (got $status)"
            }
            if (-not [string]::IsNullOrWhiteSpace($Message)) {
                $comment = "- $today stopped. $Message"
            }
            else {
                if ([string]::IsNullOrWhiteSpace($Step) -or [string]::IsNullOrWhiteSpace($Waiting)) {
                    Fail 24 'Provide -Step and -Waiting (or -Message) for -Action stop'
                }
                $comment = "- $today stopped. Loop/step: $Step. Uncommitted: $Uncommitted. Waiting: $Waiting."
            }
            $updated = Append-CommentLine $body $comment
            Save-TicketAtomic $ticketFile $updated
            Write-Output "Recorded stop on $Feature/$Ticket"
        }

        'wait-human' {
            if ($status -notin @('claimed', 'ready-for-agent', 'waiting-human')) {
                Fail 24 "Ticket $Ticket cannot transition from $status to waiting-human"
            }
            if ([string]::IsNullOrWhiteSpace($Message)) {
                Fail 24 '-Message is required for -Action wait-human (state what human action is needed)'
            }
            $updated = Set-StatusField $body 'waiting-human'
            $updated = Append-CommentLine $updated "- $today waiting-human. $Message"
            Save-TicketAtomic $ticketFile $updated
            Write-Output "Marked $Feature/$Ticket waiting-human (worker slot released)"
        }

        'resolve' {
            if ($status -notin @('claimed', 'waiting-human')) {
                Fail 24 "Ticket $Ticket must be claimed or waiting-human to resolve (got $status)"
            }
            Assert-BlockersResolved $body
            $updated = $body
            if ($AllAc -or $AcIndices.Count -gt 0) {
                $res = Tick-AcceptanceCriteria $updated -TickAll:$AllAc -Indices $AcIndices
                $updated = $res.Body
            }
            $remaining = Get-UncheckedAcCount $updated
            if ($remaining -gt 0 -and -not $AllowUnchecked) {
                Fail 24 "Ticket $Ticket still has $remaining unchecked Acceptance Criteria box(es). Pass -AllAc, run -Action tick-ac first, or pass -AllowUnchecked."
            }
            $updated = Set-StatusField $updated 'resolved'
            $suffix = if ([string]::IsNullOrWhiteSpace($Message)) { 'Completed.' } else { $Message }
            $updated = Append-CommentLine $updated "- $today done. $suffix"
            Save-TicketAtomic $ticketFile $updated
            Write-Output "Resolved $Feature/$Ticket"
        }

        'abandon' {
            if ($status -in @('resolved', 'closed', 'wontfix')) {
                Fail 24 "Cannot abandon terminal ticket $Ticket (status: $status)"
            }
            $updated = Set-StatusField $body 'ready-for-agent'
            $suffix = if ([string]::IsNullOrWhiteSpace($Message)) { '' } else { " $Message" }
            $updated = Append-CommentLine $updated "- $today abandoned.$suffix"
            Save-TicketAtomic $ticketFile $updated
            Write-Output "Abandoned $Feature/$Ticket (status reset to ready-for-agent)"
        }
    }
}
catch [TicketExitException] {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit $_.Exception.Code
}
catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 25
}
finally {
    if ($null -ne $lock) { $lock.Dispose() }
}
