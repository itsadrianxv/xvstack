# Shared PR-wave manifest (.scratch/<feature>/waves.md) parser and atomic updater.
# Dot-sourced by _lint-tickets.ps1, _merge-ticket.ps1, _merge-sync.ps1, and dispatch-next.ps1.

function Read-WavesFile {
    param(
        [Parameter(Mandatory)]
        [string]$FeatureRoot
    )

    $wavesPath = Join-Path $FeatureRoot 'waves.md'
    $errors = [System.Collections.Generic.List[string]]::new()
    $waves = [System.Collections.Generic.List[object]]::new()
    $byNumber = @{}

    if (-not [System.IO.File]::Exists($wavesPath)) {
        return [pscustomobject]@{
            Exists       = $false
            Path         = $wavesPath
            Mode         = 'sequential'
            BranchPrefix = 'feat'
            Waves        = @()
            ByNumber     = $byNumber
            Errors       = @()
        }
    }

    $raw = [System.IO.File]::ReadAllText($wavesPath, [System.Text.UTF8Encoding]::new($false))
    $modeMatch = [regex]::Match($raw, '(?im)^\s*(?:\*\*)?Mode:\*{0,2}\s*([A-Za-z0-9_-]+)\s*$')
    $mode = ''
    if (-not $modeMatch.Success) {
        $errors.Add("Missing '**Mode:** sequential | sub-pr' header.")
    }
    else {
        $mode = $modeMatch.Groups[1].Value.Trim().ToLowerInvariant()
        if ($mode -notin @('sequential', 'sub-pr')) {
            $errors.Add("Invalid Mode '$mode' (expected 'sequential' or 'sub-pr').")
        }
    }

    $branchPrefix = 'feat'
    $prefixMatch = [regex]::Match($raw, '(?im)^\s*(?:\*\*)?Branch\s+prefix:\*{0,2}[ \t]*([^\r\n]*)$')
    if ($prefixMatch.Success) {
        $rawPrefix = $prefixMatch.Groups[1].Value.Trim().Trim('`').Trim()
        if ($rawPrefix -cmatch '^[a-z0-9-]+$') {
            $branchPrefix = $rawPrefix
        }
        else {
            $errors.Add("Invalid Branch prefix '$rawPrefix' (expected '^[a-z0-9-]+$').")
        }
    }

    $lines = $raw -split "\r?\n"
    $inTable = $false
    foreach ($line in $lines) {
        $trimmed = $line.Trim()
        if ($trimmed -match '^\|\s*Wave\s*\|\s*Title\s*\|\s*Status\s*\|\s*PR\s*\|$') {
            $inTable = $true
            continue
        }
        if (-not $inTable) { continue }
        if ($trimmed -match '^\|\s*[-:]+\s*\|') { continue }
        if (-not $trimmed.StartsWith('|')) {
            if ($waves.Count -gt 0) { break }
            continue
        }
        $cells = @($trimmed.Trim('|') -split '\|' | ForEach-Object { $_.Trim() })
        if ($cells.Count -lt 4) {
            $errors.Add("Table row has fewer than 4 columns: '$trimmed'.")
            continue
        }
        if ($cells[0] -notmatch '^[1-9]\d*$') {
            $errors.Add("Non-positive-integer wave number '$($cells[0])'.")
            continue
        }
        $num = [int]$cells[0]
        if ($byNumber.ContainsKey($num)) {
            $errors.Add("Duplicate wave number $num.")
            continue
        }
        $title = $cells[1]
        $status = $cells[2].ToLowerInvariant()
        $pr = $cells[3]
        if ([string]::IsNullOrWhiteSpace($title)) {
            $errors.Add("Wave $num is missing a Title.")
        }
        if ($status -notin @('open', 'merged')) {
            $errors.Add("Wave $num has invalid Status '$status' (expected 'open' or 'merged').")
        }
        if ($status -eq 'merged' -and $pr -notmatch '^#\d+$') {
            $errors.Add("Wave $num is marked 'merged' without a '#<number>' PR reference (found '$pr').")
        }
        $row = [ordered]@{
            number = $num
            title  = $title
            status = $status
            pr     = $pr
        }
        $waves.Add($row)
        $byNumber[$num] = $row
    }

    if ($waves.Count -eq 0) {
        $errors.Add("No wave rows found (expected table: | Wave | Title | Status | PR |).")
    }

    $sorted = @($waves | Sort-Object { $_.number })
    return [pscustomobject]@{
        Exists       = $true
        Path         = $wavesPath
        Mode         = if ([string]::IsNullOrWhiteSpace($mode)) { 'sequential' } else { $mode }
        BranchPrefix = $branchPrefix
        Waves        = $sorted
        ByNumber     = $byNumber
        Errors       = @($errors)
    }
}

function Assert-ValidBranchPrefix {
    param(
        [Parameter(Mandatory)][string]$BranchPrefix
    )

    if ($BranchPrefix -cnotmatch '^[a-z0-9-]+$') {
        throw "Invalid BranchPrefix '$BranchPrefix' (expected lowercase ^[a-z0-9-]+$)."
    }
}

function Get-WaveIntegrationBranch {
    param(
        [Parameter(Mandatory)][string]$Feature,
        [Parameter(Mandatory)][string]$Mode,
        [int]$Wave = 1,
        [string]$BranchPrefix = 'feat'
    )

    Assert-ValidBranchPrefix -BranchPrefix $BranchPrefix
    if ($Mode -eq 'sub-pr') {
        return "$BranchPrefix/$Feature-w$Wave"
    }
    return "$BranchPrefix/$Feature"
}

function Get-WaveTargetBranch {
    param(
        [Parameter(Mandatory)][string]$Feature,
        [Parameter(Mandatory)][string]$Mode,
        [string]$PrimaryBranch = 'main',
        [string]$BranchPrefix = 'feat'
    )

    Assert-ValidBranchPrefix -BranchPrefix $BranchPrefix
    if ($Mode -eq 'sub-pr') {
        return "$BranchPrefix/$Feature"
    }
    return $PrimaryBranch
}

function Get-WaveVerifySlot {
    param(
        [Parameter(Mandatory)][string]$Feature,
        [Parameter(Mandatory)][string]$Mode,
        [int]$Wave = 1,
        [string]$BranchPrefix = 'feat'
    )

    Assert-ValidBranchPrefix -BranchPrefix $BranchPrefix
    $slotSuffix = if ($Mode -eq 'sub-pr') { "$Feature-w$Wave" } else { $Feature }
    if ($BranchPrefix -ne 'feat') {
        return "branches/$BranchPrefix/$slotSuffix"
    }
    return "features/$slotSuffix"
}

function Update-WaveRowStatus {
    param(
        [Parameter(Mandatory)][string]$WavesPath,
        [Parameter(Mandatory)][int]$Wave,
        [Parameter(Mandatory)][ValidateSet('open', 'merged')][string]$Status,
        [Parameter(Mandatory)][string]$PrRef
    )

    if (-not [System.IO.File]::Exists($WavesPath)) {
        throw "waves.md not found: $WavesPath"
    }
    $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
    $raw = [System.IO.File]::ReadAllText($WavesPath, $utf8NoBom)
    $branchPrefix = 'feat'
    $prefixMatch = [regex]::Match($raw, '(?im)^\s*(?:\*\*)?Branch\s+prefix:\*{0,2}[ \t]*([^\r\n]*)$')
    if ($prefixMatch.Success) {
        $rawPrefix = $prefixMatch.Groups[1].Value.Trim().Trim('`').Trim()
        if ($rawPrefix -cmatch '^[a-z0-9-]+$') {
            $branchPrefix = $rawPrefix
        }
        else {
            $errors.Add("Invalid Branch prefix '$rawPrefix' (expected '^[a-z0-9-]+$').")
        }
    }

    $lines = $raw -split "\r?\n"
    $inTable = $false
    $updated = $false
    $out = [System.Collections.Generic.List[string]]::new()

    foreach ($line in $lines) {
        $trimmed = $line.Trim()
        if ($trimmed -match '^\|\s*Wave\s*\|\s*Title\s*\|\s*Status\s*\|\s*PR\s*\|$') {
            $inTable = $true
            $out.Add($line)
            continue
        }
        if ($inTable -and $trimmed.StartsWith('|') -and ($trimmed -notmatch '^\|\s*[-:]+\s*\|')) {
            $cells = @($trimmed.Trim('|') -split '\|' | ForEach-Object { $_.Trim() })
            if ($cells.Count -ge 4 -and $cells[0] -match '^[1-9]\d*$' -and ([int]$cells[0] -eq $Wave)) {
                $out.Add("| $Wave | $($cells[1]) | $Status | $PrRef |")
                $updated = $true
                continue
            }
        }
        elseif ($inTable -and -not $trimmed.StartsWith('|') -and -not [string]::IsNullOrWhiteSpace($trimmed)) {
            $inTable = $false
        }
        $out.Add($line)
    }

    if (-not $updated) {
        throw "Wave $Wave row not found in $WavesPath"
    }

    $normalized = (($out -join "`n").TrimEnd("`n")) + "`n"
    $temp = "$WavesPath.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        [System.IO.File]::WriteAllText($temp, $normalized, $utf8NoBom)
        [System.IO.File]::Move($temp, $WavesPath, $true)
    }
    finally {
        if ([System.IO.File]::Exists($temp)) { [System.IO.File]::Delete($temp) }
    }
}
