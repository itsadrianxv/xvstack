# Shared Git and worktree path validation. Dot-sourced from the Windows main checkout.
$repo = [IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))

function Read-Git([string]$Directory, [string[]]$GitArguments) {
    $output = & git -C $Directory @GitArguments
    if ($LASTEXITCODE -ne 0) { throw "git $($GitArguments -join ' ') failed in $Directory" }
    $output
}

function Assert-Checkout([string]$Directory, [string]$Branch) {
    $root = Read-Git $Directory @('rev-parse', '--show-toplevel')
    $actual = Read-Git $Directory @('symbolic-ref', '--short', 'HEAD')
    $common = Read-Git $Directory @('rev-parse', '--path-format=absolute', '--git-common-dir')
    $expected = Read-Git $repo @('rev-parse', '--path-format=absolute', '--git-common-dir')
    if ([IO.Path]::GetFullPath($root) -ne [IO.Path]::GetFullPath($Directory) -or
        [IO.Path]::GetFullPath($common) -ne [IO.Path]::GetFullPath($expected) -or
        $actual -cne $Branch) {
        throw "Expected branch $Branch in $Directory (got $actual)"
    }
    $gitDir = Read-Git $Directory @('rev-parse', '--absolute-git-dir')
    foreach ($state in @('rebase-apply', 'rebase-merge', 'MERGE_HEAD', 'CHERRY_PICK_HEAD', 'REVERT_HEAD', 'sequencer')) {
        if (Test-Path -LiteralPath (Join-Path $gitDir $state)) {
            throw "Unfinished Git operation ($state) in $Directory"
        }
    }
    if (Read-Git $Directory @('status', '--porcelain', '--untracked-files=all')) {
        throw "Dirty worktree: $Directory"
    }
}

function Test-Ancestor([string]$Directory, [string]$Older, [string]$Newer) {
    & git -C $Directory merge-base --is-ancestor $Older $Newer
    if ($LASTEXITCODE -gt 1) { throw 'git merge-base failed' }
    return $LASTEXITCODE -eq 0
}

function Assert-WorktreePath([string]$Path) {
    $base = Join-Path $repo '.worktrees'
    $full = [IO.Path]::GetFullPath($Path)
    if (-not $full.StartsWith("$base$([IO.Path]::DirectorySeparatorChar)", [StringComparison]::OrdinalIgnoreCase)) {
        throw "Worktree path outside $base`: $Path"
    }
    for ($p = $full; $p -ne $repo; $p = Split-Path -Parent $p) {
        if ((Test-Path -LiteralPath $p) -and ((Get-Item -Force -LiteralPath $p).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Unexpected reparse point: $p"
        }
    }
}
