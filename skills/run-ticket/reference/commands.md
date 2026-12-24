# Windows worktrees and WSL verification

`<repo>` is the Windows main working tree (first entry of `git worktree list --porcelain`). `<feature>` is the feature directory name under `.scratch/`. `<ticket>` is `<NN>-<slug>`.

## Worktree layout

Use Windows Git with absolute paths for every Git command and source edit. Never edit code in `<repo>` directly (except local tracker files under `.scratch/`).

- Integration branch (`<integration-branch>`), where `<prefix>` comes from optional `**Branch prefix:**` in `.scratch/<feature>/waves.md` (validated `^[a-z0-9-]+$`, defaulting to `feat`):
  - Single-PR or `sequential` wave mode: `<prefix>/<feature>` at `<repo>\.worktrees\<prefix>\<feature>` (cut from `main` or stacked `**Base branch:**`)
  - `sub-pr` wave mode: long-lived `<prefix>/<feature>` at `<repo>\.worktrees\<prefix>\<feature>` (cut from `main`), plus active wave branch `<prefix>/<feature>-w<N>` at `<repo>\.worktrees\<prefix>\<feature>-w<N>` (cut from `<prefix>/<feature>`)
- Ticket branch: `<feature>/<ticket>` at `<repo>\.worktrees\<feature>\<ticket>`

Create the feature worktree from the repository's primary branch (`main` unless `AGENTS.md` or `spec.md` `**Base branch:**` says otherwise), and in `sub-pr` mode create the active wave worktree from `<prefix>/<feature>`:

```powershell
git -C <repo> worktree add -b <prefix>/<feature> .worktrees/<prefix>/<feature> main
# In sub-pr mode only:
git -C <repo> worktree add -b <prefix>/<feature>-w<N> .worktrees/<prefix>/<feature>-w<N> <prefix>/<feature>
```

Create a ticket worktree from `<integration-branch>`:

```powershell
git -C <repo> worktree add -b <feature>/<ticket> .worktrees/<feature>/<ticket> <integration-branch>
```

A resumed ticket keeps its existing worktree after verifying it sits on `<feature>/<ticket>`.

## Locks

Two distinct locks exist in `scripts/_with-lock.ps1`:

- **Verification lock (`-Lock verification`, default)**: machine-wide exclusive file lock (`%LOCALAPPDATA%\xvstack\verify.lock`). Serializes every heavy WSL build, full test suite, clean verification, and ticket merge across **all repositories** on this machine to protect RAM. Waits up to `-WaitMinutes 30`, exits `124` on timeout (retry with `-WaitMinutes 120`–`180` if a live build holds it; **Stop C** only if wedged).
- **Tracker lock (`-Lock tracker`)**: per-repository exclusive file lock (`<repo>\.scratch\.locks\tracker.lock`). Protects short read-check-write operations on ticket files and watch-list rows. Always release `tracker.lock` before waiting on `verification`.
  - Prefer `scripts/_ticket.ps1` (`claim`, `comment`, `tick-ac`, `ready`, `stop`, `wait-human`, `resolve`, `set-status`, `abandon`, `publish`, `rewire`; supports `-Message`, `-MessageFile`, or `-Stdin` piping) over inline `-CommandLine` scripts.
  - For any custom multi-line tracker update, pipe a script into `scripts/_with-lock.ps1 -Lock tracker -Stdin` (or `-File <temp.ps1>`) — never nest quotes inside `-CommandLine`.

Targeted single-test runs inside a ticket's isolated WSL mirror do not need the verification lock unless `AGENTS.md` says otherwise.

## WSL verification commands

All verification commands run from `<repo>` in PowerShell 7 (`pwsh`). Set `$env:WSL_UTF8 = '1'` when invoking `wsl.exe` directly.

```powershell
# Targeted command / single test (per-slot flock only — no global verification lock)
pwsh -NoProfile -File <repo>\scripts\_wsl-run.ps1 -Slot tickets/<feature>/<ticket> -Command '<targeted-test-command>'

# Multi-line or quoted bash snippet (pipe via -Stdin to avoid PowerShell 5.1 quote stripping)
@'
<multi-line bash snippet>
'@ | pwsh -NoProfile -File <repo>\scripts\_wsl-run.ps1 -Slot tickets/<feature>/<ticket> -Stdin

# Incremental full verification for a ticket worktree (under global verification lock; includes UTF-8/LF hygiene)
pwsh -NoProfile -File <repo>\scripts\_with-lock.ps1 -CommandLine "wsl.exe -d <distro> --cd '<repo>' --exec bash scripts/_verify-worktree.sh tickets/<feature>/<ticket> incremental"

# Clean (cold) verification for the integration/wave branch (includes UTF-8/LF hygiene)
# Use features/<feature>[-w<N>] for default feat/ prefix, or branches/<prefix>/<feature>[-w<N>] (features/<feature>[-w<N>] also resolves waves.md **Branch prefix:**)
pwsh -NoProfile -File <repo>\scripts\_with-lock.ps1 -CommandLine "wsl.exe -d <distro> --cd '<repo>' --exec bash scripts/_verify-worktree.sh <verify-slot> clean"
```

Replace `<distro>` with the WSL distro recorded in `AGENTS.md` (default `Ubuntu`). Slots are `main`, `features/<feature>`, `features/<feature>-w<N>`, `tickets/<feature>/<ticket>`, or `branches/<path>`.

`scripts/_verify-worktree.sh` mirrors the selected Windows worktree into `~/build/<project>/<slot>/src`, checks UTF-8 (no BOM) + LF hygiene, sets `XV_BUILD_DIR` to `~/build/<project>/<slot>/build`, and executes the repository's verification entry (default `scripts/verify.sh`, forwarding any extra arguments).

For targeted test subsets or lint/type checks during Red/Green (without holding the global verification lock), never hand-roll `rsync` (which corrupts mirror `.source` ownership). Prefer `scripts/_wsl-run.ps1` (or `bash scripts/_verify-worktree.sh <slot> run -- <command> [args...]`).

If a mirror slot ever reports exit `24` (`Mirror belongs to another checkout or has no owner`), reset it with `wsl.exe -d <distro> --cd '<repo>' --exec bash scripts/_verify-worktree.sh <slot> cleanup`.

Only when an initial scaffold ticket explicitly carries `**Test exception:** no-test-entry` (approved by the human before the verification entry exists) may verification be skipped while that entry is absent.

## Rebase and merge run

1. Rebase outside the lock:

   ```powershell
   git -C <repo>\.worktrees\<feature>\<ticket> rebase <integration-branch>
   # On conflict requiring human input:
   git -C <repo>\.worktrees\<feature>\<ticket> rebase --abort
   ```

2. Run the merge script from `<repo>` (give the tool call a generous timeout covering lock wait + verification):

   ```powershell
   pwsh -NoProfile -File <repo>\scripts\_merge-ticket.ps1 -Feature <feature> -Ticket <ticket>
   ```

   Under the verification lock, `_merge-ticket.ps1`:
   - Verifies clean worktrees, `Status: claimed`, all blockers `resolved`, and zero unchecked `- [ ]` Acceptance Criteria (unless `-AllowUncheckedAc` is explicitly passed).
   - Rebases onto `<integration-branch>` (resolved via `waves.md` `**Branch prefix:**`, optional `-BranchPrefix`, default `feat`) if it advanced.
   - Runs incremental full verification in WSL on the exact candidate SHA.
   - Acquires `tracker.lock`, records the verified candidate SHA, fast-forwards `<integration-branch>`, marks the ticket `resolved`, and appends the `done` comment.
   - Automatically removes the clean ticket worktree, deletes `<feature>/<ticket>` via `git -C .worktrees/<integration-branch> branch -d` (verifying ancestry against `<integration-branch>`, not `main`), and cleans up its WSL mirror (pass `-KeepWorktree` to skip cleanup).
   - On retry after an interrupted fast-forward, checks ancestry of the recorded candidate SHA, finishes recording `resolved` without re-verifying, and completes cleanup.

   | Exit code | Meaning | Next step |
   | --- | --- | --- |
   | `0` | Merged cleanly | Proceed to Clean up |
   | `124` | Verification or tracker lock timed out | Retry with `-WaitMinutes 120`–`180` if active; **Stop C** if wedged |
   | `20` | Rebase conflict (aborted cleanly) | Resolve in step 1 and re-run (**Stop A** only on incompatible contract conflict) |
   | `21` | Verification failed after rebase | Fix own regression; retry once on isolated flake; delegate/fix pre-existing bug per [stop points](stop-points.md); **Stop C** only if unrecoverable |
   | `24` / `25` | Precondition or unexpected Git/WSL error | Fix precondition (ACs, hygiene, mirror `cleanup`) or retry WSL once; **Stop C** if unrecoverable |

## Clean up after merge

`_merge-ticket.ps1` performs all three cleanup steps automatically after confirming integration. Only run them manually if `_merge-ticket.ps1` printed a `CLEANUP WARNING` or was invoked with `-KeepWorktree`:

```powershell
git -C <repo> worktree remove <repo>\.worktrees\<feature>\<ticket>
git -C <repo>\.worktrees\<integration-branch> branch -d <feature>/<ticket>
$env:WSL_UTF8 = '1'; wsl.exe -d <distro> --cd <repo> --exec bash scripts/_verify-worktree.sh tickets/<feature>/<ticket> cleanup
```

Note: always run `branch -d` from `<repo>\.worktrees\<integration-branch>` (whose `HEAD` is `<integration-branch>`), **not** from `<repo>` (`main`), otherwise Git rejects the branch as unmerged.

## Abandon a ticket (human-driven)

When a session died and will not be resumed:

```powershell
git -C <repo> worktree remove --force <repo>\.worktrees\<feature>\<ticket>
git -C <repo> branch -D <feature>/<ticket>
wsl.exe -d <distro> --cd <repo> --exec bash scripts/_verify-worktree.sh tickets/<feature>/<ticket> cleanup
```

Then set `**Status:** ready-for-agent` and append `- <date> abandoned.` under `## Comments`.

## Wave checkpoint, feature closure, and post-PR cleanup

When a ticket merge completes the active wave (or a single-PR feature), the finishing session runs clean verification and opens the **draft PR** automatically without waiting for human confirmation:

1. Run clean verification under the verification lock (`features/<feature> clean` for single-PR, `sequential` waves, or final `sub-pr` closure; `features/<feature>-w<N> clean` for a `sub-pr` wave). On failure, retry once on isolated flake or apply the pre-existing bug rule in [stop points](stop-points.md); **Stop C** only if unrecoverable.
2. With a remote:
   - In `sub-pr` mode before Wave 1's sub-PR, ensure `feat/<feature>` is pushed once (`git -C <repo>\.worktrees\feat\<feature> push -u origin feat/<feature>`) so GitHub accepts it as the sub-PR base.
   - For non-`sub-pr` targets, read `**Base branch:**` from `.scratch/<feature>/spec.md` (defaulting to the primary branch only when `spec.md` omits it and `feat/<feature>` is not stacked on another feature branch — if stacked, confirm the base branch before creating a PR).
   - Push `<integration-branch>` (`git -C <repo>\.worktrees\<integration-branch> push -u origin <integration-branch>`; check remote state on non-fast-forward, **Stop C** on auth/permission refusal).
   - Check for an existing open PR (`gh pr list --head <integration-branch> --base <target-branch> --state open --json number,url,isDraft`). If none exists, open one **draft PR** (`gh pr create --draft --base <target-branch> --head <integration-branch> ...`, or the PR tool if available) targeting `<base-branch>` (single-PR / `sequential` / final `sub-pr`) or `feat/<feature>` (`sub-pr` wave), using the `waves.md` wave title (when present) and the `pr` skill template for the body. Never mark a PR ready or merge without explicit human consent.
3. After the PR is squash-merged on GitHub, run post-merge sync and cleanup:

   ```powershell
   # Wave PR (sequential or sub-pr):
   pwsh -NoProfile -File <repo>\scripts\_merge-sync.ps1 -Feature <feature> -Wave <N> -PullRequest <number>

   # Single-PR feature or final sub-pr PR (feat/<feature> -> main):
   pwsh -NoProfile -File <repo>\scripts\_merge-sync.ps1 -Feature <feature> -PullRequest <number>
   ```

   For `-Wave <N>`:
   - In `sequential` mode: verifies the PR merged into the base branch, fast-forwards it, runs `main clean` on the final wave or if the base moved concurrently (skipped on unchanged intermediate waves unless `-ForceMainVerify` is passed), removes `feat/<feature>` and its WSL mirror, marks Wave `N` `merged` in `waves.md`, and recreates `.worktrees/feat/<feature>` from updated base if open waves remain.
   - In `sub-pr` mode: verifies the sub-PR merged into `feat/<feature>`, fast-forwards `.worktrees/feat/<feature>`, removes `feat/<feature>-w<N>` and its WSL mirror, marks Wave `N` `merged` in `waves.md`, and creates `.worktrees/feat/<feature>-w<next>` from `feat/<feature>` if open waves remain.

   Without `-Wave`: verifies `feat/<feature>` merged into the base branch, fast-forwards it, runs clean verification on `main`, and removes `feat/<feature>` and its WSL mirror.

Without a remote, the integration branch stays local and merges into the primary branch only with explicit human approval.
