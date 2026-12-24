# Stop points

**Self-unblock by default.** Every stop point below is **On surprise**—there are **no mandatory mid-ticket stops**. Exhaust the matching self-unblock path first; stop and ask the user **only** when a row below still holds.

| ID | When (after trying to self-unblock) | Ask |
| --- | --- | --- |
| **A** | **Contract or spec contradiction:** two viable interpretations materially change external API/wire contracts, user-visible semantics, or safety/data invariants—and `spec.md`, design docs, and existing code give no clear fail-closed winner (including an unexpected watch-list failure where design is silent, an upstream design change contradicting completed work, or two branches modifying the same contract incompatibly). | Quote the conflicting passages or observed before/now behavior. Lead with your recommended option and ask which holds. |
| **B** | **Major scope or architecture blowup:** finishing the ticket requires cross-cutting multi-module restructuring, invalidates sibling/downstream tickets or waves, requires splitting the ticket, or reveals the behavior already exists and makes the ticket obsolete. | State the obstacle, evidence, affected modules/tickets, and working-tree state. Keep `claimed` and ask how to replan. |
| **C** | **Unrecoverable environment, git, or external blocker:** still blocked outside the ticket's code after retry/self-healing—host WSL/toolchain stays dead after retry, an *existing* integration worktree has unexplained dirty edits or sits on the wrong branch, `git push` is refused by auth/permissions/branch protection, an external secret/dependency or unmerged cross-feature prerequisite is missing, a lock stays wedged after extended wait, or a testing-only wave in `remote: none` mode uncovers a pre-existing production bug. | Paste the observed error/state and what you already tried. Ask how to unblock. |

## Self-unblock playbook

Handle all of these autonomously without stopping:

- **Structure tickets and watch lists:** Inspect the target, add characterization tests, write `## Watch list` into `spec.md` when establishing a baseline, execute the move/seam, fix any test or reference regressions caused by your own edits, and report the changes in the final `Done` summary. When a watch-list test fails because `spec.md` explicitly requires the new behavior, rewrite the watch-list test to match and list it under `Watch-list rewritten`.
- **Minor spec gaps and review trade-offs:** When `**Design sources:**` is missing, proceed from `spec.md` and the ticket and note the omission in ticket comments. When code review or spec wording surfaces a minor wording gap, internal naming/visibility question, or trade-off with a clear conservative/fail-closed/existing-behavior default, adopt that safest default, record the decision in `spec.md` / ticket comments and the `Done` report, and continue.
- **Small adjacent edits and local test seams:** Apply contained mechanical edits (shared types, exports, fixtures, caller signature updates) or small local test seams directly—put local structural prep in its own commit on the ticket branch.
- **Missing integration worktree:** Acquire `tracker.lock`, re-check whether `.worktrees/<integration-branch>` exists (avoiding parallel creation races), and create it from `spec.md`'s `**Base branch:**` / primary branch (or `<prefix>/<feature>` for `sub-pr` waves). Escalate to **Stop C** only if an *existing* integration worktree is dirty or corrupt.
- **Rebase and merge conflicts:** Resolve additive or straightforward code, test, config, and `.md` conflicts yourself and verify green via `_merge-ticket.ps1`. Escalate to **Stop A** only when both sides altered the same contract incompatibly.
- **Transient failures, lock waits, flakes, and fixable preconditions:**
  - *Lock timeout (exit `124`):* confirm another build is actively running and retry once with `-WaitMinutes 120` (up to `180`); escalate to **Stop C** only if wedged/orphaned.
  - *Transient WSL/runner crash:* retry once before escalating to **Stop C**.
  - *Fixable merge preconditions (exit `24`/`25`):* tick verified ACs, fix formatting/hygiene, or reset stale mirror ownership (`_verify-worktree.sh <slot> cleanup`), then retry.
  - *Unrelated failing test in full, merge, or clean verification:* run the failing test in isolation. If it passes alone, log the flake in ticket comments and retry the verification run once.
- **Reproducible pre-existing bug or persistent flake outside ticket scope:**
  - *PR-backed repo (remote configured):* autonomously delegate an isolated worktree child task (`delegate_task` with `isolation: "worktree"`) instructed to fix it with `$full-stop` and open a standalone `fix(...)` PR against the base branch; watch the PR (`watch_pull_request`) until merged, then sync and resume.
  - *Local-only mode (`remote: none`):* fix it in its own dedicated `fix:` commit on the ticket branch and note it in ticket comments and the `Done` report—unless this ticket belongs to a **testing-only / follow-up property-test wave** (which must keep production code untouched), in which case keep `claimed` and escalate to **Stop C**.

## How to ask

- One message carries one decision (or the decisions raised by one event).
- Paste observed command output; explicitly mark inferences.
- Quote design/spec text where relevant; state if silent.
- Lead with your recommended answer, ask, then end your turn.
- A stop during merge never advances `<integration-branch>`.
