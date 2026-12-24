---
name: run-ticket
description: "Execute one implementation ticket (behavior or structure) in its own worktree, verify in WSL, review, and merge into the feature branch."
argument-hint: "<ticket-path or feature-slug>"
disable-model-invocation: true
---

# Run Ticket

Execute **one** implementation ticket on its own branch and Windows worktree, verify it in WSL, pass multi-axis code review, and fast-forward it into the feature integration branch. Every commit is green; self-unblock by default and stop only at [stop points](reference/stop-points.md) **A–C**.

Use the **Behavior loop** to introduce or change one observable behavior. Use the **Structure loop** to move code or build characterization/watch-list protection while preserving behavior.

Tickets live under `.scratch/<feature-slug>/` in the repository's **Windows main working tree**. Never claim a second ticket in the same session.

Read [stop points](reference/stop-points.md) now, and check against its table after every step. Read [tracker](reference/tracker.md) before reading or updating tickets or the watch list. Read [commands](reference/commands.md) before running Git, locks, or WSL verification. Consult [testing](reference/testing.md) for good-test examples and boundary mocking guidelines.

## Vocabulary

- **Public entry**: the seam where a test enters the system (CLI/build command, HTTP route, public handler/service/module entry). Every test enters through one.
- **Characterization test**: records what existing code does today. Passes the moment it is written.
- **New-behavior test**: specifies what the system should do after the change. Fails the moment it is written.
- **Watch list**: existing behaviors this feature might unintentionally change. Each row pairs a public entry with its characterization test.
- **Behavior ticket** (`Loop: behavior`): introduces or changes observable behavior. **Structure ticket** (`Loop: structure`): moves code, breaks dependencies, or establishes characterization/watch-list tests without changing behavior.
- **Integration branch (`<integration-branch>`)**: `<prefix>/<feature-slug>` (checked out at `.worktrees/<prefix>/<feature-slug>`) for single-PR and `sequential` wave features; `<prefix>/<feature-slug>-w<N>` (checked out at `.worktrees/<prefix>/<feature-slug>-w<N>`) for Wave `N` of a `sub-pr` feature (defined in `.scratch/<feature-slug>/waves.md`), where `<prefix>` is the optional `**Branch prefix:**` header in `waves.md` (validated `^[a-z0-9-]+$`, defaulting to `feat`).
- **Ticket branch**: `<feature-slug>/<NN>-<slug>`, cut from `<integration-branch>`, checked out at `.worktrees/<feature-slug>/<NN>-<slug>`, never pushed.
- **Big run**: full verification, clean verification, or ticket integration. Runs in WSL under the machine-wide verification lock (`scripts/_with-lock.ps1`). Targeted single-test runs do not hold the verification lock.
- **Green**: the repository's verification entry passes with exit code 0 (honoring only a documented exemption list in `AGENTS.md` or an explicit ticket-local test exception).

## Session start

1. **Orient from the main working tree.** Run `git worktree list --porcelain`; the first worktree is the Windows main working tree. Read its `AGENTS.md` (plus every authoritative doc it cites, such as `CLAUDE.md`, the repo's glossary from `docs/agents/domain.md` — e.g. `GLOSSARY.md` or `CONTEXT.md` — `docs/adr/`, and the tracker doc cited by `AGENTS.md`), the feature's `spec.md`, `map.md` (if present), `waves.md` (if present), and the assigned ticket.
   - If invoked with only `<feature-slug>` and no specific ticket path, pick the lowest-numbered eligible `implementation` ticket (`Status: ready-for-agent`, all blockers `resolved`, and in the earliest `open` wave when `waves.md` is present). If none is eligible, list unresolved tickets and their blockers, then end.
   - Read completed prerequisites and earlier resolved implementation tickets' `ready to merge` and `done` comments to learn what modules, fixtures, and conventions they left behind.

   Done when you can state the ticket's scope, loop type, wave & `<integration-branch>`, blockers, design sources, and reusable context from earlier tickets.

2. **Ensure the integration worktree.** Resolve `<prefix>` from optional `**Branch prefix:**` in `.scratch/<feature-slug>/waves.md` (defaulting to `feat`) and resolve `<integration-branch>` (`<prefix>/<feature-slug>` by default; `<prefix>/<feature-slug>-w<N>` when `waves.md` has `Mode: sub-pr` and the ticket has `**Wave:** N`), then locate `.worktrees/<integration-branch>` under the main working tree. If it is missing, acquire `tracker.lock`, re-check, and create it from `spec.md`'s `**Base branch:**` / primary branch (or `<prefix>/<feature-slug>` for `sub-pr` waves). Verify it sits on `<integration-branch>` and `git -C <it> status --short` is empty; otherwise stop (**Stop C**).

3. **Check design sources.** Read the ticket's `**Design sources:**` line (if absent, proceed from `spec.md` + ticket and note the omission once claimed). When `spec.md` records a design-source baseline commit, inspect commits and uncommitted diffs since that commit: adapt to non-contradictory updates, note unrelated changes in ticket comments once claimed, and stop (**Stop A**) only if an upstream change directly contradicts this ticket's contract.

4. **Claim under the tracker lock.** Run `pwsh -NoProfile -File <repo>\scripts\_ticket.ps1 -Feature <feature-slug> -Ticket <NN>-<slug> -Action claim -Branch <feature-slug>/<NN>-<slug> -Worktree <repo>\.worktrees\<feature-slug>\<NN>-<slug>` (`reference/tracker.md`):
   - Exit `10` (already `claimed` by another session): leave it untouched, state that in one line, and end.
   - If resuming your own `claimed` ticket, keep the claim, branch, and worktree; read the last stopped comment and run tests for changed files before continuing.
   - Exit `11`/`12` (not `ready-for-agent` or unresolved blocker): state that in one line and end.
   - Exit `0`: status is now `claimed` with the claim comment appended atomically.

   Done when this session exclusively holds the ticket's `claimed` status.

5. **Prepare the ticket worktree.** Create `.worktrees/<feature-slug>/<NN>-<slug>` on branch `<feature-slug>/<NN>-<slug>` from `<integration-branch>` as [commands](reference/commands.md) describes (resumed tickets keep theirs). All source edits and Git operations target this absolute worktree path; never edit code in the main working tree.

   If this ticket establishes a watch-list baseline, run the existing full suite under the verification lock, build the watch list through public entries, and record `## Watch list` in `spec.md` directly (apply the self-unblock playbook on any baseline failure; **Stop C** only if unrecoverable).

   Then run the loop declared in the ticket's `**Loop:**` field (`structure` or `behavior`). If `Loop` is missing and ambiguous, ask the user.

## Structure loop

On legacy code, structure tickets carry out the preparation steps of the Legacy Code Change Algorithm: identify change points, find test points, break dependencies, and write characterization tests before dependent behavior tickets run.

1. **Plan.** Identify the block that moves or the seam being introduced, the destination file, existing tests reaching it through public entries, and characterization tests to add, then proceed directly.

2. **Characterize.** Write characterization tests through public entries and run them on unmodified source. Adjust test assertions to record current behavior; if no public entry reaches the target, introduce the minimal test seam (or stop at **Stop B** only if exposing it requires cross-cutting restructuring).

   Done when all characterization tests pass on unmodified source.

3. **Move.** Apply the structural change while keeping behavior identical. If a characterization test fails, diagnose and fix the move yourself.

   Done when every characterization test still passes.

4. **Carry old tests.** Update existing tests that directly reference moved symbols. Change only references; preserve assertions. Diagnose and fix any regression introduced by the move.

5. **Commit.** Run full verification in WSL under the verification lock.

   Done when green and one commit holds this structural change alone.

6. **Review and record.** Run step 6 (Review) and step 7 (Record) of the Behavior loop below, then proceed to **Merge**.

## Behavior loop

One commit holds the behavior change. Any post-green refactoring is its own separate commit.

Small local test seams or mechanical adjacent edits belong on this ticket branch (put local structural prep in its own commit). Stop at **Stop B** only when the ticket requires cross-cutting multi-module restructuring, invalidates sibling/downstream tickets, or needs splitting.

When a ticket uncovers a reproducible pre-existing bug or persistent flake outside its scope (including in a **testing-only / follow-up property-test wave**), follow the pre-existing bug rule in [stop points](reference/stop-points.md): in PR-backed repos, delegate an isolated worktree `$full-stop` fix PR against the base branch and watch it until merged before resuming; in `remote: none` mode, fix it in a dedicated `fix:` commit on the ticket branch—except in a testing-only wave, where production code stays untouched and you keep `claimed` at **Stop C**.

1. **Red.** Write the failing new-behavior test through a public entry (following the Testing rules below) and run it. If it passes immediately because the behavior already exists and makes the ticket obsolete, stop at **Stop B**; otherwise debug the test until it fails for the missing behavior.

   Done when it fails specifically because this behavior does not exist yet.

2. **Green.** Make the smallest source change that passes the test. Avoid speculative behavior; keep any required mechanical adjacent edits minimal (stop at **Stop B** only on a major scope blowup).

   Done when the new-behavior test passes.

3. **Watch-list tests.** If `spec.md` has a watch list, run every watch-list test. When a watch-list test fails because `spec.md` explicitly requires the new behavior, rewrite the test and list it under `Watch-list rewritten`; stop at **Stop A** only if `spec.md` is silent or contradicts the change.

   Done when every watch-list test is green.

4. **Commit.** Re-read `spec.md` and the ticket to confirm no conflicting contract change landed (**Stop A** only on contradiction). Run full verification in WSL under the verification lock.

   Done when green and one commit holds this behavior alone (including any rewritten watch-list tests and required companion docs).

5. **Refactor.** If the green code calls for local cleanup or deepening, do it in a separate commit and re-run full verification under the lock.

6. **Review.** Run the `code-review` skill in parallel fresh-context sub-agents (Standards + Spec, plus the trigger-activated 3rd **Adversarial** axis when `docs/agents/testing-policy.md` exists and the diff hits its Trigger scope):
   - Use the **code-review model and reasoning effort** configured in `AGENTS.md` (or inherit if unset).
   - Each axis receives this ticket's commit log and diff since its base on `<integration-branch>`. Instruct reviewers to run read-only `git -C <repo> diff <base-sha>..<head-sha>` / `log` / `show` from the **main working tree** (all worktrees share `.git/objects`, avoiding transient Windows worktree lock/permission errors).
   - Each axis receives only its own materials (Standards: repo coding standards + Fowler smell baseline; Spec: ticket + `spec.md`; Adversarial when triggered: `docs/agents/testing-policy.md` + ticket + `spec.md` invariants/faults).
   - Fix any hard standard violation or concrete Adversarial bug / missing `INV-*`/`F-*` check in its own commit, with full verification green under the lock.
   - For minor spec wording gaps or review trade-offs with a clear conservative/fail-closed default, adopt that safest default, record it in `spec.md` / ticket comments and the `Done` report, and continue. Stop at **Stop A** only for a material external-contract or invariant contradiction with no clear safe default.

   Done when all active review reports are aggregated, concrete findings are fixed and verified, and no spec/invariant ambiguity remains open.

7. **Record.** Tick every satisfied `- [ ]` Acceptance Criterion and append the `ready to merge` comment under `tracker.lock` via `pwsh -NoProfile -File <repo>\scripts\_ticket.ps1 -Feature <feature-slug> -Ticket <NN>-<slug> -Action ready -Commits "<hashes>" -Changed "<summary>" -Review "<outcome>" -AllAc` (keep `Status: claimed`; `_merge-ticket.ps1` refuses to integrate tickets with unchecked Acceptance Criteria unless `-AllowUncheckedAc` is explicitly passed).

   Then proceed to **Merge**.

## Merge

1. **Rebase outside the lock.** Rebase the ticket branch onto the tip of `<integration-branch>`, resolving additive or straightforward code, test, config, and `.md` conflicts yourself. Abort and stop at **Stop A** only when both sides modified the same contract incompatibly.

   Done when the ticket branch replays cleanly on `<integration-branch>`.

2. **Merge run.** Run `pwsh -NoProfile -File <repo>\scripts\_merge-ticket.ps1 -Feature <feature-slug> -Ticket <NN>-<slug>` from the Windows main working tree. Under the machine-wide verification lock it resolves `<integration-branch>` from `waves.md`, rebases if needed, runs full verification in WSL on the exact candidate commit, checks the ticket under `tracker.lock`, fast-forwards `<integration-branch>`, marks the ticket `resolved`, and removes the clean ticket worktree, merged local branch, and WSL mirror.
   - Exit `124`: check lock holder and retry with extended `-WaitMinutes` -> **Stop C** only if wedged.
   - Exit `20` (rebase conflict): resolve in step 1 and re-run (`Stop A` only on incompatible contract conflict).
   - Exit `21` (verification red): fix your own regression, retry once on isolated flake, or apply the pre-existing bug rule in [stop points](reference/stop-points.md) -> **Stop C** only if unrecoverable.
   - Exit `24`/`25` (precondition or unexpected failure): fix self-inflicted preconditions (ACs, hygiene, stale mirror owner) and retry WSL once -> **Stop C** only if unrecoverable.

3. **Verify cleanup.** Confirm `_merge-ticket.ps1` reported cleanup success; only if it emitted a `CLEANUP WARNING` (or was invoked with `-KeepWorktree`) should you run the manual fallback commands in [commands](reference/commands.md). Keep all three (worktree, branch, WSL mirror) if the session stopped or was interrupted.

4. **Wave / feature completion.** Check `.scratch/<feature-slug>/issues/*.md` (and `waves.md`, if present):
   - **Active wave complete** (when `waves.md` is present: every `implementation` ticket in the active wave is `resolved`/`closed`/`wontfix` with at least one `resolved`; when `waves.md` is absent: every ticket in the feature is terminal with at least one `implementation` ticket `resolved`): proceed immediately — without waiting for human confirmation — to run clean verification under the verification lock (using `Get-WaveVerifySlot` — `features/<feature>[-w<N>]` for default `feat` prefix or `branches/<prefix>/<feature>[-w<N>]` for custom prefixes such as `perf`). If a remote is configured, push `<integration-branch>` and open (or reuse) the **draft PR** using the `pr` skill template (see [commands](reference/commands.md); honor `**Base branch:**` in `spec.md` for non-`sub-pr` targets); never mark the draft PR ready for review or merge it without explicit human consent. In **local-only mode (`remote: none`)**, stop after clean verification passes and report to the user for explicit approval before merging locally into the primary branch (never push or run `gh pr` commands).
   - **Wave still open**: skip clean verification and PR creation (unless `AGENTS.md` explicitly overrides this rule); proceed to the report below.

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

- **Merged:** `<integration-branch>` at `<integrated SHA>` (commits: `<short hashes>`)
- **Review:** <findings fixed, or "Clean">
- **Watch-list rewritten:** <names> *(omit bullet if none)*
- **Left for later tickets:** <modules, fixtures, conventions> *(omit bullet if none)*
- **Wave / Feature PR:** <draft PR URL> (clean verification green; ready for human review/merge, then run `pwsh -NoProfile -File scripts/_merge-sync.ps1 -Feature <feature-slug> [-Wave <N>] -PullRequest <number>`) *(include when this ticket completed the wave or feature)*

**Still on the frontier:**
- <eligible ticket titles, one per bullet; or "None" — if this ticket completed the wave, note any next-wave tickets awaiting merge/sync of the draft PR above>
```

If this ticket answered or narrowed an open question in `.scratch/<feature-slug>/map.md`, append a short **Open question update** section naming the question, the evidence, suggested map/spec wording, and invite the human to run a planning session.

## Interrupted

If stopped mid-ticket, append a comment under `tracker.lock` recording loop, step, evidence, commits, and uncommitted changes. Keep `Status: claimed`, the ticket branch, and its worktree so the human can resume in this thread or abandon it cleanly.
