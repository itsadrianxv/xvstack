# Post-PR sync and cleanup. Run after the feature PR is merged on GitHub.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-z0-9]+(-[a-z0-9]+)*$')][string]$Feature,
    [Parameter(Mandatory)][ValidateRange(1, 2147483647)][int]$PullRequest,
    [string]$VerifyEntry = 'scripts/verify.sh',
    [ValidateRange(0, 1440)][int]$WaitMinutes = 30
)

$ErrorActionPreference = 'Stop'
$env:WSL_UTF8 = '1'
$distro = '__DISTRO__'
$wslClone = '__WSL_CLONE__' # Optional WSL git clone path, or 'none'

. "$PSScriptRoot/_worktree.ps1"
$branch = "feat/$Feature"
$tree = Join-Path $repo ".worktrees/$branch"

try {
    & "$PSScriptRoot/_with-lock.ps1" -Lock verification -WaitMinutes $WaitMinutes -Action {
        Assert-WorktreePath $tree
        $url = Read-Git $repo @('config', '--get', 'remote.origin.url')
        if ($url -notmatch '^(?:https://github\.com/|git@github\.com:|ssh://git@github\.com/)([\w.-]+/[\w.-]+?)(?:\.git)?/?$') {
            throw 'Expected origin to identify a GitHub repository'
        }
        $repoName = $Matches[1]
        $raw = & gh pr view $PullRequest --repo $repoName --json state,baseRefName,headRefName,headRefOid,mergeCommit,isCrossRepository
        if ($LASTEXITCODE -ne 0) { throw 'Cannot confirm merged PR via gh' }
        $pr = $raw | ConvertFrom-Json
        if ($pr.state -ne 'MERGED' -or $pr.isCrossRepository -or $pr.headRefName -cne $branch -or -not $pr.mergeCommit.oid) {
            throw 'PR does not prove a merge of this feature branch'
        }

        Assert-Checkout $repo $pr.baseRefName
        Read-Git $repo @('fetch', 'origin', "refs/heads/$($pr.baseRefName)")
        $base = Read-Git $repo @('rev-parse', 'FETCH_HEAD')
        if (-not (Test-Ancestor $repo $pr.mergeCommit.oid $base) -or -not (Test-Ancestor $repo 'HEAD' $base)) {
            throw 'Main working tree cannot fast-forward to merged remote base'
        }
        Read-Git $repo @('merge', '--ff-only', $base)

        & wsl.exe -d $distro --cd $repo --exec bash scripts/_verify-worktree.sh main clean $VerifyEntry
        if ($LASTEXITCODE -ne 0) { throw 'Clean verification on primary branch failed' }

        $remote = Read-Git $repo @('ls-remote', '--heads', 'origin', "refs/heads/$branch")
        if ($remote -and ($remote -split '\s+')[0] -ne $pr.headRefOid) { throw 'Remote feature branch advanced after merge' }
        $local = Read-Git $repo @('branch', '--list', $branch, '--format=%(objectname)')
        if ($local -and $local -ne $pr.headRefOid) { throw 'Local feature branch advanced after merge' }

        if (Test-Path -LiteralPath $tree) {
            Assert-Checkout $tree $branch
            Read-Git $repo @('worktree', 'remove', $tree)
        }
        if ($local) {
            $registered = Read-Git $repo @('worktree', 'list', '--porcelain')
            if ($registered -ccontains "branch refs/heads/$branch") { throw 'Feature branch still checked out' }
            Read-Git $repo @('update-ref', '-d', "refs/heads/$branch", $pr.headRefOid)
        }
        if ($remote) {
            Read-Git $repo @('push', "--force-with-lease=refs/heads/$($branch):$($pr.headRefOid)", 'origin', ":$branch")
        }

        & wsl.exe -d $distro --cd $repo --exec bash scripts/_verify-worktree.sh "features/$Feature" cleanup
        if ($LASTEXITCODE -ne 0) { throw 'Feature WSL mirror cleanup failed' }

        if ($wslClone -and $wslClone -ne 'none') {
            $cmd = "if [ -d '$wslClone/.git' ] && [ -z `"`$(git -C '$wslClone' status --porcelain)`" ] && [ `"`$(git -C '$wslClone' symbolic-ref --short HEAD)`" = '$($pr.baseRefName)' ]; then git -C '$wslClone' pull --ff-only; fi"
            & wsl.exe -d $distro --exec bash -lc $cmd
        }

        Write-Host 'merge-sync OK'
    }
    if ($LASTEXITCODE -eq 124) { exit 124 }
}
catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
