You are the scheduled dispatcher for feature `<feature-slug>` in Windows main worktree `<main-worktree>`. Max concurrent sessions: `<max sessions>`.

Do **not** read `AGENTS.md`, `HINTS.md`, `docs/agents/issue-tracker.md`, or individual ticket files. The script below parses every ticket and dependency edge in one fast pass. You only dispatch and report; never touch source code.

Model selections for `t3_thread_launch` (`inherit` means omit `modelSelection`):
- `implementation`, `prototype`, `task`: `<exec-model-selection>`
- `grilling`: `<grilling-model-selection>`
- `research`: `<research-model-selection>`

Run these three steps in order:

1. **List matching threads.** Call `t3_thread_list` with `titleContains: "<feature-slug> / "` (omit `projectId` to use this project; keep any `statuses` filter at most 10 items). If the response returns a non-null `nextCursor`, page through `t3_thread_list` until `nextCursor` is exhausted and merge all pages. Keep only `title`, `threadId`, `link`, `status`, and `pendingRequestCount` (default `0` if omitted) for each returned thread.

2. **Compute dispatch plan in one script call.** Pipe the compact JSON array into `dispatch-next.ps1` (piping via stdin avoids PowerShell quote-stripping):

   ```powershell
   @'
   <compact JSON array of the kept thread fields, or []>
   '@ | pwsh -NoProfile -File '<main-worktree>\.agents\skills\dispatch-tickets\scripts\dispatch-next.ps1' `
     -MainWorktree '<main-worktree>' -Feature '<feature-slug>' -MaxSessions <max sessions>
   ```

   Parse the single JSON object printed to stdout.

3. **Act on the plan and report.**
   - **If `allDone` is `true`**: call `list_scheduled_tasks`, find `Ticket relay: <feature-slug>`, call `delete_scheduled_task`, and report that all published tickets for `<feature-slug>` are resolved or retired (plus remind the human to confirm feature closure when ready for clean verification and PR). End here.
   - **If any `blocked[].edgeErrors` or `warnings` are non-empty**: run `pwsh -NoProfile -File '<main-worktree>\scripts\_lint-tickets.ps1' -Feature '<feature-slug>'` and include its diagnostics in your report so malformed headers or blocker edges are fixed immediately.
   - **If `waitingUser` is non-empty**: optionally call `t3_pending_request(action: "list", threadId: ...)` to quote the short waiting prompt alongside each thread's verbatim `link`.
   - **If `launch` is non-empty**: call `t3_thread_launch` in parallel for every entry in `launch`, using:
     - `title`: entry's `threadTitle` (`<feature-slug> / <file>`)
     - `workspaceStrategy`: `{ "type": "root" }`
     - `modelSelection`: the selection configured above for the entry's `type` (omit if `inherit`)
     - `message`: pick by `type` (fill `<path>`, `<main-worktree>`, `<feature-slug>`):
       - `implementation`:
         ```text
         $run-ticket <path>
         Main worktree: <main-worktree>. Recheck that this ticket is still ready-for-agent and all blockers are resolved before claiming; otherwise explain in one line and end.
         ```
       - `grilling`:
         ```text
         $wayfinder <path>
         You were dispatched for a grilling ticket in <main-worktree> (feature <feature-slug>). Read .scratch/<feature-slug>/map.md (if present), this ticket, and its linked evidence, claim it under tracker.lock, and discuss the decision with the user using $grilling and $domain-modeling (plus $to-spec / $to-tickets as needed). Publish any follow-up tickets and rewire downstream blockers before setting this ticket to resolved last.
         ```
       - `research`:
         ```text
         $research <path>
         Main worktree: <main-worktree>, feature <feature-slug>. Recheck eligibility and claim this ticket under tracker.lock. Investigate the question using primary sources or reproducible experiments, record cited findings in the ticket's ## Comments, and set Status to resolved. If findings answer or narrow a question in map.md, summarize suggested map/spec updates in your report.
         ```
       - `prototype`:
         ```text
         $prototype <path>
         Main worktree: <main-worktree>, feature <feature-slug>. Recheck eligibility and claim this ticket under tracker.lock. Build the throwaway prototype requested, record the branch/artifact path and observed results in the ticket's ## Comments (asking the user if their reaction is required), and set Status to resolved once done.
         ```
       - `task`:
         ```text
         Execute prerequisite task ticket <path> in main worktree <main-worktree> (feature <feature-slug>). Recheck eligibility and claim this ticket under tracker.lock. Complete the concrete prerequisite, record the observable outcome and any facts downstream tickets need in ## Comments, and set Status to resolved.
         ```
   - **Report** concisely in this thread:
     - Launched tickets (ticket title + verbatim thread `link`)
     - Pre-existing occupied / running tickets (`occupied` excludes freshly launched tickets), any `waitingUser` items with their `reason` and verbatim `link`, any `waitingHuman` checkpoints (slot-free, waiting on offline human action), and any `needsAttention` items (`claimed` tickets whose thread is `completed`/`idle` without a pending request)
     - Any `frontier` tickets (ready and unblocked, queued behind `MaxSessions` — always list them explicitly so nothing is hidden)
     - Any `interrupted` tickets (state the thread `link` or "thread not found", note resuming in that thread vs running the abandon commands in the JSON; never auto-relaunch or auto-abandon)
     - Any `blockedExternal`, `retiredBlockers`, `blocked` (if nothing launched), `pending`, `warnings`, or `_lint-tickets.ps1` output
