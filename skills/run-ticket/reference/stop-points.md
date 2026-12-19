# Stop points

After every step of `run-ticket`, check where you are against this table. A matching row is a stop: ask, then end your turn.

**Mandatory** rows always stop. **On surprise** rows stop when triggered. A finding that breaks a documented coding standard is **not** a stop: fix it in its own commit and record it in the ticket comments.

| # | When | Ask | Kind |
| --- | --- | --- | --- |
| 1 | Baseline: existing full suite fails before any change | Paste failing tests. Continue anyway (record accepted baseline failures), or stop here? | On surprise |
| 2 | Structure loop: before moving code or introducing a seam | Name the moving block, destination, existing tests reaching it via public entries, and characterization tests to add. Proceed? | Mandatory |
| 3 | Characterization test fails with no source changed, after two test fixes | Paste expected vs actual output. | On surprise |
| 4 | After a structural move, a characterization test fails | Paste before/after behavior. Revert the move first. | On surprise |
| 5 | After a structural move, an unrelated old test fails | Name the failing tests and why their link is unclear. | On surprise |
| 6 | Baseline/watch-list structure ticket: watch list built | Confirm behavior tickets with blockers, the watch list, and the design sources. | Mandatory |
| 7 | A behavior's design is missing or self-contradictory | Quote the passages. Which holds? | On surprise |
| 8 | A watch-list target has no reachable public entry | Adjust structure first, or leave unrecorded? | On surprise |
| 9 | New-behavior test passes immediately, or fails for the wrong reason after one fix | Paste the test output. | On surprise |
| 10 | Passing the new-behavior test requires edits outside this ticket's scope | Name the extra files and changes needed. Widen scope? | On surprise |
| 11 | A watch-list test fails | See row 11 format below. | Mandatory |
| 12 | Unrelated tests fail in full verification, or the suite cannot run | Paste failing tests and whether this change touched their area. | On surprise |
| 13 | A ticket turns out much larger than scoped | Explain what it actually entails. Split the ticket? | On surprise |
| 14 | Ticket is merged | Output the completion report and end the session. | Mandatory |
| 15 | Before claiming or committing: design sources, `spec.md`, or ticket changed in a way affecting this ticket; or ticket lacks `Design sources` | Paste changed passages and work done so far. Which holds? | On surprise |
| 16 | Code review (Spec or Adversarial axis) reports an ambiguity in design, spec meaning, or an unspecified invariant trade-off | Quote the finding and the spec/design passage it cites. | On surprise |
| 17 | Session start: integration worktree missing or dirty | Paste `git status --short` or missing path. | On surprise |
| 18 | Lock wait timed out (exit 124) | State which lock timed out after waiting. | On surprise |
| 19 | Rebase: both sides edited the same entry, row, or paragraph of a `.md` file (rebase aborted) | Paste both versions. Which holds? | On surprise |
| 20 | Rebase: conflict in code, tests, or config (rebase aborted) | Paste conflicting hunks. Which resolution? | On surprise |
| 21 | Merge run: verification is red after rebase | Paste failing tests and whether each side alone was green. How to fix? | On surprise |
| 22 | Clean verification fails at wave or feature completion | Paste tail of output. Nothing pushed. How to fix? | On surprise |
| 23 | Push refused | Paste command and error. Human pushes. | On surprise |
| 24 | Merge run failed a precondition, or Git/WSL/test runner failed unexpectedly | Paste command output. | On surprise |
| 25 | Behavior ticket discovers unplanned structural work needed before implementing the behavior | Stop immediately. Record the blocked entry/dependency, evidence, loop step, and working-tree state. Keep `claimed` and wait for the human to replan. | Mandatory |
| 26 | Testing-only / follow-up property-test wave uncovers a bug in existing production code | Stop immediately. Record the minimal failing seed/repro and affected production seam. Do not patch production code in the testing wave; keep `claimed` so a separate `fix(...)` PR lands first. | Mandatory |

## How to ask

- One message carries one decision (or the decisions raised by one event).
- Paste observed command output; explicitly mark inferences.
- Quote design/spec text where relevant; state if silent.
- Lead with your recommended answer, ask, then end your turn.
- A stop during merge never advances `feat/<feature-slug>`.

## Row 11: Watch-list test failed

Bundle all watch-list failures from one behavior change into one message, with five items per failure:

1. **Place**: its row in the watch list.
2. **Before**: the behavior the test asserted.
3. **Now**: actual output from the run.
4. **Design**: quoted design passage, or "design is silent".
5. **Recommendation**: proposed new behavior and rewritten assertion.

The human chooses: **As recommended** (rewrite test), **Different new behavior** (rewrite test to match), or **Keep today's behavior** (adjust code, keep test). If the choice alters agreed behavior or another ticket's acceptance criteria, note the evidence and wait for planning to update the spec/tickets.
