# Windows worktrees and WSL verification

`<repo>` is the Windows main working tree (first entry of `git worktree list --porcelain`). `<feature>` is the feature directory name under `.scratch/`. `<ticket>` is `<NN>-<slug>`.

## Worktree layout

Use Windows Git with absolute paths for every Git command and source edit. Never edit code in `<repo>` directly (except local tracker files under `.scratch/`).

- Integration branch: `feat/<feature>` at `<repo>\.worktrees\feat\<feature>`
- Ticket branch: `<feature>/<ticket>` at `<repo>\.worktrees\<feature>\<ticket>`

Create the feature worktree once from the repository's primary branch (`main` unless `AGENTS.md` says otherwise):

```powershell
git -C <repo> worktree add -b feat/<feature> .worktrees/feat/<feature> main
```

Create a ticket worktree from `feat/<feature>`:

```powershell
git -C <repo> worktree add -b <feature>/<ticket> .worktrees/<feature>/<ticket> feat/<feature>
```

A resumed ticket keeps its existing worktree after verifying it sits on `<feature>/<ticket>`.

## Locks

Two distinct locks exist in `scripts/_with-lock.ps1`:

- **Verification lock (`-Lock verification`, default)**: machine-wide exclusive file lock (`%LOCALAPPDATA%\xvstack\verify.lock`). Serializes every heavy WSL build, full test suite, clean verification, and ticket merge across **all repositories** on this machine to protect RAM. Waits up to `-WaitMinutes 30`, exits `124` on timeout (stop point 18).
- **Tracker lock (`-Lock tracker`)**: per-repository exclusive file lock (`<repo>\.scratch\.locks\tracker.lock`). Protects short read-check-write operations on ticket files and watch-list rows. Always release `tracker.lock` before waiting on `verification`.
  - Prefer `scripts/_ticket.ps1` (`claim`, `comment`, `tick-ac`, `ready`, `stop`, `wait-human`, `resolve`, `abandon`) over inline `-CommandLine` scripts.
  - For any custom multi-line tracker update, write a temporary `.ps1` file and invoke `scripts/_with-lock.ps1 -Lock tracker -File <temp.ps1>` — never pipe here-strings or nest quotes inside `-CommandLine`.

Targeted single-test runs inside a ticket's isolated WSL mirror do not need the verification lock unless `AGENTS.md` says otherwise.

## WSL verification commands

All verification commands run from `<repo>` in PowerShell 7 (`pwsh`). Set `$env:WSL_UTF8 = '1'` when invoking `wsl.exe` directly.

```powershell
# Incremental full verification for a ticket worktree (under global verification lock)
pwsh -NoProfile -File <repo>\scripts\_with-lock.ps1 -CommandLine "wsl.exe -d <distro> --cd '<repo>' --exec bash scripts/_verify-worktree.sh tickets/<feature>/<ticket> incremental"

# Clean (cold) verification for the integration branch
pwsh -NoProfile -File <repo>\scripts\_with-lock.ps1 -CommandLine "wsl.exe -d <distro> --cd '<repo>' --exec bash scripts/_verify-worktree.sh features/<feature> clean"
```

Replace `<distro>` with the WSL distro recorded in `AGENTS.md` (default `Ubuntu`). Slots are `main`, `features/<feature>`, or `tickets/<feature>/<ticket>`.

`scripts/_verify-worktree.sh` mirrors the selected Windows worktree into `~/build/<project>/<slot>/src`, sets `XV_BUILD_DIR` to `~/build/<project>/<slot>/build`, and executes the repository's verification entry (default `scripts/verify.sh`, or another entry documented in `AGENTS.md`).

For targeted test subsets or lint/type checks during Red/Green (without holding the global verification lock), never hand-roll `rsync` (which corrupts mirror `.source` ownership). Use the slot's `run` mode or the repo's `_wsl-run.ps1` wrapper when installed:

```powershell
# Generic targeted command inside a ticket's synced WSL mirror
wsl.exe -d <distro> --cd '<repo>' --exec bash scripts/_verify-worktree.sh tickets/<feature>/<ticket> run -- <command> [args...]
```

If a mirror slot ever reports exit `24` (`Mirror belongs to another checkout or has no owner`), reset it with `wsl.exe -d <distro> --cd '<repo>' --exec bash scripts/_verify-worktree.sh <slot> cleanup`.

Only when an initial scaffold ticket explicitly carries `**Test exception:** no-test-entry` (approved by the human before the verification entry exists) may verification be skipped while that entry is absent.

## Rebase and merge run

1. Rebase outside the lock:

   ```powershell
   git -C <repo>\.worktrees\<feature>\<ticket> rebase feat/<feature>
   # On conflict requiring human input:
   git -C <repo>\.worktrees\<feature>\<ticket> rebase --abort
   ```

2. Run the merge script from `<repo>` (give the tool call a generous timeout covering lock wait + verification):

   ```powershell
   pwsh -NoProfile -File <repo>\scripts\_merge-ticket.ps1 -Feature <feature> -Ticket <ticket>
   ```

   Under the verification lock, `_merge-ticket.ps1`:
   - Verifies clean worktrees, `Status: claimed`, all blockers `resolved`, and zero unchecked `- [ ]` Acceptance Criteria (unless `-AllowUncheckedAc` is explicitly passed).
   - Rebases onto `feat/<feature>` if it advanced.
   - Runs incremental full verification in WSL on the exact candidate SHA.
   - Acquires `tracker.lock`, records the verified candidate SHA, fast-forwards `feat/<feature>`, marks the ticket `resolved`, and appends the `done` comment.
   - Automatically removes the clean ticket worktree, deletes `<feature>/<ticket>` via `git -C .worktrees/feat/<feature> branch -d` (verifying ancestry against `feat/<feature>`, not `main`), and cleans up its WSL mirror (pass `-KeepWorktree` to skip cleanup).
   - On retry after an interrupted fast-forward, checks ancestry of the recorded candidate SHA, finishes recording `resolved` without re-verifying, and completes cleanup.

   | Exit code | Meaning | Next step |
   | --- | --- | --- |
   | `0` | Merged cleanly | Proceed to Clean up |
   | `124` | Verification or tracker lock timed out | Stop point 18 |
   | `20` | Rebase conflict (aborted cleanly) | Return to step 1 (stop points 19/20) |
   | `21` | Verification failed after rebase | If failing test passes alone, note flake and retry once; else stop point 21 |
   | `24` / `25` | Precondition or unexpected Git/WSL error | Stop point 24 |

## Clean up after merge

`_merge-ticket.ps1` performs all three cleanup steps automatically after confirming integration. Only run them manually if `_merge-ticket.ps1` printed a `CLEANUP WARNING` or was invoked with `-KeepWorktree`:

```powershell
git -C <repo> worktree remove <repo>\.worktrees\<feature>\<ticket>
git -C <repo>\.worktrees\feat\<feature> branch -d <feature>/<ticket>
$env:WSL_UTF8 = '1'; wsl.exe -d <distro> --cd <repo> --exec bash scripts/_verify-worktree.sh tickets/<feature>/<ticket> cleanup
```

Note: always run `branch -d` from `<repo>\.worktrees\feat\<feature>` (whose `HEAD` is `feat/<feature>`), **not** from `<repo>` (`main`), otherwise Git rejects the branch as unmerged.

## Abandon a ticket (human-driven)

When a session died and will not be resumed:

```powershell
git -C <repo> worktree remove --force <repo>\.worktrees\<feature>\<ticket>
git -C <repo> branch -D <feature>/<ticket>
wsl.exe -d <distro> --cd <repo> --exec bash scripts/_verify-worktree.sh tickets/<feature>/<ticket> cleanup
```

Then set `**Status:** ready-for-agent` and append `- <date> abandoned.` under `## Comments`.

## Feature closure and post-PR cleanup

By default, PR creation waits until the human confirms feature closure:

1. Run clean verification on `features/<feature>` under the verification lock (stop point 22 on failure).
2. With a remote: read `**Base branch:**` from `.scratch/<feature>/spec.md` (defaulting to the primary branch only when `spec.md` omits it and `feat/<feature>` is not stacked on another feature branch — if stacked, confirm the base branch before creating a PR). Push `feat/<feature>` (stop point 23 if refused) and open (or reuse) one **draft PR** with `gh pr create --draft --base <base-branch>` using the `pr` skill template. Never mark a PR ready or merge without explicit human consent.
3. After the PR is merged on GitHub, run post-merge sync and cleanup:

   ```powershell
   pwsh -NoProfile -File <repo>\scripts\_merge-sync.ps1 -Feature <feature> -PullRequest <number>
   ```

   This verifies the merged PR, fast-forwards `<repo>`'s primary branch, runs clean verification on `main`, and removes the feature worktree, local/remote branch, and WSL mirror.

Without a remote, the integration branch stays local and merges into the primary branch only with explicit human approval.
