---
name: run-ticket
description: "Execute one implementation ticket (behavior or structure) in its own worktree, verify in WSL, review, and merge into the feature branch."
argument-hint: "<ticket-path or feature-slug>"
disable-model-invocation: true
---

# Run Ticket

Execute **one** implementation ticket on its own branch and Windows worktree, verify it in WSL, pass two-axis code review, and fast-forward it into the feature integration branch. Every commit is green, and every judgement call stops for the human.

Use the **Behavior loop** to introduce or change one observable behavior. Use the **Structure loop** to move code or build characterization/watch-list protection while preserving behavior.

Tickets live under `.scratch/<feature-slug>/` in the repository's **Windows main working tree**. Never claim a second ticket in the same session.

Read [stop points](reference/stop-points.md) now, and check against its table after every step. Read [tracker](reference/tracker.md) before reading or updating tickets or the watch list. Read [commands](reference/commands.md) before running Git, locks, or WSL verification. Consult [testing](reference/testing.md) for good-test examples and boundary mocking guidelines.

## Vocabulary

- **Public entry**: the seam where a test enters the system (CLI/build command, HTTP route, public handler/service/module entry). Every test enters through one.
- **Characterization test**: records what existing code does today. Passes the moment it is written.
- **New-behavior test**: specifies what the system should do after the change. Fails the moment it is written.
- **Watch list**: existing behaviors this feature might unintentionally change. Each row pairs a public entry with its characterization test.
- **Behavior ticket** (`Loop: behavior`): introduces or changes observable behavior. **Structure ticket** (`Loop: structure`): moves code, breaks dependencies, or establishes characterization/watch-list tests without changing behavior.
- **Integration branch**: `feat/<feature-slug>`, checked out at `.worktrees/feat/<feature-slug>`.
- **Ticket branch**: `<feature-slug>/<NN>-<slug>`, cut from `feat/<feature-slug>`, checked out at `.worktrees/<feature-slug>/<NN>-<slug>`, never pushed.
- **Big run**: full verification, clean verification, or ticket integration. Runs in WSL under the machine-wide verification lock (`scripts/_with-lock.ps1`). Targeted single-test runs do not hold the verification lock.
- **Green**: the repository's verification entry passes with exit code 0 (honoring only a documented exemption list in `AGENTS.md` or an explicit ticket-local test exception).

## Session start

1. **Orient from the main working tree.** Run `git worktree list --porcelain`; the first worktree is the Windows main working tree. Read its `AGENTS.md` (plus every authoritative doc it cites, such as `CLAUDE.md`, the repo's glossary from `docs/agents/domain.md` — e.g. `GLOSSARY.md` or `CONTEXT.md` — `docs/adr/`, and the tracker doc cited by `AGENTS.md`), the feature's `spec.md`, `map.md` (if present), and the assigned ticket.
   - If invoked with only `<feature-slug>` and no specific ticket path, pick the lowest-numbered eligible `implementation` ticket (`Status: ready-for-agent`, all blockers `resolved`). If none is eligible, list unresolved tickets and their blockers, then end.
   - Read completed prerequisites and earlier resolved implementation tickets' `ready to merge` and `done` comments to learn what modules, fixtures, and conventions they left behind.

   Done when you can state the ticket's scope, loop type, blockers, design sources, and reusable context from earlier tickets.

2. **Check the integration worktree.** Locate `.worktrees/feat/<feature-slug>` under the main working tree. Verify it exists, sits on `feat/<feature-slug>`, and `git -C <it> status --short` is empty. Otherwise stop (stop point 17).

3. **Check design sources.** Read the ticket's `**Design sources:**` line (missing is stop point 15). When `spec.md` records a design-source baseline commit, inspect commits and uncommitted diffs since that commit. If a change alters the behavior this ticket builds, stop (stop point 15). Note unrelated changes in the ticket comments once claimed.

4. **Claim under the tracker lock.** Run `pwsh -NoProfile -File <repo>\scripts\_ticket.ps1 -Feature <feature-slug> -Ticket <NN>-<slug> -Action claim` (or acquire `tracker.lock` via `scripts/_with-lock.ps1 -Lock tracker -File <temp.ps1>` if `_ticket.ps1` is absent). Re-read the ticket and its blockers:
   - If already `claimed` by another session, leave it untouched, state that in one line, and end.
   - If resuming your own `claimed` ticket, keep the claim, branch, and worktree; read the last stopped comment and run tests for changed files before continuing.
   - Otherwise verify `Status: ready-for-agent` and all blockers `resolved`, set `**Status:** claimed`, append the claim comment (`reference/tracker.md`), and atomically save.

   Done when this session exclusively holds the ticket's `claimed` status.

5. **Prepare the ticket worktree.** Create `.worktrees/<feature-slug>/<NN>-<slug>` on branch `<feature-slug>/<NN>-<slug>` from `feat/<feature-slug>` as [commands](reference/commands.md) describes (resumed tickets keep theirs). All source edits and Git operations target this absolute worktree path; never edit code in the main working tree.

   If this ticket establishes a watch-list baseline, run the existing full suite under the verification lock, build the watch list through public entries, and stop for human confirmation (stop points 1 and 6) before writing `## Watch list` into `spec.md`.

   Then run the loop declared in the ticket's `**Loop:**` field (`structure` or `behavior`). If `Loop` is missing and ambiguous, ask the user.

## Structure loop

On legacy code, structure tickets carry out the preparation steps of the Legacy Code Change Algorithm: identify change points, find test points, break dependencies, and write characterization tests before dependent behavior tickets run.

1. **Plan.** Name the block that moves or the seam being introduced, the destination file, existing tests reaching it through public entries, and characterization tests to add. Stop for confirmation (stop point 2).

   Done when the human approves the plan.

2. **Characterize.** Write characterization tests through public entries and run them with no source changed. A test that fails is fixed in the test, never in the source (after two fixes, stop point 3). When no public entry reaches the target, stop (stop point 8).

   Done when all characterization tests pass on unmodified source.

3. **Move.** Apply the structural change while keeping behavior identical.

   Done when every characterization test still passes (a failure reverts the move and stops at stop point 4).

4. **Carry old tests.** Update existing tests that directly reference moved symbols. Change only references; preserve assertions. If an unrelated old test fails, stop (stop point 5).

5. **Commit.** Run full verification in WSL under the verification lock.

   Done when green and one commit holds this structural change alone.

6. **Review and record.** Run step 6 (Review) and step 7 (Record) of the Behavior loop below, then proceed to **Merge**.

## Behavior loop

One commit holds the behavior change. Any post-green refactoring is its own separate commit.

If you discover **unplanned structural work** required before this behavior can be implemented (no public entry reaches the target, tightly coupled dependency blocks testing, or the smallest change forces wide edits), **stop immediately at stop point 25**. Record the obstacle, evidence, loop step, and working-tree state; keep the claim and wait for the human. Do not expand scope silently.

1. **Red.** Write the failing new-behavior test through a public entry (following the Testing rules below) and run it.

   Done when it fails specifically because this behavior does not exist yet (otherwise after one adjustment, stop point 9).

2. **Green.** Make the smallest source change that passes the test. Do not add speculative behavior or edit unrelated files (stop point 10 if passing requires edits outside this behavior).

   Done when the new-behavior test passes.

3. **Watch-list tests.** If `spec.md` has a watch list, run every watch-list test.

   Done when every watch-list test is green. Any failure is a mandatory stop (stop point 11); after the human's answer, either rewrite the test or adjust the code to preserve today's behavior.

4. **Commit.** Re-read `spec.md` and the ticket to verify no passage affecting this ticket changed (stop point 15). Run full verification in WSL under the verification lock.

   Done when green and one commit holds this behavior alone (including any rewritten watch-list tests and required companion docs).

5. **Refactor.** If the green code calls for local cleanup or deepening, do it in a separate commit and re-run full verification under the lock.

6. **Review.** Run the `code-review` skill in parallel fresh-context sub-agents (Standards + Spec, plus the trigger-activated 3rd **Adversarial** axis when `docs/agents/testing-policy.md` exists and the diff hits its Trigger scope):
   - Use the **code-review model and reasoning effort** configured in `AGENTS.md` (or inherit if unset).
   - Each axis receives this ticket's commit log and diff since its base on `feat/<feature-slug>`. Instruct reviewers to run read-only `git -C <repo> diff <base-sha>..<head-sha>` / `log` / `show` from the **main working tree** (all worktrees share `.git/objects`, avoiding transient Windows worktree lock/permission errors).
   - Each axis receives only its own materials (Standards: repo coding standards + Fowler smell baseline; Spec: ticket + `spec.md`; Adversarial when triggered: `docs/agents/testing-policy.md` + ticket + `spec.md` invariants/faults).
   - Fix any hard standard violation or concrete Adversarial bug / missing `INV-*`/`F-*` check in its own commit, with full verification green under the lock.
   - Stop for any finding about design/spec ambiguity or an unspecified invariant trade-off (stop point 16).

   Done when all active review reports are aggregated, concrete findings are fixed and verified, and no spec/invariant ambiguity remains open.

7. **Record.** Tick every satisfied `- [ ]` Acceptance Criterion and append the `ready to merge` comment under `tracker.lock` via `pwsh -NoProfile -File <repo>\scripts\_ticket.ps1 -Feature <feature-slug> -Ticket <NN>-<slug> -Action ready -Commits "<hashes>" -Changed "<summary>" -Review "<outcome>" -AllAc` (keep `Status: claimed`; `_merge-ticket.ps1` refuses to integrate tickets with unchecked Acceptance Criteria unless `-AllowUncheckedAc` is explicitly passed).

   Then proceed to **Merge**.

## Merge

1. **Rebase outside the lock.** Rebase the ticket branch onto the tip of `feat/<feature-slug>`:
   - Documentation (`.md`) conflict: keep both sides unless both sides edited the same entry, row, or paragraph (abort and stop at stop point 19).
   - Code, test, or config conflict: abort rebase and stop (stop point 20).

   Done when the ticket branch replays cleanly on `feat/<feature-slug>`.

2. **Merge run.** Run `pwsh -NoProfile -File <repo>\scripts\_merge-ticket.ps1 -Feature <feature-slug> -Ticket <NN>-<slug>` from the Windows main working tree. Under the machine-wide verification lock it rebases if needed, runs full verification in WSL on the exact candidate commit, checks the ticket under `tracker.lock`, fast-forwards `feat/<feature-slug>`, marks the ticket `resolved`, and removes the clean ticket worktree, merged local branch, and WSL mirror.
   - Exit 124 (or 18): lock timeout -> stop point 18.
   - Rebase conflict -> stop point 20.
   - Verification red -> stop point 21 (if a test passes when run alone, note the flake in comments and retry once).
   - Precondition or unexpected failure -> stop point 24.

3. **Verify cleanup.** Confirm `_merge-ticket.ps1` reported cleanup success; only if it emitted a `CLEANUP WARNING` (or was invoked with `-KeepWorktree`) should you run the manual fallback commands in [commands](reference/commands.md). Keep all three (worktree, branch, WSL mirror) if the session stopped or was interrupted.

4. **Feature PR rule.** By default, draft PR creation and clean feature verification wait until the human confirms feature closure (see `commands.md`). Only push or open a draft PR inside a ticket session if `AGENTS.md` explicitly overrides this rule (for example, pushing after the first and last merge).

## Testing and test doubles

Every test must verify observable behavior through a public seam and survive internal refactoring. Consult [testing](reference/testing.md) for boundary mocking examples, and `docs/agents/testing-policy.md` (when present) for invariant layers, steppable seams, and observable-assertion rules.

- **Good tests**: describe *what* the system does from a caller's perspective; assert through the public interface; use independent expected values (known literals or worked examples from the spec).
- **Avoid anti-patterns**:
  - *Implementation-coupled*: mocking internal collaborators, testing private methods, asserting call counts/order, or bypassing the interface to inspect internal state directly.
  - *Tautological*: recomputing the expected value with the same logic as the code under test.
  - *Horizontal slicing*: writing a bulk batch of tests before implementing the first behavior; work one vertical slice at a time.
- **Test doubles at system boundaries only**: replace only external services, network, clock, or non-deterministic I/O. Keep your own modules, internal collaborators, and test databases real. Inject external dependencies rather than constructing them inside the module.
- When interface shape or seam placement is unclear, consult the `codebase-design` skill vocabulary.

## After the merge: report, then end

Output the report directly as rendered Markdown (**never wrap the report in a code fence or code block**, or it will not render), following this layout, and end your turn without claiming another ticket:

```markdown
### Done: <NN> <title>

<One or two sentences summarizing what changed.>

- **Merged:** `feat/<feature-slug>` at `<integrated SHA>` (commits: `<short hashes>`)
- **Review:** <findings fixed, or "Clean">
- **Watch-list rewritten:** <names> *(omit bullet if none)*
- **Left for later tickets:** <modules, fixtures, conventions> *(omit bullet if none)*

**Still on the frontier:**
- <eligible ticket titles, one per bullet; or "None">
```

If this ticket answered or narrowed an open question in `.scratch/<feature-slug>/map.md`, append a short **Open question update** section naming the question, the evidence, suggested map/spec wording, and invite the human to run a planning session.

## Interrupted

If stopped mid-ticket, append a comment under `tracker.lock` recording loop, step, evidence, commits, and uncommitted changes. Keep `Status: claimed`, the ticket branch, and its worktree so the human can resume in this thread or abandon it cleanly.
