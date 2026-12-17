# Script contract

Every repository using xvstack installs the same language-agnostic workflow scripts under `scripts/`, while language-specific build, lint, format, and test steps live in one verification entry (default `scripts/verify.sh`).

## Placeholders replaced at setup

| Token | Meaning |
| --- | --- |
| `__PROJECT__` | Repository slug used for WSL mirror root `~/build/__PROJECT__` |
| `__DISTRO__` | WSL distribution name, e.g. `Ubuntu` |
| `__WSL_CLONE__` | Optional persistent WSL git clone path, or `none` |

## The scripts

- **`_with-lock.ps1`** — exclusive file lock wrapper supporting `-CommandLine`, `-File` + `-Arguments`, or `-Action` (scriptblock).
  - `-Lock verification` (default): machine-wide lock at `%LOCALAPPDATA%\xvstack\verify.lock` serializing all heavy WSL builds/tests across every repository on the machine.
  - `-Lock tracker`: per-repository lock at `<repo>\.scratch\.locks\tracker.lock` for atomic reads/writes of local ticket files.
  - Exits `124` after `-WaitMinutes` (default `30`); otherwise propagates the child exit code.
- **`_worktree.ps1`** — shared Git helpers (`Read-Git`, `Assert-Checkout`, `Test-Ancestor`, `Assert-WorktreePath`), dot-sourced from the Windows main checkout.
- **`_verify-worktree.sh <slot> [incremental|clean|cleanup|run] [verify-entry | -- <cmd> ...]`** — runs in WSL via `wsl.exe -d <distro> --cd <repo> --exec bash scripts/_verify-worktree.sh ...`.
  - Slots: `main`, `features/<feature>`, `tickets/<feature>/<ticket>`, or `branches/<path>`.
  - Mirrors the selected Windows worktree via `rsync --checksum --delete` into `~/build/<project>/<slot>/src`, excluding `.git`, `.worktrees/`, `.scratch/`, `.agents/`, `tmp/`, `build/`, `AGENTS.md`, `HINTS.md`.
  - Exports `XV_BUILD_DIR=~/build/<project>/<slot>/build` (or a fresh temporary directory in `clean` mode, auto-deleted on exit) and `XV_VERIFY_MODE`, then executes `bash <verify-entry>` (default `scripts/verify.sh`).
  - `run -- <cmd> [args...]` syncs the mirror under the slot lock, exports `PATH` (`~/.local/bin`, `~/.bun/bin`) and `NO_PROXY=127.0.0.1,localhost`, and runs `<cmd>` without holding the machine-wide verification lock.
  - `cleanup` removes `~/build/<project>/<slot>` (and exit-24 mirror-ownership errors print the exact `cleanup` recovery command).
  - Must keep **LF** line endings.
- **`_ticket.ps1 -Feature <f> -Ticket <NN>-<slug> -Action <claim|comment|tick-ac|ready|stop|wait-human|resolve|abandon>`** — atomic locked ticket manager using `tracker.lock` and UTF-8 (no BOM) atomic replace. Eliminates inline PowerShell quoting errors, mojibake, and forgotten Acceptance Criteria checkboxes.
- **`_merge-ticket.ps1 -Feature <f> -Ticket <NN>-<slug> [-VerifyEntry <path>] [-AllowUncheckedAc] [-KeepWorktree]`** — holds the machine-wide verification lock; validates clean worktrees, `claimed` status, `resolved` blockers, and zero unchecked `- [ ]` Acceptance Criteria; rebases onto `feat/<f>` if needed (exit `20` on conflict, aborted); verifies in WSL (exit `21` on failure); acquires `tracker.lock`, records candidate SHA, fast-forwards `feat/<f>`, marks the ticket `resolved`, and removes the clean ticket worktree, merged local branch, and WSL mirror (unless `-KeepWorktree` is passed). Supports idempotent recovery if interrupted after fast-forward. Exit codes: `0` merged, `20` conflict, `21` red verification, `24` precondition, `25` unexpected, `124` lock timeout.
- **`_merge-branch.ps1 -Feature <f> -Branch <branch> [-Worktree <path>] [-VerifyEntry <path>]`** — holds the verification lock to rebase an ad-hoc non-ticket branch onto `feat/<f>`, verify in WSL under `branches/<rel-path>`, and fast-forward `feat/<f>`.
- **`_merge-sync.ps1 -Feature <f> -PullRequest <n> [-VerifyEntry <path>]`** (remote only) — holds the verification lock; verifies the PR merged `feat/<f>` on GitHub via `gh`, fast-forwards the main checkout's primary branch, runs clean verification on `main`, removes the feature worktree, local/remote branch, and WSL mirror, and fast-forwards `__WSL_CLONE__` when configured and sitting on a clean primary branch.
- **`_lint-tickets.ps1 -Feature <f>`** — fast read-only lint over `.scratch/<f>/issues/*.md`, parsed with the same rules as `dispatch-tickets`' `dispatch-next.ps1` (takes `tracker.lock` itself). Errors = violations the dispatcher would hard-block on for open tickets: `**Blocked by:**` text with no ticket number, blocker numbers matching no ticket, dependency cycles, duplicate numbers, malformed `Type`, heading/filename number mismatches. Warnings = narrative or range `Blocked by:` pieces, unknown `Status` values, missing `**Base branch:**` in `spec.md`, and any finding on already-resolved/closed/wontfix tickets. Exit `1` on any error; `to-tickets` runs it after publishing and must clear all errors before ending.
