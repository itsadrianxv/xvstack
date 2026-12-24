# Atomic locked ticket CLI for .scratch/<Feature>/ (tickets, publish, and blocker rewiring).
# Eliminates inline PowerShell quoting bugs, mojibake, silent no-ops, and forgotten AC checkboxes.
#
# Examples:
#   pwsh -NoProfile -File scripts/_ticket.ps1 -Feature my-feat -Ticket 01-foo -Action claim
#   pwsh -NoProfile -File scripts/_ticket.ps1 -Feature my-feat -Ticket 01-foo -Action tick-ac -AllAc
#   pwsh -NoProfile -File scripts/_ticket.ps1 -Feature my-feat -Ticket 01-foo -Action tick-ac -AcIndices 1,2
#   pwsh -NoProfile -File scripts/_ticket.ps1 -Feature my-feat -Ticket 01-foo -Action comment -Message "design sources checked up to abc1234."
#   @'
#   - 2026-12-18 ready to merge. Commits: abc1234. Changed: ...
#   '@ | pwsh -NoProfile -File scripts/_ticket.ps1 -Feature my-feat -Ticket 01-foo -Action comment -Stdin
#   pwsh -NoProfile -File scripts/_ticket.ps1 -Feature my-feat -Ticket 01-foo -Action ready -Commits "abc1234" -Changed "Summary" -Review "Standards 0; Spec 0" -AllAc
#   pwsh -NoProfile -File scripts/_ticket.ps1 -Feature my-feat -Ticket 01-foo -Action stop -Step "Behavior 2" -Uncommitted "none" -Waiting "design decision"
#   pwsh -NoProfile -File scripts/_ticket.ps1 -Feature my-feat -Ticket 01-foo -Action wait-human -Message "SIM E2E verification required during market hours"
#   pwsh -NoProfile -File scripts/_ticket.ps1 -Feature my-feat -Ticket 01-foo -Action resolve -Message "Findings recorded in Comments." -AllAc
#   pwsh -NoProfile -File scripts/_ticket.ps1 -Feature my-feat -Ticket 01-foo -Action set-status -Status blocked-external -Message "Waiting on upstream API."
#   pwsh -NoProfile -File scripts/_ticket.ps1 -Feature my-feat -Ticket 01-foo -Action abandon -Message "Worktree cleaned up."
#   pwsh -NoProfile -File scripts/_ticket.ps1 -Feature my-feat -Action publish -FromDir C:\path\to\staging
#   pwsh -NoProfile -File scripts/_ticket.ps1 -Feature my-feat -Action rewire -FromBlocker 2 -ToBlocker 5
#
# Exit codes:
#   0   Success
#   10  Ticket is already claimed (claim)
#   11  Ticket status does not allow this transition
#   12  One or more blockers are unresolved (claim/resolve)
#   13  Refused to overwrite existing file without -AllowOverwrite (publish)
#   14  Lint failed after publish
#   24  Precondition / argument error
#   25  Unexpected error
#   124 Tracker lock timeout
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^[a-z0-9]+(-[a-z0-9]+)*$')]
    [string]$Feature,

    [ValidatePattern('^$|^[0-9]+-[a-z0-9]+(-[a-z0-9]+)*$')]
    [string]$Ticket = '',

    [Parameter(Mandatory)]
    [ValidateSet('claim', 'comment', 'tick-ac', 'ready', 'stop', 'wait-human', 'resolve', 'set-status', 'abandon', 'publish', 'rewire')]
    [string]$Action,

    [string]$Message = '',
    [string]$MessageFile = '',
    [switch]$Stdin,
    [string]$Branch = '',
    [string]$Worktree = '',

    [int[]]$AcIndices = @(),
    [switch]$AllAc,
    [switch]$AllowUnchecked,
    [switch]$AllowImplementation,

    [ValidateSet('', 'ready-for-agent', 'claimed', 'waiting-human', 'blocked-external', 'closed', 'wontfix')]
    [string]$Status = '',

    [string]$FromDir = '',
    [switch]$AllowOverwrite,

    [int]$FromBlocker = 0,
    [int]$ToBlocker = 0,
    [string]$Tickets = '',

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
[Console]::InputEncoding = [System.Text.Encoding]::UTF8

$utf8NoBom = [Text.UTF8Encoding]::new($false)
$repo = [IO.Path]::GetFullPath($MainWorktree)
$featureRoot = Join-Path $repo (Join-Path '.scratch' $Feature)
$issues = Join-Path $featureRoot 'issues'
$lockPath = Join-Path $repo '.scratch\.locks\tracker.lock'
$statusPattern = '(?m)^(?:\*\*Status:\*\*|Status:)[ \t]+([a-z-]+)[ \t]*\r?$'
$blockedPattern = '(?m)^(?:\*\*Blocked by:\*\*|Blocked by:)[ \t]*(.+?)\r?$'
$typePattern = '(?m)^(?:\*\*Type:\*\*|Type:)[ \t]+([^\r\n]+)'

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
    return [IO.File]::ReadAllText($Path, $utf8NoBom)
}

function Save-TicketAtomic([string]$Path, [string]$Body) {
    $normalized = ($Body -replace "\r\n", "`n" -replace "\r", "`n").TrimEnd("`n") + "`n"
    $temp = "$Path.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        [IO.File]::WriteAllText($temp, $normalized, $utf8NoBom)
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

function Read-Type([string]$Body) {
    $header = ($Body -split '(?m)^##\s+Comments[ \t]*\r?$')[0]
    $m = [regex]::Match($header, $typePattern)
    if (-not $m.Success) { return 'implementation' }
    return $m.Groups[1].Value.Trim().ToLowerInvariant()
}

function Set-StatusField([string]$Body, [string]$NewStatus) {
    $parts = $Body -split '(?m)(?=^##\s+Comments[ \t]*\r?$)', 2
    $updatedHeader = [regex]::Replace($parts[0], $statusPattern, "**Status:** $NewStatus")
    if ($parts.Count -eq 2) { return $updatedHeader + $parts[1] }
    return $updatedHeader
}

function Append-CommentLine([string]$Body, [string]$Line) {
    $clean = ($Body -replace "\r\n", "`n" -replace "\r", "`n").TrimEnd("`n")
    if ($clean -notmatch '(?m)^##\s+Comments[ \t]*$') {
        $clean = $clean + "`n`n## Comments"
    }
    $cleanLine = ($Line -replace "\r\n", "`n" -replace "\r", "`n").TrimEnd("`n")
    return $clean + "`n" + $cleanLine + "`n"
}

function Assert-BlockersResolved([string]$Body) {
    $header = ($Body -split '(?m)^##\s+Comments[ \t]*\r?$')[0]
    $row = [regex]::Match($header, $blockedPattern)
    if (-not $row.Success) { Fail 24 'Missing Blocked by field on ticket' }
    $deps = $row.Groups[1].Value.Trim()
    if ($deps -match '^None\b') { return }
    foreach ($item in ($deps -split '[,\uFF0C\u3001]')) {
        $trimmed = $item.Trim()
        if ([string]::IsNullOrWhiteSpace($trimmed)) { continue }
        if ($trimmed -notmatch '(?<!\d)0*(\d+)(?!\d)') { Fail 12 "Unrecognized blocker: $trimmed" }
        $num = [int]$Matches[1]
        $files = @(Get-ChildItem -LiteralPath $issues -File -Filter '*.md' | Where-Object { $_.Name -match "^0*$num-" })
        if ($files.Count -ne 1 -or (Read-Status (Read-TicketText $files[0].FullName)) -ne 'resolved') {
            Fail 12 "Unresolved or missing blocker: $trimmed"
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

function Read-Payload {
    if (-not [string]::IsNullOrWhiteSpace($MessageFile)) {
        if (-not (Test-Path -LiteralPath $MessageFile -PathType Leaf)) {
            Fail 24 "MessageFile not found: $MessageFile"
        }
        return ([IO.File]::ReadAllText($MessageFile, $utf8NoBom)).Trim()
    }
    if ($Stdin) {
        return (([Console]::In.ReadToEnd()).TrimStart([char]0xFEFF)).Trim()
    }
    return $Message.Trim()
}

function Format-DatedComment([string]$Today, [string]$Prefix, [string]$Text) {
    if ($Text -match '^-\s+\d{4}-\d{2}-\d{2}\b') {
        return $Text
    }
    if ([string]::IsNullOrWhiteSpace($Prefix)) {
        return "- $Today $Text"
    }
    return "- $Today $Prefix $Text"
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

$lock = $null
try {
    if (Test-ReservedFeatureSlug $repo $Feature) {
        Fail 24 "Reserved feature slug '$Feature' is forbidden (collides with primary branch)."
    }
    $payload = Read-Payload
    $today = Get-Date -Format 'yyyy-MM-dd'
    $needsTicket = $Action -notin @('publish', 'rewire')
    $ticketFile = ''
    if ($needsTicket) {
        if ([string]::IsNullOrWhiteSpace($Ticket)) {
            Fail 24 "-Ticket is required for -Action $Action"
        }
        $ticketFile = Join-Path $issues "$Ticket.md"
        if (-not (Test-Path -LiteralPath $ticketFile -PathType Leaf)) {
            Fail 24 "Ticket file not found: $ticketFile"
        }
    }

    $lock = Acquire-TrackerLock

    if ($needsTicket) {
        $body = Read-TicketText $ticketFile
        $status = Read-Status $body
    }

    switch ($Action) {
        'claim' {
            if ($status -eq 'claimed') {
                Fail 10 "ALREADY_CLAIMED: Ticket $Ticket is already claimed"
            }
            if ($status -ne 'ready-for-agent') {
                Fail 11 "NOT_READY: Ticket $Ticket must be ready-for-agent to claim (got $status)"
            }
            Assert-BlockersResolved $body
            $updated = Set-StatusField $body 'claimed'
            if (-not [string]::IsNullOrWhiteSpace($payload)) {
                $comment = Format-DatedComment $today 'claimed.' $payload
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
            if ([string]::IsNullOrWhiteSpace($payload)) {
                Fail 24 '-Message, -MessageFile, or -Stdin is required for -Action comment'
            }
            $updated = Append-CommentLine $body (Format-DatedComment $today '' $payload)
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
                Fail 11 "Ticket $Ticket must be claimed before ready-to-merge (got $status)"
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
            if (-not [string]::IsNullOrWhiteSpace($payload)) {
                $comment = Format-DatedComment $today 'ready to merge.' $payload
            }
            else {
                if ([string]::IsNullOrWhiteSpace($Commits) -or [string]::IsNullOrWhiteSpace($Changed)) {
                    Fail 24 'Provide -Commits and -Changed (plus optional -Review/-WatchList/-LeftForLater), or -Message/-Stdin, for -Action ready'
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
                Fail 11 "Ticket $Ticket must be claimed to record a stop (got $status)"
            }
            if (-not [string]::IsNullOrWhiteSpace($payload)) {
                $comment = Format-DatedComment $today 'stopped.' $payload
            }
            else {
                if ([string]::IsNullOrWhiteSpace($Step) -or [string]::IsNullOrWhiteSpace($Waiting)) {
                    Fail 24 'Provide -Step and -Waiting (or -Message/-Stdin) for -Action stop'
                }
                $comment = "- $today stopped. Loop/step: $Step. Uncommitted: $Uncommitted. Waiting: $Waiting."
            }
            $updated = Append-CommentLine $body $comment
            Save-TicketAtomic $ticketFile $updated
            Write-Output "Recorded stop on $Feature/$Ticket"
        }

        'wait-human' {
            if ($status -notin @('claimed', 'ready-for-agent', 'waiting-human')) {
                Fail 11 "Ticket $Ticket cannot transition from $status to waiting-human"
            }
            if ([string]::IsNullOrWhiteSpace($payload)) {
                Fail 24 '-Message, -MessageFile, or -Stdin is required for -Action wait-human (state what human action is needed)'
            }
            $updated = Set-StatusField $body 'waiting-human'
            $updated = Append-CommentLine $updated (Format-DatedComment $today 'waiting-human.' $payload)
            Save-TicketAtomic $ticketFile $updated
            Write-Output "Marked $Feature/$Ticket waiting-human (worker slot released)"
        }

        'resolve' {
            $kind = Read-Type $body
            if ($kind -eq 'implementation' -and -not $AllowImplementation) {
                Fail 24 'Refusing to resolve implementation ticket via _ticket.ps1; use scripts/_merge-ticket.ps1 (or pass -AllowImplementation explicitly).'
            }
            if ($status -notin @('claimed', 'waiting-human')) {
                Fail 11 "Ticket $Ticket must be claimed or waiting-human to resolve (got $status)"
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
            $comment = if ([string]::IsNullOrWhiteSpace($payload)) { "- $today done. Completed." } else { Format-DatedComment $today 'done.' $payload }
            $updated = Append-CommentLine $updated $comment
            Save-TicketAtomic $ticketFile $updated
            Write-Output "Resolved $Feature/$Ticket"
        }

        'set-status' {
            if ([string]::IsNullOrWhiteSpace($Status)) {
                Fail 24 '-Status is required for -Action set-status'
            }
            $updated = Set-StatusField $body $Status
            if (-not [string]::IsNullOrWhiteSpace($payload)) {
                $updated = Append-CommentLine $updated (Format-DatedComment $today "$Status." $payload)
            }
            Save-TicketAtomic $ticketFile $updated
            Write-Output "Updated $Feature/$Ticket status -> $Status"
        }

        'abandon' {
            if ($status -in @('resolved', 'closed', 'wontfix')) {
                Fail 11 "Cannot abandon terminal ticket $Ticket (status: $status)"
            }
            $updated = Set-StatusField $body 'ready-for-agent'
            $comment = if ([string]::IsNullOrWhiteSpace($payload)) { "- $today abandoned." } else { Format-DatedComment $today 'abandoned.' $payload }
            $updated = Append-CommentLine $updated $comment
            Save-TicketAtomic $ticketFile $updated
            Write-Output "Abandoned $Feature/$Ticket (status reset to ready-for-agent)"
        }

        'publish' {
            if ([string]::IsNullOrWhiteSpace($FromDir) -or -not (Test-Path -LiteralPath $FromDir -PathType Container)) {
                Fail 24 'publish requires an existing -FromDir directory.'
            }
            [void][IO.Directory]::CreateDirectory($featureRoot)
            [void][IO.Directory]::CreateDirectory($issues)

            $planned = [System.Collections.Generic.List[object]]::new()
            foreach ($topName in @('map.md', 'spec.md', 'waves.md')) {
                $src = Join-Path $FromDir $topName
                if (Test-Path -LiteralPath $src -PathType Leaf) {
                    $planned.Add([pscustomobject]@{ Src = $src; Dst = (Join-Path $featureRoot $topName) })
                }
            }
            $stagedIssuesDir = Join-Path $FromDir 'issues'
            $ticketSearchRoot = if (Test-Path -LiteralPath $stagedIssuesDir -PathType Container) { $stagedIssuesDir } else { $FromDir }
            $stagedTickets = @(Get-ChildItem -LiteralPath $ticketSearchRoot -File -Filter '*.md' | Where-Object { $_.Name -match '^\d+-' } | Sort-Object Name)
            foreach ($sf in $stagedTickets) {
                $dst = Join-Path $issues $sf.Name
                if ((Test-Path -LiteralPath $dst -PathType Leaf) -and -not $AllowOverwrite) {
                    Fail 13 "Refusing to overwrite existing ticket $($sf.Name) without -AllowOverwrite."
                }
                $planned.Add([pscustomobject]@{ Src = $sf.FullName; Dst = $dst })
            }
            if ($planned.Count -eq 0) {
                Fail 24 "No map.md, spec.md, waves.md, or NN-*.md tickets found under $FromDir."
            }
            foreach ($item in $planned) {
                $text = Read-TicketText $item.Src
                Save-TicketAtomic $item.Dst $text
            }
            Write-Output "Published $($planned.Count) file(s) to $featureRoot"
        }

        'rewire' {
            if ($FromBlocker -le 0 -or $ToBlocker -le 0) {
                Fail 24 'rewire requires positive -FromBlocker and -ToBlocker ticket numbers.'
            }
            if (-not (Test-Path -LiteralPath $issues -PathType Container)) {
                Fail 24 "Issues directory not found: $issues"
            }
            $toMatches = @(Get-ChildItem -LiteralPath $issues -File -Filter '*.md' | Where-Object { $_.Name -match "^0*$ToBlocker-" })
            if ($toMatches.Count -ne 1) {
                Fail 24 "Target blocker $ToBlocker does not match a unique ticket in $issues."
            }
            $toRef = [IO.Path]::GetFileNameWithoutExtension($toMatches[0].Name)
            $rewired = [System.Collections.Generic.List[string]]::new()

            $ticketFilter = [System.Collections.Generic.HashSet[int]]::new()
            if (-not [string]::IsNullOrWhiteSpace($Tickets)) {
                foreach ($piece in ($Tickets -split '[,\s]+')) {
                    $t = $piece.Trim()
                    if ([string]::IsNullOrWhiteSpace($t)) { continue }
                    if ($t -notmatch '^\d+$') { Fail 24 "Invalid ticket number in -Tickets: '$t'" }
                    [void]$ticketFilter.Add([int]$t)
                }
            }

            $allFiles = @(Get-ChildItem -LiteralPath $issues -File -Filter '*.md' | Sort-Object Name)
            foreach ($f in $allFiles) {
                if ($f.Name -notmatch '^(\d+)-') { continue }
                $num = [int]$Matches[1]
                if ($num -eq $FromBlocker -or $num -eq $ToBlocker) { continue }
                if ($ticketFilter.Count -gt 0 -and (-not $ticketFilter.Contains($num))) { continue }

                $tBody = Read-TicketText $f.FullName
                $tStatus = Read-Status $tBody
                if ($tStatus -in @('resolved', 'closed', 'wontfix')) { continue }

                $parts = $tBody -split '(?m)(^##\s+Comments[ \t]*\r?$)', 2
                $m = [regex]::Match($parts[0], $blockedPattern)
                if (-not $m.Success) { continue }
                $deps = $m.Groups[1].Value.Trim()
                if ($deps -match '^None\b') { continue }

                $pieces = @($deps -split '[,\uFF0C\u3001]' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
                $newPieces = [System.Collections.Generic.List[string]]::new()
                $changed = $false
                $hasTarget = $false
                foreach ($p in $pieces) {
                    if ($p -match '(?<!\d)0*(\d+)(?!\d)') {
                        $pNum = [int]$Matches[1]
                        if ($pNum -eq $FromBlocker) {
                            $changed = $true
                            if (-not $hasTarget) {
                                $newPieces.Add($toRef)
                                $hasTarget = $true
                            }
                            continue
                        }
                        if ($pNum -eq $ToBlocker) {
                            if (-not $hasTarget) {
                                $newPieces.Add($p)
                                $hasTarget = $true
                            }
                            continue
                        }
                    }
                    $newPieces.Add($p)
                }
                if ($changed) {
                    $newLine = '**Blocked by:** ' + ($newPieces -join ', ')
                    $updatedHeader = [regex]::Replace($parts[0], $blockedPattern, $newLine)
                    $updated = if ($parts.Count -eq 3) { $updatedHeader + $parts[1] + $parts[2] } else { $updatedHeader }
                    Save-TicketAtomic $f.FullName $updated
                    $rewired.Add($f.Name)
                }
            }
            Write-Output ("Rewired $($rewired.Count) ticket(s): " + ($rewired -join ', '))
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

if ($Action -eq 'publish') {
    $linter = Join-Path $PSScriptRoot '_lint-tickets.ps1'
    if (Test-Path -LiteralPath $linter -PathType Leaf) {
        & pwsh -NoProfile -File $linter -Feature $Feature -MainWorktree $MainWorktree
        if ($LASTEXITCODE -ne 0) { exit 14 }
    }
}

exit 0
