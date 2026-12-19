<#
.SYNOPSIS
Sync a Windows worktree into its isolated WSL mirror and run any targeted command without taking the global verification lock.

.DESCRIPTION
Eliminates PowerShell-to-WSL quote stripping, $HOME expansion bugs, CRLF bash errors, throwaway .sh scratch scripts,
and manual rsync mistakes that omit .source. Encodes the command in Base64 and invokes scripts/_verify-worktree.sh
under the per-slot flock only, exporting PATH, NO_PROXY, and XV_BUILD_DIR automatically.

Examples:
  pwsh -NoProfile -File scripts/_wsl-run.ps1 -Slot tickets/my-feature/01-slice -Command 'pytest tests/test_foo.py'

  # Use -Stdin whenever the bash command contains quotes, spaces, pipes, or multiple lines (avoids PowerShell 5.1 quote-stripping):
  @'
  echo "running targeted check in $XV_BUILD_DIR"
  pytest -k "foo and not slow"
  '@ | pwsh -NoProfile -File scripts/_wsl-run.ps1 -Slot tickets/my-feature/01-slice -Stdin
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^(main|features/[a-z0-9]+(-[a-z0-9]+)*|tickets/[a-z0-9]+(-[a-z0-9]+)*/[0-9]+-[a-z0-9]+(-[a-z0-9]+)*|branches/[a-z0-9][a-z0-9/_-]*)$')]
    [string]$Slot,

    [string]$Command = '',
    [string]$File = '',
    [switch]$Stdin,
    [switch]$NoSync,
    [string]$Distro = '__DISTRO__'
)

$ErrorActionPreference = 'Stop'
$env:WSL_UTF8 = '1'
$repo = Split-Path -Parent $PSScriptRoot
$utf8NoBom = [Text.UTF8Encoding]::new($false)

$body = ''
if (-not [string]::IsNullOrWhiteSpace($File)) {
    if (-not (Test-Path -LiteralPath $File -PathType Leaf)) {
        [Console]::Error.WriteLine("Script file not found: $File")
        exit 24
    }
    $body = [IO.File]::ReadAllText($File, $utf8NoBom)
}
elseif (-not [string]::IsNullOrWhiteSpace($Command)) {
    $body = $Command
}
elseif ($Stdin) {
    $body = ([Console]::In.ReadToEnd()).TrimStart([char]0xFEFF)
}
else {
    [Console]::Error.WriteLine("Provide one of -Command, -File, or -Stdin.")
    exit 24
}

# Normalize to strict LF so bash never fails with $'\r': command not found
$body = ($body -replace "`r`n", "`n" -replace "`r", "`n").TrimEnd("`n") + "`n"
$b64 = [Convert]::ToBase64String($utf8NoBom.GetBytes($body))
$mode = if ($NoSync) { 'exec-b64' } else { 'sync-exec-b64' }

& wsl.exe -d $Distro --cd $repo --exec bash scripts/_verify-worktree.sh $Slot $mode $b64
exit $LASTEXITCODE
