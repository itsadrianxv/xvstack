# Script contract

Every repository using xvstack installs the same language-agnostic workflow scripts under `scripts/`, while language-specific build, lint, format, and test steps live in one verification entry (default `scripts/verify.sh`).

## Placeholders replaced at setup

| Token | Meaning |
| --- | --- |
| `__PROJECT__` | Repository slug used for WSL mirror root `~/build/__PROJECT__` |
| `__DISTRO__` | WSL distribution name, e.g. `Ubuntu` |
| `__WSL_CLONE__` | Optional persistent WSL git clone path, or `none` |

## The scripts

- **`_with-lock.ps1`** — exclusive file lock wrapper supporting `-CommandLine`, `-File` + `-Arguments`, `-Action` (scriptblock), or `-Stdin` (piped PowerShell script).
  - `-Lock verification` (default): machine-wide lock at `%LOCALAPPDATA%\xvstack\verify.lock` serializing all heavy WSL builds/tests across every repository on the machine.
  - `-Lock tracker`: per-repository lock at `<repo>\.scratch\.locks\tracker.lock` for atomic reads/writes of local ticket files.
  - Exits `124` after `-WaitMinutes` (default `30`); otherwise propagates the child exit code.
- **`_worktree.ps1`** — shared Git helpers (`Read-Git`, `Assert-Checkout`, `Test-Ancestor`, `Assert-WorktreePath`), dot-sourced from the Windows main checkout.
- **`_waves.ps1`** — shared PR-wave manifest (`.scratch/<feature>/waves.md`) parser and atomic updater (`Read-WavesFile`, `Get-WaveIntegrationBranch`, `Get-WaveTargetBranch`, `Get-WaveVerifySlot`, `Update-WaveRowStatus`), dot-sourced by `_lint-tickets.ps1`, `_merge-ticket.ps1`, `_merge-sync.ps1`, and `dispatch-next.ps1`.
- **`_verify-worktree.sh <slot> [incremental|clean|hygiene|run|sync-exec|exec|sync-exec-b64|exec-b64|cleanup] [args...]`** — runs in WSL via `wsl.exe -d <distro> --cd <repo> --exec bash scripts/_verify-worktree.sh ...`.
  - Slots: `main`, `features/<feature>` (including `features/<feature>-w<N>`), `tickets/<feature>/<ticket>`, or `branches/<path>`.
  - Mirrors the selected Windows worktree via `rsync --checksum --delete` into `~/build/<project>/<slot>/src`, excluding `.git`, `.worktrees/`, `.scratch/`, `.agents/`, `tmp/`, `build/`, `AGENTS.md`, `HINTS.md`, `GLOSSARY.md`, `.env*`, `docs/adr/`, `docs/agents/`, `docs/TODO/`, `scripts/_*`.
  - Runs UTF-8 (no BOM) + LF hygiene check on `incremental`, `clean`, and `hygiene` modes (exits `22` on violation).
  - Exports `XV_BUILD_DIR=~/build/<project>/<slot>/build` (or a fresh temporary directory in `clean` mode, auto-deleted on exit) and `XV_VERIFY_MODE`, then executes `bash <verify-entry> [entry-args...]` (default `scripts/verify.sh`).
  - `run -- <cmd>` / `sync-exec -- <cmd>` / `sync-exec-b64 <b64>` (plus `-NoSync` variants `exec` / `exec-b64`) sync the mirror under the slot lock, export `PATH` (`~/.local/bin`, `~/.bun/bin`, `~/.cargo/bin`) and `NO_PROXY=127.0.0.1,localhost`, and run `<cmd>` without holding the machine-wide verification lock.
  - `cleanup` removes `~/build/<project>/<slot>` (and exit-24 mirror-ownership errors print the exact `cleanup` recovery command).
  - Must keep **LF** line endings.
- **`_wsl-run.ps1 -Slot <slot> (-Command <str> | -File <path> | -Stdin) [-NoSync]`** — PowerShell wrapper around `_verify-worktree.sh` (`sync-exec-b64` / `exec-b64`) that normalizes LF and Base64-encodes commands so PowerShell-to-WSL quoting and CRLF errors never occur.
- **`_ticket.ps1 -Feature <f> [-Ticket <NN>-<slug>] -Action <claim|comment|tick-ac|ready|stop|wait-human|resolve|set-status|abandon|publish|rewire>`** — atomic locked ticket CLI using `tracker.lock`, UTF-8 (no BOM) + LF normalization, and `[IO.File]::Move(..., $true)`. Supports `-Message`, `-MessageFile`, or `-Stdin` piping. Structured exit codes: `10` already claimed, `11` wrong status, `12` unresolved blocker, `13` overwrite refused on publish, `14` lint failed after publish, `24` precondition, `25` unexpected, `124` lock timeout.
- **`_merge-ticket.ps1 -Feature <f> -Ticket <NN>-<slug> [-VerifyEntry <path>] [-AllowUncheckedAc] [-KeepWorktree]`** — holds the machine-wide verification lock; resolves `<integration-branch>` (`feat/<f>` or `feat/<f>-w<N>`) from `waves.md`; validates clean worktrees, `claimed` status, `resolved` blockers, and zero unchecked `- [ ]` Acceptance Criteria; rebases onto `<integration-branch>` if needed (exit `20` on conflict, aborted); verifies in WSL (exit `21` on failure); acquires `tracker.lock`, records candidate SHA, fast-forwards `<integration-branch>`, marks the ticket `resolved`, and removes the clean ticket worktree, merged local branch, and WSL mirror (unless `-KeepWorktree` is passed). Supports idempotent recovery if interrupted after fast-forward. Exit codes: `0` merged, `20` conflict, `21` red verification, `24` precondition, `25` unexpected, `124` lock timeout.
- **`_merge-branch.ps1 -Feature <f> -Branch <branch> [-Worktree <path>] [-VerifyEntry <path>]`** — holds the verification lock to rebase an ad-hoc non-ticket branch onto `feat/<f>`, verify in WSL under `branches/<rel-path>`, and fast-forward `feat/<f>`.
- **`_merge-sync.ps1 -Feature <f> -PullRequest <n> [-Wave <N>] [-ForceMainVerify] [-VerifyEntry <path>]`** (remote only) — holds the verification lock; verifies the merged PR via `gh` (supporting single-PR features, `sequential` waves, and `sub-pr` waves), checks for lingering ticket worktrees, fast-forwards the target branch (`main` or `feat/<f>`), runs clean verification on `main` (skipping redundant `main clean` on unchanged intermediate `sequential` waves unless `-ForceMainVerify` is passed), removes the merged wave/feature worktree, local/remote branch, and WSL mirror, updates `waves.md` atomically, recreates the next wave worktree when open waves remain, and fast-forwards `__WSL_CLONE__` when configured and sitting on a clean primary branch.
- **`_lint-tickets.ps1 -Feature <f>`** — fast read-only lint over `.scratch/<f>/issues/*.md` and optional `waves.md`, parsed with the same rules as `dispatch-tickets`' `dispatch-next.ps1` (takes `tracker.lock` itself). Errors = violations the dispatcher would hard-block on for open tickets: `**Blocked by:**` text with no ticket number, blocker numbers matching no ticket, dependency cycles, duplicate numbers, malformed `Type`, heading/filename number mismatches, invalid `waves.md` mode/table, missing/unknown/merged `**Wave:**` references, or backward cross-wave blockers. Warnings = narrative or range `Blocked by:` pieces, unknown `Status` values, missing `**Base branch:**` in `spec.md`, and any finding on already-resolved/closed/wontfix tickets. Exit `1` on any error; `to-tickets` / `_ticket.ps1 publish` runs it after publishing and must clear all errors before ending.
