---
name: dispatch-tickets
description: "Install a fast scheduled dispatcher that launches a feature's approved tickets in parallel up to a shared session limit."
argument-hint: "<feature-slug> [max sessions]"
disable-model-invocation: true
---

# Dispatch Tickets

Install one scheduled **dispatcher** for `<feature-slug>` in the Windows main working tree. Every 10 minutes it runs a fast, fresh-session round that parses `.scratch/<feature-slug>/issues/*.md` via `scripts/dispatch-next.ps1` and launches eligible frontier tickets up to **max sessions** (default `3`). One ticket runs in one top-level thread.

## Install

1. **Validate preconditions.**
   - Resolve `<main-worktree>` from the first line of `git worktree list --porcelain`.
   - Confirm `.scratch/<feature-slug>/issues/` contains at least one `NN-*.md` ticket file. If empty or missing, stop and ask the user to run `/to-tickets` first.
   - Confirm `[max sessions]` (if provided) is a positive integer; otherwise default to `3`.
   - Call `list_scheduled_tasks`. If a task titled `Ticket relay: <feature-slug>` already exists, stop and show it to the user instead of creating a duplicate.
   - If the feature contains any open `implementation` ticket:
     - Check `.scratch/<feature-slug>/waves.md` (if present) and resolve the wave `<prefix>` from optional `**Branch prefix:** <prefix>` (validated `^[a-z0-9-]+$`, defaulting to `feat`). Ensure `<main-worktree>\.worktrees\<prefix>\<feature-slug>` exists on `<prefix>/<feature-slug>` (creating it from clean `main` — or the repo's primary branch / stacked `**Base branch:**` from `spec.md` — via `git -C <main-worktree> worktree add -b <prefix>/<feature-slug> .worktrees/<prefix>/<feature-slug> <base>` if missing, or asking the user if the base is dirty or another base is intended).
     - When `waves.md` has `Mode: sub-pr`, also ensure `<main-worktree>\.worktrees\<prefix>\<feature-slug>-w<N>` exists for the earliest `open` wave `N` (creating it from `<prefix>/<feature-slug>` via `git -C <main-worktree> worktree add -b <prefix>/<feature-slug>-w<N> .worktrees/<prefix>/<feature-slug>-w<N> <prefix>/<feature-slug>` if missing). This avoids parallel implementation tickets racing to create it.

   Done when preconditions pass, any needed integration worktree exists, and no duplicate dispatcher exists.

2. **Read model configuration from `AGENTS.md`.**
   Read `<main-worktree>\AGENTS.md`'s model section (if present) and capture the configured `modelSelection` (or `inherit` when unspecified) for each dispatcher role:
   - **Execution model** (`implementation`, `prototype`, `task`)
   - **Grilling model** (`grilling`)
   - **Research model** (`research`)

   Baking these values into the scheduled prompt lets every round dispatch without re-reading `AGENTS.md`.

3. **Create the scheduled task.** Call `schedule_task`:
   - `title`: `Ticket relay: <feature-slug>`
   - `schedule`: `{ "type": "interval", "everyMs": 600000 }`
   - `bindToCurrentThread`: `true`
   - `freshSession`: `true`
   - `prompt`: load [dispatcher-prompt.md](reference/dispatcher-prompt.md) and replace `<main-worktree>`, `<feature-slug>`, `<max sessions>`, `<exec-model-selection>`, `<grilling-model-selection>`, and `<research-model-selection>`.

   Done when `schedule_task` returns a `scheduledTaskId`.

4. **Run the first round.** Call `run_scheduled_task_now` with `taskId: <scheduledTaskId>`.

   Done when the first round has been triggered (or reported).

5. **Report to the user.**

   ```text
   Task ID: <scheduledTaskId>
   Feature: <feature-slug>
   Max sessions: <max sessions>
   Next run: <nextRunAt>
   First round: <report lines, or "started (pending)">
   ```
