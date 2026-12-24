[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$Feature,

    [string]$MainWorktree = (Split-Path -Parent $PSScriptRoot)
)

# Fast lint for local tracker tickets (.scratch/<feature>/issues/*.md).
# Mirrors the dispatch-next.ps1 parsing rules and flags, at publish time:
#   error   - violations the dispatcher would hard-block on (open tickets only)
#   warning - risky style the dispatcher may mishandle silently, or findings
#             on already-terminal tickets (resolved/closed/wontfix)
# Exit code: 0 when no errors, 1 otherwise. Read-only; runs in well under a second.

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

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

if (Test-ReservedFeatureSlug $MainWorktree $Feature) {
    throw "Reserved feature slug '$Feature' is forbidden (collides with primary branch)."
}

$featureRoot = Join-Path $MainWorktree (Join-Path '.scratch' $Feature)
$issuesRoot = Join-Path $featureRoot 'issues'
$lockPath = Join-Path $MainWorktree '.scratch/.locks/tracker.lock'
$wavesHelper = Join-Path $PSScriptRoot '_waves.ps1'
if ([System.IO.File]::Exists($wavesHelper)) {
    . $wavesHelper
}

if (-not (Test-Path -LiteralPath $issuesRoot -PathType Container)) {
    throw "Ticket directory does not exist: $issuesRoot"
}

$terminalStatuses = @('resolved', 'closed', 'wontfix')
$validStatuses = @('ready-for-agent', 'claimed', 'waiting-human', 'blocked-external', 'resolved', 'closed', 'wontfix')
$validTypes = @('implementation', 'grilling', 'research', 'prototype', 'task')
# Fullwidth ideographic full stop U+3002, fullwidth comma U+FF0C, enumeration comma U+3001.
$cleanRefPattern = '^`?(\d+)(-[A-Za-z0-9_-]+)?(\.md)?`?[\u3002\uFF0C,.]?$'
$numberPattern = '(?<!\d)0*(\d+)(?!\d)'
$rangePattern = '\u5230'
$pieceSplitPattern = '[,\uFF0C\u3001]'

function Acquire-TrackerLock {
    [void][System.IO.Directory]::CreateDirectory((Split-Path -Parent $lockPath))
    $deadline = [DateTime]::UtcNow.AddSeconds(30)
    while ($true) {
        try {
            return [System.IO.File]::Open(
                $lockPath,
                [System.IO.FileMode]::OpenOrCreate,
                [System.IO.FileAccess]::ReadWrite,
                [System.IO.FileShare]::None
            )
        }
        catch [System.IO.IOException] {
            if ([DateTime]::UtcNow -ge $deadline) { throw }
            Start-Sleep -Milliseconds 100
        }
    }
}

function Get-HeaderValue {
    param([Parameter(Mandatory)][string]$Header, [Parameter(Mandatory)][string]$Name)
    $pattern = "(?im)^\s*(?:\*\*)?${Name}:\*{0,2}\s*([^\r\n]+)"
    $match = [regex]::Match($Header, $pattern)
    if ($match.Success) { return $match.Groups[1].Value.Trim() }
    return ''
}

function Add-Finding {
    param(
        [Parameter(Mandatory)]$List,
        [Parameter(Mandatory)][string]$Tag,
        [Parameter(Mandatory)][string]$File,
        [Parameter(Mandatory)][string]$Message
    )
    $List.Add([pscustomobject]@{ Tag = $Tag; File = $File; Message = $Message })
}

function Test-PathToTicket {
    param(
        [Parameter(Mandatory)][int]$From,
        [Parameter(Mandatory)][int]$Target,
        [Parameter(Mandatory)][hashtable]$Seen,
        [Parameter(Mandatory)][hashtable]$ByNumber
    )
    if ($From -eq $Target) { return $true }
    if (-not $ByNumber.ContainsKey($From) -or $Seen.ContainsKey($From)) { return $false }
    $Seen[$From] = $true
    foreach ($next in @($ByNumber[$From].Blockers)) {
        if (Test-PathToTicket -From $next -Target $Target -Seen $Seen -ByNumber $ByNumber) {
            return $true
        }
    }
    return $false
}

$sw = [System.Diagnostics.Stopwatch]::StartNew()
$lock = $null
$errors = [System.Collections.Generic.List[object]]::new()
$warnings = [System.Collections.Generic.List[object]]::new()

try {
    $lock = Acquire-TrackerLock

    $wavesInfo = if (Get-Command Read-WavesFile -ErrorAction SilentlyContinue) {
        Read-WavesFile -FeatureRoot $featureRoot
    }
    else {
        [pscustomobject]@{ Exists = $false; Path = ''; Mode = 'sequential'; BranchPrefix = 'feat'; Waves = @(); ByNumber = @{}; Errors = @() }
    }
    foreach ($wErr in $wavesInfo.Errors) {
        Add-Finding $errors 'ERROR' 'waves.md' $wErr
    }
    $wave1OpenSequential = $wavesInfo.Exists -and $wavesInfo.Mode -eq 'sequential' -and $wavesInfo.ByNumber.ContainsKey(1) -and $wavesInfo.ByNumber[1].status -eq 'open'
    if ($wavesInfo.Exists) {
        $seenOpen = $false
        foreach ($wRow in $wavesInfo.Waves) {
            if ($wRow.status -eq 'open') { $seenOpen = $true }
            elseif ($wRow.status -eq 'merged' -and $seenOpen) {
                Add-Finding $warnings 'WARN' 'waves.md' ("wave {0} is 'merged' after an earlier 'open' wave" -f $wRow.number)
            }
        }
    }

    $tickets = [hashtable]::new()
    $order = [System.Collections.Generic.List[object]]::new()

    # Pass 1: parse headers, classify each Blocked-by piece, collect edge numbers.
    $files = Get-ChildItem -LiteralPath $issuesRoot -File -Filter '*.md' | Sort-Object Name
    foreach ($file in $files) {
        if ($file.Name -notmatch '^(\d+)-(.+)\.md$') { continue }
        $number = [int]$Matches[1]

        if ($tickets.ContainsKey($number)) {
            Add-Finding $errors 'ERROR' $file.Name ("duplicate ticket number {0} (also in {1})" -f $number, $tickets[$number].File)
            continue
        }

        $body = [System.IO.File]::ReadAllText($file.FullName, [System.Text.Encoding]::UTF8)
        $header = ($body -split '(?m)^##\s+Comments[ \t]*\r?$')[0]
        $titleMatch = [regex]::Match($header, '(?m)^#\s+([^\r\n]+)')
        $headingNumber = $null
        if ($titleMatch.Success -and $titleMatch.Groups[1].Value -match '^\s*(\d+)\s*:\s*') {
            $headingNumber = [int]$Matches[1]
        }

        $status = (Get-HeaderValue -Header $header -Name 'Status').ToLowerInvariant()
        $type = (Get-HeaderValue -Header $header -Name 'Type').ToLowerInvariant()
        if ([string]::IsNullOrWhiteSpace($type)) { $type = 'implementation' }
        $blockedBy = Get-HeaderValue -Header $header -Name 'Blocked by'
        $waveRaw = Get-HeaderValue -Header $header -Name 'Wave'
        $waveNum = $null

        $ticket = [pscustomobject]@{
            Number        = $number
            File          = $file.Name
            Status        = $status
            Type          = $type
            HeadingNumber = $headingNumber
            Wave          = $null
            Blockers      = [System.Collections.Generic.List[int]]::new()
            PendingEdges  = [System.Collections.Generic.List[int]]::new()
        }
        $tickets[$number] = $ticket
        $order.Add($ticket)

        $isTerminal = $ticket.Status -in $terminalStatuses
        if ($isTerminal) { $findings = $warnings; $tag = 'WARN' } else { $findings = $errors; $tag = 'ERROR' }

        if (-not [string]::IsNullOrWhiteSpace($waveRaw)) {
            if ($waveRaw -match '^[1-9]\d*$') {
                $waveNum = [int]$waveRaw
                $ticket.Wave = $waveNum
                if ($ticket.Type -ne 'implementation') {
                    Add-Finding $warnings 'WARN' $ticket.File ("non-implementation ticket declares Wave '{0}' (wave gating applies to implementation tickets only)" -f $waveNum)
                }
                if ($wavesInfo.Exists) {
                    if (-not $wavesInfo.ByNumber.ContainsKey($waveNum)) {
                        Add-Finding $findings $tag $ticket.File ("Wave {0} is not declared in waves.md" -f $waveNum)
                    }
                    elseif (-not $isTerminal -and $ticket.Type -eq 'implementation' -and $wavesInfo.ByNumber[$waveNum].status -eq 'merged') {
                        Add-Finding $errors 'ERROR' $ticket.File ("open implementation ticket belongs to already-merged Wave {0}" -f $waveNum)
                    }
                }
                elseif ($waveNum -gt 1) {
                    Add-Finding $findings $tag $ticket.File ("Wave {0} > 1 requires .scratch/{1}/waves.md" -f $waveNum, $Feature)
                }
            }
            else {
                Add-Finding $findings $tag $ticket.File ("malformed Wave '{0}' (expected a positive integer)" -f $waveRaw)
            }
        }
        elseif ($wavesInfo.Exists -and -not $isTerminal -and $ticket.Type -eq 'implementation') {
            if ($ticket.Status -eq 'claimed' -and $wave1OpenSequential) {
                $ticket.Wave = 1
                Add-Finding $warnings 'WARN' $ticket.File 'claimed implementation ticket omits **Wave:** (defaulting to active sequential Wave 1)'
            }
            else {
                Add-Finding $errors 'ERROR' $ticket.File 'missing **Wave:** header (required for open implementation tickets when waves.md is present)'
            }
        }

        if ([string]::IsNullOrWhiteSpace($ticket.Status)) {
            Add-Finding $warnings 'WARN' $ticket.File 'missing or empty **Status:** header'
        }
        elseif ($ticket.Status -notin $validStatuses) {
            Add-Finding $warnings 'WARN' $ticket.File ("unrecognized Status '{0}' (expected one of: {1})" -f $ticket.Status, ($validStatuses -join ', '))
        }
        if ($null -ne $headingNumber -and $headingNumber -ne $number) {
            Add-Finding $findings $tag $ticket.File ("heading number {0} differs from filename number {1}" -f $headingNumber, $number)
        }
        if ($ticket.Type -notin $validTypes) {
            Add-Finding $findings $tag $ticket.File ("malformed Type '{0}'" -f $ticket.Type)
        }

        if ([string]::IsNullOrWhiteSpace($blockedBy)) {
            Add-Finding $warnings 'WARN' $ticket.File 'missing or empty **Blocked by:** header (dispatch reads it as None)'
            continue
        }
        if ($blockedBy -match '^None\b') { continue }

        foreach ($piece in ($blockedBy -split $pieceSplitPattern)) {
            $piece = $piece.Trim()
            if ([string]::IsNullOrWhiteSpace($piece)) { continue }

            if ($piece -match $cleanRefPattern) {
                $ticket.PendingEdges.Add([int]$Matches[1])
                continue
            }

            $numberMatch = [regex]::Match($piece, $numberPattern)
            if ($numberMatch.Success) {
                $ticket.PendingEdges.Add([int]$numberMatch.Groups[1].Value)
                if ($piece -match $rangePattern) {
                    Add-Finding $warnings 'WARN' $ticket.File ("range syntax '{0}' is read as blocker {1} only; list every number explicitly" -f $piece, $numberMatch.Groups[1].Value)
                }
                else {
                    Add-Finding $warnings 'WARN' $ticket.File ("narrative blocker '{0}' is read as blocker {1} only; use a clean NN or NN-slug reference" -f $piece, $numberMatch.Groups[1].Value)
                }
            }
            else {
                Add-Finding $findings $tag $ticket.File ("unrecognized blocker '{0}' (no ticket number); use NN or NN-slug references only" -f $piece)
            }
        }
    }

    # Pass 2a: resolve all edge targets first, so cycle checks see the full graph.
    foreach ($ticket in $order) {
        $isTerminal = $ticket.Status -in $terminalStatuses
        if ($isTerminal) { $findings = $warnings; $tag = 'WARN' } else { $findings = $errors; $tag = 'ERROR' }

        foreach ($blocker in $ticket.PendingEdges) {
            $ticket.Blockers.Add($blocker)
            if (-not $tickets.ContainsKey($blocker)) {
                Add-Finding $findings $tag $ticket.File ("blocker {0} does not match any ticket" -f $blocker)
            }
        }
    }

    # Pass 2b: cycle detection and cross-wave dependency direction check over the complete graph.
    foreach ($ticket in $order) {
        if ($ticket.Blockers.Count -eq 0) { continue }
        $isTerminal = $ticket.Status -in $terminalStatuses
        if ($isTerminal) { $findings = $warnings; $tag = 'WARN' } else { $findings = $errors; $tag = 'ERROR' }

        foreach ($blocker in $ticket.Blockers) {
            if (Test-PathToTicket -From $blocker -Target $ticket.Number -Seen @{} -ByNumber $tickets) {
                Add-Finding $findings $tag $ticket.File ("blocker {0} depends on this ticket (cycle)" -f $blocker)
                break
            }
        }

        if ($ticket.Type -eq 'implementation' -and $null -ne $ticket.Wave) {
            foreach ($blocker in $ticket.Blockers) {
                if (-not $tickets.ContainsKey($blocker)) { continue }
                $bt = $tickets[$blocker]
                if ($bt.Type -eq 'implementation' -and $null -ne $bt.Wave -and $bt.Wave -gt $ticket.Wave) {
                    Add-Finding $findings $tag $ticket.File ("Wave {0} ticket is blocked by later Wave {1} ticket {2}" -f $ticket.Wave, $bt.Wave, $bt.File)
                }
            }
        }
    }

    # Pass 3: check spec.md metadata (non-blocking warning for stacked-PR base safety).
    $specFile = Join-Path (Split-Path -Parent $issuesRoot) 'spec.md'
    if (Test-Path -LiteralPath $specFile -PathType Leaf) {
        $specBody = [System.IO.File]::ReadAllText($specFile, [System.Text.Encoding]::UTF8)
        if ([string]::IsNullOrWhiteSpace((Get-HeaderValue -Header $specBody -Name 'Base branch'))) {
            Add-Finding $warnings 'WARN' 'spec.md' 'missing **Base branch:** header (record the PR target branch, e.g. main or feat/<parent>, so stacked PRs never target the wrong base)'
        }
    }

    foreach ($f in $errors) { Write-Output ("ERROR {0}: {1}" -f $f.File, $f.Message) }
    foreach ($f in $warnings) { Write-Output ("WARN  {0}: {1}" -f $f.File, $f.Message) }
    Write-Output ("{0} tickets checked: {1} error(s), {2} warning(s) in {3:N0} ms" -f $order.Count, $errors.Count, $warnings.Count, $sw.ElapsedMilliseconds)
}
finally {
    if ($null -ne $lock) { $lock.Dispose() }
}

if ($errors.Count -gt 0) { exit 1 }
exit 0
