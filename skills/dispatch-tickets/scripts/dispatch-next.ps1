[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$MainWorktree,

    [Parameter(Mandatory)]
    [string]$Feature,

    [Parameter(Mandatory)]
    [ValidateRange(1, 1000)]
    [int]$MaxSessions,

    [string]$ThreadsJson = ''
)

$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($ThreadsJson)) {
    if ([Console]::IsInputRedirected) {
        $ThreadsJson = [Console]::In.ReadToEnd()
    }
    if ([string]::IsNullOrWhiteSpace($ThreadsJson)) {
        $ThreadsJson = '[]'
    }
}
$featureRoot = Join-Path $MainWorktree (Join-Path '.scratch' $Feature)
$issuesRoot = Join-Path $featureRoot 'issues'
$lockPath = Join-Path $MainWorktree '.scratch/.locks/tracker.lock'
$wavesHelper = Join-Path $MainWorktree 'scripts/_waves.ps1'
if ([System.IO.File]::Exists($wavesHelper)) {
    . $wavesHelper
}

$activeStatuses = @('preparing', 'queued', 'starting', 'running', 'waiting')
$deadStatuses = @('failed', 'interrupted', 'cancelled')
$terminalTicketStatuses = @('resolved', 'closed', 'wontfix')
$retiredTicketStatuses = @('closed', 'wontfix')
$validTypes = @('implementation', 'grilling', 'research', 'prototype', 'task')

function Get-Field {
    param([AllowNull()]$Object, [Parameter(Mandatory)][string]$Name)
    if ($null -eq $Object) { return $null }
    if ($Object -is [System.Collections.IDictionary]) { return $Object[$Name] }
    $prop = $Object.PSObject.Properties[$Name]
    if ($null -ne $prop) { return $prop.Value }
    return $null
}

function Read-JsonArray {
    param([AllowNull()][string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return @() }
    $Text = $Text.TrimStart([char]0xFEFF)
    if ([string]::IsNullOrWhiteSpace($Text)) { return @() }
    $value = $Text | ConvertFrom-Json
    if ($null -eq $value) { return @() }
    return @($value)
}

function Get-HeaderValue {
    param([Parameter(Mandatory)][string]$Header, [Parameter(Mandatory)][string]$Name)
    $pattern = "(?im)^\s*(?:\*\*)?${Name}:\*{0,2}\s*([^\r\n]+)"
    $match = [regex]::Match($Header, $pattern)
    if ($match.Success) { return $match.Groups[1].Value.Trim() }
    return ''
}

function Normalize-Key {
    param([AllowNull()][string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return '' }
    return (($Value.ToLowerInvariant()) -replace '[\s:：,，、;；/\\\-–—]+', '')
}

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
    foreach ($next in @($ByNumber[$From].blockers)) {
        if (Test-PathToTicket -From $next -Target $Target -Seen $Seen -ByNumber $ByNumber) {
            return $true
        }
    }
    return $false
}

if (-not [System.IO.Directory]::Exists($issuesRoot)) {
    throw "Published ticket directory does not exist: $issuesRoot"
}

$lock = $null
try {
    $lock = Acquire-TrackerLock
    $threads = @(Read-JsonArray $ThreadsJson)
    $wavesInfo = if (Get-Command Read-WavesFile -ErrorAction SilentlyContinue) {
        Read-WavesFile -FeatureRoot $featureRoot
    }
    else {
        [pscustomobject]@{ Exists = $false; Path = ''; Mode = 'sequential'; BranchPrefix = 'feat'; Waves = @(); ByNumber = @{}; Errors = @() }
    }
    $branchPrefix = if ($wavesInfo.PSObject.Properties['BranchPrefix'] -and -not [string]::IsNullOrWhiteSpace($wavesInfo.BranchPrefix)) {
        $wavesInfo.BranchPrefix
    }
    else {
        'feat'
    }
    $activeWaveRow = $null
    if ($wavesInfo.Exists) {
        $activeWaveRow = @($wavesInfo.Waves | Where-Object { $_.status -eq 'open' }) | Select-Object -First 1
    }
    $wave1OpenSequential = $wavesInfo.Exists -and $wavesInfo.Mode -eq 'sequential' -and $wavesInfo.ByNumber.ContainsKey(1) -and $wavesInfo.ByNumber[1].status -eq 'open'

    $specBaseBranch = 'main'
    $specPath = Join-Path $featureRoot 'spec.md'
    if ([System.IO.File]::Exists($specPath)) {
        $specRaw = [System.IO.File]::ReadAllText($specPath, [System.Text.Encoding]::UTF8)
        $specBase = (Get-HeaderValue -Header $specRaw -Name 'Base branch').Trim().Trim('`')
        if (-not [string]::IsNullOrWhiteSpace($specBase)) {
            $specBaseBranch = $specBase
        }
    }

    $tickets = [System.Collections.Generic.List[object]]::new()
    $byNumber = @{}
    $files = Get-ChildItem -LiteralPath $issuesRoot -File -Filter '*.md' | Sort-Object Name
    foreach ($file in $files) {
        if ($file.Name -notmatch '^(\d+)-(.+)\.md$') { continue }
        $number = [int]$Matches[1]
        if ($byNumber.ContainsKey($number)) {
            throw "Duplicate ticket number $number."
        }

        $body = [System.IO.File]::ReadAllText($file.FullName, [System.Text.Encoding]::UTF8)
        $header = ($body -split '(?m)^##\s+Comments[ \t]*\r?$')[0]
        $titleMatch = [regex]::Match($header, '(?m)^#\s+([^\r\n]+)')
        $title = if ($titleMatch.Success) { $titleMatch.Groups[1].Value.Trim() } else { $file.BaseName }
        $titleNumber = $null
        $titleName = $title
        if ($title -match '^\s*(\d+)\s*:\s*(.+?)\s*$') {
            $titleNumber = [int]$Matches[1]
            $titleName = $Matches[2].Trim()
        }

        $status = (Get-HeaderValue -Header $header -Name 'Status').Trim()
        $type = (Get-HeaderValue -Header $header -Name 'Type').Trim().ToLowerInvariant()
        if ([string]::IsNullOrWhiteSpace($type)) { $type = 'implementation' }
        $blockedBy = (Get-HeaderValue -Header $header -Name 'Blocked by').Trim()
        $waveRaw = (Get-HeaderValue -Header $header -Name 'Wave').Trim()
        $waveNum = if ($type -eq 'implementation') { 1 } else { $null }
        $waveError = $null
        if (-not [string]::IsNullOrWhiteSpace($waveRaw)) {
            if ($waveRaw -match '^[1-9]\d*$') {
                $waveNum = [int]$waveRaw
            }
            else {
                $waveNum = $null
                $waveError = "Malformed Wave '$waveRaw' (expected a positive integer)."
            }
        }
        elseif ($wavesInfo.Exists -and $type -eq 'implementation' -and $status.ToLowerInvariant() -notin $terminalTicketStatuses) {
            if ($status.ToLowerInvariant() -eq 'claimed' -and $wave1OpenSequential) {
                $waveNum = 1
            }
            else {
                $waveNum = $null
                $waveError = 'Missing **Wave:** header while waves.md is present.'
            }
        }

        $ticket = [ordered]@{
            number      = $number
            file        = $file.Name
            slug        = $file.BaseName
            path        = $file.FullName
            title       = $title
            titleName   = $titleName
            type        = $type
            wave        = $waveNum
            status      = $status
            statusKey   = $status.ToLowerInvariant()
            blockedBy   = $blockedBy
            blockers    = @()
            missing     = @()
            edgeErrors  = @()
            cycle       = $false
            badType     = $type -notin $validTypes
        }
        if ($null -ne $waveError) {
            $ticket.edgeErrors += $waveError
        }
        elseif ($wavesInfo.Exists -and $type -eq 'implementation' -and $null -ne $waveNum) {
            if (-not $wavesInfo.ByNumber.ContainsKey($waveNum)) {
                $ticket.edgeErrors += "Wave $waveNum is not declared in waves.md."
            }
            elseif ($ticket.statusKey -notin $terminalTicketStatuses -and $wavesInfo.ByNumber[$waveNum].status -eq 'merged') {
                $ticket.edgeErrors += "Open implementation ticket belongs to already-merged Wave $waveNum."
            }
        }
        if ($null -ne $titleNumber -and $titleNumber -ne $number) {
            $ticket.edgeErrors += 'Filename number and heading number differ.'
        }

        $tickets.Add($ticket)
        $byNumber[$number] = $ticket
    }

    foreach ($ticket in $tickets) {
        if ([string]::IsNullOrWhiteSpace($ticket.blockedBy) -or $ticket.blockedBy -match '^None\b') {
            continue
        }
        $blockerNumbers = [System.Collections.Generic.HashSet[int]]::new()
        foreach ($piece in ($ticket.blockedBy -split '[,，、]')) {
            $piece = $piece.Trim()
            if ([string]::IsNullOrWhiteSpace($piece)) { continue }

            $matched = $false
            $numberMatch = [regex]::Match($piece, '(?<!\d)0*(\d+)(?!\d)')
            if ($numberMatch.Success) {
                [void]$blockerNumbers.Add([int]$numberMatch.Groups[1].Value)
                $matched = $true
            }
            else {
                $pieceKey = Normalize-Key $piece
                foreach ($candidate in $tickets) {
                    $candidateKey = Normalize-Key $candidate.titleName
                    if (-not [string]::IsNullOrWhiteSpace($candidateKey) -and $pieceKey.Contains($candidateKey)) {
                        [void]$blockerNumbers.Add($candidate.number)
                        $matched = $true
                        break
                    }
                }
            }
            if (-not $matched) {
                $ticket.edgeErrors += "Unrecognized blocker '$piece'."
            }
        }
        $ticket.blockers = @($blockerNumbers | Sort-Object)
    }

    foreach ($ticket in $tickets) {
        $ticket.missing = @($ticket.blockers | Where-Object { -not $byNumber.ContainsKey($_) })
        foreach ($blocker in @($ticket.blockers)) {
            if (Test-PathToTicket -From $blocker -Target $ticket.number -Seen @{} -ByNumber $byNumber) {
                $ticket.cycle = $true
                break
            }
        }
        if ($wavesInfo.Exists -and $ticket.type -eq 'implementation' -and $null -ne $ticket.wave) {
            foreach ($blocker in @($ticket.blockers)) {
                if (-not $byNumber.ContainsKey($blocker)) { continue }
                $bt = $byNumber[$blocker]
                if ($bt.type -eq 'implementation' -and $null -ne $bt.wave -and $bt.wave -gt $ticket.wave) {
                    $ticket.edgeErrors += "Wave $($ticket.wave) ticket is blocked by later Wave $($bt.wave) ticket $($bt.file)."
                }
            }
        }
    }

    $occupied = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $waitingUser = [System.Collections.Generic.List[object]]::new()
    $waitingHuman = [System.Collections.Generic.List[object]]::new()
    $needsAttention = [System.Collections.Generic.List[object]]::new()
    $interrupted = [System.Collections.Generic.List[object]]::new()

    foreach ($ticket in $tickets) {
        if ($ticket.statusKey -in $terminalTicketStatuses) { continue }

        if ($ticket.statusKey -eq 'waiting-human') {
            $bodyText = [System.IO.File]::ReadAllText($ticket.path, [System.Text.Encoding]::UTF8)
            $noteMatch = [regex]::Matches($bodyText, '(?m)^-\s+\d{4}-\d{2}-\d{2}\s+waiting-human\.\s*(.+?)\r?$') | Select-Object -Last 1
            $note = if ($noteMatch) { $noteMatch.Groups[1].Value.Trim() } else { '' }
            $waitingHuman.Add([ordered]@{
                file   = $ticket.file
                title  = $ticket.title
                status = $ticket.status
                note   = $note
            })
            continue
        }

        $expectedTitle = "$Feature / $($ticket.file)"
        $matchingThreads = @($threads | Where-Object {
            $t = [string](Get-Field $_ 'title')
            $t -eq $expectedTitle -or $t.Contains($ticket.file)
        })
        $latestThread = if ($matchingThreads.Count -gt 0) { $matchingThreads[0] } else { $null }
        $threadStatus = if ($null -ne $latestThread) { ([string](Get-Field $latestThread 'status')).ToLowerInvariant() } else { '' }
        $threadLink = if ($null -ne $latestThread) { [string](Get-Field $latestThread 'link') } else { '' }
        $threadId = if ($null -ne $latestThread) { [string](Get-Field $latestThread 'threadId') } else { '' }
        $pendingReq = 0
        if ($null -ne $latestThread) {
            $rawPending = Get-Field $latestThread 'pendingRequestCount'
            if ($null -ne $rawPending) { $pendingReq = [int]$rawPending }
        }

        if ($ticket.statusKey -eq 'claimed') {
            [void]$occupied.Add($ticket.file)
            if ($pendingReq -gt 0) {
                $waitingUser.Add([ordered]@{
                    file     = $ticket.file
                    title    = $ticket.title
                    threadId = $threadId
                    link     = $threadLink
                    reason   = 'pending-request'
                })
            }
            elseif ($null -eq $latestThread -or $threadStatus -in $deadStatuses) {
                $abandon = @(
                    "git -C `"$MainWorktree`" worktree remove --force .worktrees/$Feature/$($ticket.slug)",
                    "git -C `"$MainWorktree`" branch -D $Feature/$($ticket.slug)"
                )
                $interrupted.Add([ordered]@{
                    file           = $ticket.file
                    title          = $ticket.title
                    status         = if ($null -eq $latestThread) { 'thread-not-found' } else { $threadStatus }
                    link           = $threadLink
                    abandonCommand = ($abandon -join '; ')
                })
            }
            elseif ($threadStatus -in @('completed', 'idle')) {
                $needsAttention.Add([ordered]@{
                    file     = $ticket.file
                    title    = $ticket.title
                    status   = $threadStatus
                    threadId = $threadId
                    link     = $threadLink
                    reason   = 'Thread is completed/idle while ticket remains claimed with no pending request; check if it awaits manual action, failed to merge, or should be set to waiting-human/resolved.'
                })
            }
        }
        elseif ($threadStatus -in $activeStatuses) {
            [void]$occupied.Add($ticket.file)
            if ($pendingReq -gt 0) {
                $waitingUser.Add([ordered]@{
                    file     = $ticket.file
                    title    = $ticket.title
                    threadId = $threadId
                    link     = $threadLink
                    reason   = 'pending-request'
                })
            }
        }
    }

    $blocked = [System.Collections.Generic.List[object]]::new()
    $blockedExternal = [System.Collections.Generic.List[object]]::new()
    $pending = [System.Collections.Generic.List[object]]::new()
    $warnings = [System.Collections.Generic.List[string]]::new()
    $waveBlocked = [System.Collections.Generic.List[object]]::new()
    foreach ($wErr in $wavesInfo.Errors) {
        $warnings.Add("waves.md: $wErr")
    }

    foreach ($ticket in $tickets) {
        if ($ticket.statusKey -in $terminalTicketStatuses) { continue }
        if ($ticket.badType) {
            $warnings.Add("Malformed type '$($ticket.type)' on $($ticket.file).")
            continue
        }
        if ($ticket.missing.Count -gt 0 -or $ticket.edgeErrors.Count -gt 0 -or $ticket.cycle) {
            $blocked.Add([ordered]@{
                file       = $ticket.file
                title      = $ticket.title
                missing    = @($ticket.missing)
                edgeErrors = @($ticket.edgeErrors)
                cycle      = $ticket.cycle
            })
            continue
        }
        $unresolved = @($ticket.blockers | Where-Object {
            $byNumber.ContainsKey($_) -and $byNumber[$_].statusKey -ne 'resolved'
        })
        if ($unresolved.Count -gt 0) {
            $blocked.Add([ordered]@{
                file     = $ticket.file
                title    = $ticket.title
                blockers = @($unresolved | ForEach-Object { $byNumber[$_].file })
                retired  = @($unresolved | Where-Object { $byNumber[$_].statusKey -in $retiredTicketStatuses } | ForEach-Object { $byNumber[$_].file })
            })
            continue
        }
        if ($ticket.statusKey -eq 'blocked-external') {
            $blockedExternal.Add([ordered]@{
                file   = $ticket.file
                title  = $ticket.title
                status = $ticket.status
            })
            continue
        }
        if ($ticket.statusKey -notin @('ready-for-agent', 'claimed', 'waiting-human')) {
            $pending.Add([ordered]@{
                file   = $ticket.file
                title  = $ticket.title
                status = $ticket.status
            })
        }
    }

    $retiredBlockers = [System.Collections.Generic.List[object]]::new()
    foreach ($rt in @($tickets | Where-Object { $_.statusKey -in $retiredTicketStatuses })) {
        $dependents = @($tickets | Where-Object {
            $_.statusKey -notin $terminalTicketStatuses -and $_.blockers -contains $rt.number
        } | ForEach-Object { [ordered]@{ file = $_.file; title = $_.title } })
        if ($dependents.Count -gt 0) {
            $retiredBlockers.Add([ordered]@{
                file       = $rt.file
                title      = $rt.title
                status     = $rt.status
                dependents = $dependents
            })
        }
    }

    $launch = [System.Collections.Generic.List[object]]::new()
    $frontier = [System.Collections.Generic.List[object]]::new()
    $freeSlots = [Math]::Max(0, $MaxSessions - $occupied.Count)
    $activeWaveNum = if ($null -ne $activeWaveRow) { [int]$activeWaveRow.number } else { 1 }
    $activeMode = $wavesInfo.Mode
    $activeIntegrationBranch = if (Get-Command Get-WaveIntegrationBranch -ErrorAction SilentlyContinue) {
        Get-WaveIntegrationBranch -Feature $Feature -Mode $activeMode -Wave $activeWaveNum -BranchPrefix $branchPrefix
    }
    else {
        "$branchPrefix/$Feature"
    }
    $activeIntegrationTree = Join-Path $MainWorktree (Join-Path '.worktrees' $activeIntegrationBranch)

    foreach ($ticket in ($tickets | Sort-Object number)) {
        if ($ticket.statusKey -ne 'ready-for-agent' -or $ticket.badType -or $ticket.cycle -or $ticket.missing.Count -gt 0 -or $ticket.edgeErrors.Count -gt 0) {
            continue
        }
        $unresolved = @($ticket.blockers | Where-Object {
            $byNumber.ContainsKey($_) -and $byNumber[$_].statusKey -ne 'resolved'
        })
        if ($unresolved.Count -gt 0 -or $occupied.Contains($ticket.file)) { continue }

        # Wave-gate implementation tickets only; non-implementation tickets stay unblocked across wave pauses.
        if ($wavesInfo.Exists -and $ticket.type -eq 'implementation') {
            if ($null -eq $activeWaveRow -or $ticket.wave -gt $activeWaveNum) {
                $waveBlocked.Add([ordered]@{
                    file       = $ticket.file
                    title      = $ticket.title
                    wave       = $ticket.wave
                    activeWave = if ($null -ne $activeWaveRow) { $activeWaveNum } else { $null }
                    reason     = 'awaiting-earlier-wave-merge'
                })
                continue
            }
            if ($wavesInfo.Errors.Count -gt 0) {
                continue
            }
        }

        if ($launch.Count -lt $freeSlots) {
            $entry = [ordered]@{
                file        = $ticket.file
                path        = $ticket.path
                title       = $ticket.title
                type        = $ticket.type
                threadTitle = "$Feature / $($ticket.file)"
            }
            if ($ticket.type -eq 'implementation') {
                $entry.wave = $ticket.wave
                $entry.integrationBranch = $activeIntegrationBranch
                $entry.integrationWorktree = $activeIntegrationTree
            }
            $launch.Add($entry)
        }
        else {
            $frontier.Add([ordered]@{
                file   = $ticket.file
                title  = $ticket.title
                type   = $ticket.type
                reason = 'session-cap'
            })
        }
    }

    $hasImplLaunch = @($launch | Where-Object { $_.type -eq 'implementation' }).Count -gt 0
    if ($hasImplLaunch) {
        if (-not [System.IO.Directory]::Exists($activeIntegrationTree)) {
            $baseHint = if ($activeMode -eq 'sub-pr') { "$branchPrefix/$Feature" } else { $specBaseBranch }
            $warnings.Add("Missing integration worktree '$activeIntegrationTree'; create $activeIntegrationBranch from $baseHint before running implementation tickets (otherwise the first ticket creates it under tracker.lock).")
        }
    }

    $waveComplete = $null
    if ($wavesInfo.Exists -and $wavesInfo.Errors.Count -eq 0 -and $null -ne $activeWaveRow) {
        $activeWaveImplTickets = @($tickets | Where-Object {
            $_.type -eq 'implementation' -and $_.wave -eq $activeWaveNum
        })
        $activeWaveOpenImpl = @($activeWaveImplTickets | Where-Object {
            $_.statusKey -notin $terminalTicketStatuses
        }).Count
        $activeWaveResolvedImpl = @($activeWaveImplTickets | Where-Object {
            $_.statusKey -eq 'resolved'
        }).Count
        $laterOpenWaves = @($wavesInfo.Waves | Where-Object { $_.status -eq 'open' -and $_.number -gt $activeWaveNum }).Count
        if ($activeWaveOpenImpl -eq 0 -and $activeWaveResolvedImpl -gt 0) {
            $targetBranch = Get-WaveTargetBranch -Feature $Feature -Mode $activeMode -PrimaryBranch $specBaseBranch -BranchPrefix $branchPrefix
            $verifySlot = Get-WaveVerifySlot -Feature $Feature -Mode $activeMode -Wave $activeWaveNum -BranchPrefix $branchPrefix
            $prThreadTitle = "$Feature / wave-$activeWaveNum-pr"
            $activeWaveThreads = [System.Collections.Generic.List[object]]::new()
            foreach ($wt in $activeWaveImplTickets) {
                $expectedTitle = "$Feature / $($wt.file)"
                $m = @($threads | Where-Object {
                    $t = [string](Get-Field $_ 'title')
                    ($t -eq $expectedTitle -or $t.Contains($wt.file)) -and (([string](Get-Field $_ 'status')).ToLowerInvariant() -in $activeStatuses)
                })
                foreach ($th in $m) {
                    $activeWaveThreads.Add([ordered]@{
                        title  = [string](Get-Field $th 'title')
                        status = ([string](Get-Field $th 'status')).ToLowerInvariant()
                        link   = [string](Get-Field $th 'link')
                    })
                }
            }
            $prMatches = @($threads | Where-Object { ([string](Get-Field $_ 'title')) -eq $prThreadTitle })
            $prThread = $null
            if ($prMatches.Count -gt 0) {
                $pStatus = ([string](Get-Field $prMatches[0] 'status')).ToLowerInvariant()
                $prThread = [ordered]@{
                    title    = [string](Get-Field $prMatches[0] 'title')
                    status   = $pStatus
                    link     = [string](Get-Field $prMatches[0] 'link')
                    isActive = ($pStatus -in $activeStatuses)
                }
            }
            $waveComplete = [ordered]@{
                wave              = $activeWaveNum
                title             = $activeWaveRow.title
                mode              = $activeMode
                branch            = $activeIntegrationBranch
                targetBranch      = $targetBranch
                verifySlot        = $verifySlot
                isFinalWave       = ($laterOpenWaves -eq 0)
                prThreadTitle     = $prThreadTitle
                activeWaveThreads = [object[]]$activeWaveThreads.ToArray()
                prThread          = $prThread
                syncCommand       = "pwsh -NoProfile -File scripts/_merge-sync.ps1 -Feature $Feature -Wave $activeWaveNum -PullRequest <number>"
            }
        }
    }

    $openCount = @($tickets | Where-Object { $_.statusKey -notin $terminalTicketStatuses }).Count
    $allDone = ($tickets.Count -gt 0) -and ($openCount -eq 0)

    $featurePr = $null
    if ($allDone -and $null -eq $waveComplete) {
        $featBranch = "$branchPrefix/$Feature"
        $featTree = Join-Path $MainWorktree (Join-Path '.worktrees' $featBranch)
        if ([System.IO.Directory]::Exists($featTree)) {
            $prThreadTitle = "$Feature / feature-pr"
            $activeFeatureThreads = @($threads | Where-Object {
                (([string](Get-Field $_ 'status')).ToLowerInvariant() -in $activeStatuses)
            } | ForEach-Object {
                [ordered]@{
                    title  = [string](Get-Field $_ 'title')
                    status = ([string](Get-Field $_ 'status')).ToLowerInvariant()
                    link   = [string](Get-Field $_ 'link')
                }
            })
            $prMatches = @($threads | Where-Object { ([string](Get-Field $_ 'title')) -eq $prThreadTitle })
            $prThread = $null
            if ($prMatches.Count -gt 0) {
                $pStatus = ([string](Get-Field $prMatches[0] 'status')).ToLowerInvariant()
                $prThread = [ordered]@{
                    title    = [string](Get-Field $prMatches[0] 'title')
                    status   = $pStatus
                    link     = [string](Get-Field $prMatches[0] 'link')
                    isActive = ($pStatus -in $activeStatuses)
                }
            }
            $featVerifySlot = if (Get-Command Get-WaveVerifySlot -ErrorAction SilentlyContinue) {
                Get-WaveVerifySlot -Feature $Feature -Mode 'sequential' -BranchPrefix $branchPrefix
            }
            elseif ($branchPrefix -ne 'feat') {
                "branches/$branchPrefix/$Feature"
            }
            else {
                "features/$Feature"
            }
            $featurePr = [ordered]@{
                branch        = $featBranch
                targetBranch  = $specBaseBranch
                verifySlot    = $featVerifySlot
                prThreadTitle = $prThreadTitle
                activeThreads = [object[]]$activeFeatureThreads
                prThread      = $prThread
                syncCommand   = "pwsh -NoProfile -File scripts/_merge-sync.ps1 -Feature $Feature -PullRequest <number>"
            }
        }
    }

    $output = [ordered]@{
        feature         = $Feature
        branchPrefix    = $branchPrefix
        waveMode        = $activeMode
        activeWave      = if ($wavesInfo.Exists -and $null -ne $activeWaveRow) { $activeWaveNum } else { $null }
        waveComplete    = $waveComplete
        featurePr       = $featurePr
        totalTickets    = $tickets.Count
        allDone         = $allDone
        maxSessions     = $MaxSessions
        occupied        = @($occupied | Sort-Object)
        launch          = [object[]]$launch.ToArray()
        frontier        = [object[]]$frontier.ToArray()
        waveBlocked     = [object[]]$waveBlocked.ToArray()
        waitingUser     = [object[]]$waitingUser.ToArray()
        waitingHuman    = [object[]]$waitingHuman.ToArray()
        needsAttention  = [object[]]$needsAttention.ToArray()
        interrupted     = [object[]]$interrupted.ToArray()
        blocked         = [object[]]$blocked.ToArray()
        blockedExternal = [object[]]$blockedExternal.ToArray()
        pending         = [object[]]$pending.ToArray()
        retiredBlockers = [object[]]$retiredBlockers.ToArray()
        warnings        = [object[]]$warnings.ToArray()
    }
    $output | ConvertTo-Json -Depth 10 -Compress
}
finally {
    if ($null -ne $lock) { $lock.Dispose() }
}
