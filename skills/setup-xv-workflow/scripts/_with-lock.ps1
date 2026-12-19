# Run a command, script file, or scriptblock under an exclusive file lock.
# -Lock verification (default): machine-wide lock at %LOCALAPPDATA%\xvstack\verify.lock
#   so heavy WSL builds/tests never overlap across repositories on this laptop.
# -Lock tracker: per-repository lock at <repo>\.scratch\.locks\tracker.lock
#   for atomic reads/writes of local ticket files.
# Exits 124 on wait timeout; otherwise propagates the child exit code.
[CmdletBinding(DefaultParameterSetName = 'CommandLine')]
param(
    [Parameter(Mandatory, ParameterSetName = 'CommandLine')]
    [string]$CommandLine,

    [Parameter(Mandatory, ParameterSetName = 'File')]
    [string]$File,

    [Parameter(ParameterSetName = 'File')]
    [string[]]$Arguments = @(),

    [Parameter(Mandatory, ParameterSetName = 'Block')]
    [scriptblock]$Action,

    [Parameter(Mandatory, ParameterSetName = 'Stdin')]
    [switch]$Stdin,

    [ValidateSet('verification', 'tracker')]
    [string]$Lock = 'verification',

    [ValidateRange(0, 1440)]
    [int]$WaitMinutes = 30
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot

if ($Lock -eq 'verification') {
    $baseDir = if (-not [string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) { $env:LOCALAPPDATA } else { [IO.Path]::GetTempPath() }
    $lockDir = Join-Path $baseDir 'xvstack'
    $lockPath = Join-Path $lockDir 'verify.lock'
}
else {
    $lockDir = Join-Path $repo '.scratch\.locks'
    $lockPath = Join-Path $lockDir 'tracker.lock'
}

[void][IO.Directory]::CreateDirectory($lockDir)

if ($PSCmdlet.ParameterSetName -eq 'File') {
    $File = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($File)
    if (-not (Test-Path -LiteralPath $File -PathType Leaf)) {
        [Console]::Error.WriteLine("Script not found: $File")
        exit 2
    }
}

$timer = [Diagnostics.Stopwatch]::StartNew()
$handle = $null
while ($true) {
    try {
        $handle = [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
        break
    }
    catch [IO.IOException] {
        $win32 = $_.Exception.HResult -band 65535
        if ($win32 -notin 32, 33) { throw }
        if ($timer.Elapsed.TotalMinutes -ge $WaitMinutes) {
            [Console]::Error.WriteLine("LOCK TIMEOUT: waited $WaitMinutes minute(s) for $lockPath")
            exit 124
        }
        Start-Sleep -Milliseconds 150
    }
}

$code = 0
try {
    switch ($PSCmdlet.ParameterSetName) {
        'Block' {
            & $Action
            $code = if ($null -eq $LASTEXITCODE) { 0 } else { $LASTEXITCODE }
        }
        'File' {
            & pwsh -NoProfile -File $File @Arguments
            $code = if ($null -eq $LASTEXITCODE) { 0 } else { $LASTEXITCODE }
        }
        'CommandLine' {
            & pwsh -NoProfile -Command "& { $CommandLine }`nexit `$LASTEXITCODE"
            $code = if ($null -eq $LASTEXITCODE) { 0 } else { $LASTEXITCODE }
        }
        'Stdin' {
            $scriptBody = ([Console]::In.ReadToEnd()).TrimStart([char]0xFEFF)
            $tmpScript = Join-Path ([IO.Path]::GetTempPath()) "with-lock-$([guid]::NewGuid().ToString('N')).ps1"
            try {
                [IO.File]::WriteAllText($tmpScript, $scriptBody, [Text.UTF8Encoding]::new($false))
                & pwsh -NoProfile -File $tmpScript
                $code = if ($null -eq $LASTEXITCODE) { 0 } else { $LASTEXITCODE }
            }
            finally {
                if ([IO.File]::Exists($tmpScript)) { [IO.File]::Delete($tmpScript) }
            }
        }
    }
}
finally {
    if ($null -ne $handle) { $handle.Dispose() }
}
exit $code
