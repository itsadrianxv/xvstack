---
name: catch-up
description: "Trigger this if the user says 'catch up' or 'catch me up'."
---

# Catch Up

Get the user back into flow on this thread with minimal cognitive load, or clear it out if the work is no longer needed. Scope is strictly **this thread**.

A "catch up" request authorizes `git fetch origin`, read-only live checks (including read-only `gh` checks on explicitly referenced cross-repo PRs/issues), and **DROP-only** cleanup of resources owned by this thread: closing its obsolete PRs/issues, retiring its obsolete `.scratch/` ticket, removing its clean orphaned ticket worktree/branch/WSL mirror slot, deleting its stale scheduled task, unwatching PRs, and settling this thread.

Hard guardrails:
- Never merge or mark a PR ready, and never close or modify another person's PR.
- Never rebase or force-push `feat/<feature>` or `feat/<feature>-w<N>`.
- Never mutate branches, files, or tracker state on `CONTINUE` (strictly read-only).
- Never acquire the global WSL verification lock or run `scripts/_merge-sync.ps1`.
- Never settle or clean up sibling threads.

## 1. Verify live state

Resolve `<main-worktree>` from `git worktree list --porcelain` (first entry), run `git -C <main-worktree> fetch origin`, and check live ground truth across every layer this thread touches:

- **GitHub:** linked PRs (`list_thread_pull_requests`) and PRs/issues opened or referenced by this thread via `gh` (including any explicit cross-repo PR/issue links).
- **Git & worktrees:** `git -C <main-worktree> worktree list --porcelain`, branch ancestry against `origin/main` (or the repo's primary branch / parent `feat/<feature>[-w<N>]` branch), and any dirty uncommitted files.
- **Local tracker (`.scratch/`):** ticket status (`ready-for-agent` / `claimed` / `waiting-human` / `blocked-external` / `resolved` / `closed` / `wontfix`), open direct dependents (`Blocked by:`), `waves.md`, and `roadmap.md`.
- **T3 state:** `list_scheduled_tasks` for any task bound to this thread.

Choose **DROP** only when evidence is unambiguous (already merged, resolved, superseded, or obsolete). Choose **CONTINUE** when the work is still needed or borderline.

Done when live state across every relevant layer is verified and **DROP** or **CONTINUE** is chosen.

## 2A. DROP — close, retire, clean up, settle

1. **Close GitHub items:** Close this thread's own open PR(s) and obsolete issue(s) with a one-line reason. If closing in favor of another open PR, leave any shared issue open for that PR to close.
2. **Retire `.scratch/` ticket (if applicable):** If this thread owns a non-terminal `.scratch/<feature>/issues/<NN>-<slug>.md` ticket, retire it under `tracker.lock` with reason and any successor link:
   ```powershell
   @'
   - <YYYY-MM-DD> wontfix. Retired via catch-up: <one-line reason and successor link>
   '@ | pwsh -NoProfile -File scripts/_ticket.ps1 -Feature <feature> -Ticket <NN-slug> -Action set-status -Status wontfix -Stdin
   ```
   Scan `.scratch/<feature>/issues/*.md` for open tickets whose `**Blocked by:**` references `<NN>`.
3. **Clean up thread-owned resources (strictly by recorded handle):**
   - **Orphaned ticket worktree (`<feature>/<NN>-<slug>`):** Only when clean (`git -C <ticket-wt> status --porcelain` is empty), remove it with `git -C <main-worktree> worktree remove <ticket-wt>`, delete the local ticket branch (`git -C <main-worktree> branch -D <feature>/<NN>-<slug>`), and clean its WSL mirror slot (`$env:WSL_UTF8='1'; wsl.exe -d <distro> --cd '<main-worktree>' --exec bash scripts/_verify-worktree.sh tickets/<feature>/<NN-slug> cleanup`). Leave dirty user edits and shared files untouched and note them.
   - **Merged feature worktree (`feat/<feature>` or `feat/<feature>-w<N>`):** Leave it untouched — do not run `scripts/_merge-sync.ps1`. Record the exact `pwsh -NoProfile -File scripts/_merge-sync.ps1 -Feature <feature> -PullRequest <N> [-Wave <W>]` command for the user.
   - **T3 resources:** Delete this thread's own stale scheduled task (`delete_scheduled_task`) if all tickets are terminal or the feature is merged. Call `unwatch_pull_request` for any watched PR on this thread.
4. **Settle gate:** Call `t3_thread_organize` with `action: "settle"` as your last tool call **only when all of the following hold**:
   - Every close, retirement, and cleanup step succeeded.
   - Zero open direct dependents remain on any retired ticket.
   - No already-merged `feat/<feature>[-w<N>]` worktree is waiting on `scripts/_merge-sync.ps1`.

   Post a brief receipt listing actions taken (and, if left unsettled, the exact blocker, open dependents, dirty files, or `_merge-sync.ps1` command).

## 2B. CONTINUE — read-only diagnosis and ELI5

1. **Diagnose (strictly read-only):**
   - Check branch drift against `origin/main` (or the parent `feat/<feature>[-w<N>]` branch via `git rev-list --left-right --count`) and scan base changes since divergence for conceptual conflicts (changed APIs, invariants, specs/ADRs, or moved/deleted paths).
   - Check dirty uncommitted files, live GitHub CI/review state, `blocked-external` / `waiting-human` prerequisites, and any referenced cross-repo PR/issue status.
   - Do not edit files, switch/sync branches, or run WSL verification builds.
2. **ELI5:** Leave this thread unsettled and write a 15-second plain-English summary (no commit logs or diff play-by-play; link referenced files, PRs, and threads verbatim):
   - **What this is:** one sentence on the goal and why it still matters.
   - **Where it's at:** PR/ticket/branch links, drift or conceptual-conflict status, dirty edits, and live CI/review/blocker state.
   - **What's left:** 1–3 bullets on actual blockers or remaining work.
   - **Next step:** one concrete action or single decision, recommendation first.
