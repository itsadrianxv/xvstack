---
name: to-tickets
description: "Break a spec, map, or conversation into local tickets under .scratch/<feature-slug>/issues/ with types, loops, design sources, and accurate blocking edges."
argument-hint: "<feature-slug>"
disable-model-invocation: true
---

# To Tickets

Break confirmed work (from a spec, a `wayfinder` map, or the current conversation) into local Markdown tickets under `.scratch/<feature-slug>/issues/<NN>-<slug>.md` in the **Windows main working tree**.

Read `docs/agents/issue-tracker.md` (and `.scratch/<feature-slug>/map.md` / `spec.md` when present). Tickets live locally in UTF-8 Markdown, written in the language set by `AGENTS.md` (default Chinese).

## Process

### 1. Gather context

Work from the current conversation, plus any spec/map/ticket path passed as an argument. In follow-up planning rounds, read existing tickets under `.scratch/<feature-slug>/issues/` so you reuse existing work, keep existing numbers intact, and continue numbering cleanly.

### 2. Explore the codebase (when needed)

Use the repo's glossary vocabulary (check `docs/agents/domain.md`, e.g. `GLOSSARY.md` or `CONTEXT.md`) and respect `docs/adr/`. Look for prefactoring or legacy preparation needed before changing behavior ("make the change easy, then make the easy change").

### 3. Draft tickets and blocking edges

All five ticket types share one numbered sequence per feature (`01`, `02`, ...) and may depend on each other across types:

- **`implementation`**: vertical **tracer-bullet** slice delivering one observable behavior (or one structural move), verifiable on its own, sized for a single fresh session. Choose `**Loop:**`:
  - `structure`: on legacy code, assign identifying change points, finding test seams, breaking dependencies, writing characterization/watch-list tests, introducing steppable/fault-injectable test seams, or moving code without changing behavior to a structure ticket. Make dependent behavior tickets block on it.
  - `behavior`: introduce or change one observable behavior through the agreed public entry. When `spec.md` defines `INV-*` or `F-*` rows (per `docs/agents/testing-policy.md`), follow ID-only discipline: cite relevant `INV-*`/`F-*` IDs in 1–2 concise acceptance criteria without copying prose definitions or fault tables.
- **`research`**: investigate a sharp question against primary sources or a reproducible experiment.
- **`prototype`**: build a throwaway prototype to test a state model, interface, or UI feel.
- **`grilling`**: a focused human decision session (state opening question, scope affected, evidence to read, and target outcome). May be pre-planned behind a `research`/`prototype` blocker.
- **`task`**: concrete prerequisite work that unblocks downstream decisions or implementation.

**Sizing & slicing rules (`implementation` tickets):**

- **One behavior, one fault family:** Keep each `Loop: behavior` ticket to **one** independently verifiable behavior. When `spec.md` triggers `docs/agents/testing-policy.md`, bound each behavior ticket to **1–2 `INV-*`/`F-*` rows** (invariant tests plus 3-axis review fixes multiply diff size ~3–4x and bloat context windows if behaviors are bundled).
- **Title split test:** Treat a ticket title joining independent behaviors with `"and"` or a list (e.g., *"intake limits, per-item expiry, and drop legacy flag"*, or *"property-test suite and docs sync"*) as a split trigger unless the pieces cannot compile or be verified apart. Keep multi-invariant property-test suites separate from tracked documentation syncs.
- **Vertical slices over horizontal schema foundations:** Introduce each DB column, storage guard, config field, or persistence method in the first vertical slice that exercises and verifies it, rather than pre-landing unused schema fields with transitional placeholders for later tickets. (Pure `Loop: structure` tickets remain dedicated to test seams and behavior-preserving moves.)
- **Keep diffs reviewable:** Target one major module seam or state-machine slice per ticket so implementation and the 400-word multi-axis review stay sharp. Split multi-fault stateful subsystems along verifiable milestones (for example, happy-path gate first, crash recovery or cross-day reconciliation next).

**PR-wave grouping rules (multi-PR epics):**

- **Default to PR waves when a feature exceeds one focused PR:** Keep planning and invariants in one `.scratch/<feature-slug>/spec.md`, and group `implementation` tickets into small PR waves recorded in `.scratch/<feature-slug>/waves.md` (see `docs/agents/issue-tracker.md`). Omit `waves.md` and `**Wave:**` only when the entire feature fits inside a single PR wave.
- **Wave mode (`sequential` vs `sub-pr`):** Default to `sequential` (each wave leaves the primary branch valid and merges directly to it, recycling `feat/<feature-slug>`). Choose `sub-pr` (`feat/<feature-slug>-w<N>` → `feat/<feature-slug>`, then one final PR `feat/<feature-slug>` → primary) only when partial merges to the primary branch make no sense.
- **Wave budget:** Target **1–3 `implementation` tickets** and **≤ ~1,500 hand-written LOC** per PR wave (excluding generated files such as lockfiles/OpenAPI specs and pure mechanical moves/deletions).
- **Single-surface PR title test:** Give each wave a Conventional Commits PR title (`feat(...)`, `fix(...)`, `refactor(...)`, `docs(...)`). Treat a wave title chaining unrelated subsystems with `"and"` or a comma list as a split trigger.
- **Isolate `Loop: structure` and bulk deletions:** Put pure structural refactors, test-seam extractions, and bulk deletions/renames in a standalone PR wave ahead of `Loop: behavior` waves (narrow exception: a trivial `< ~100 LOC` tweak tightly coupled to one small behavior ticket).
- **Separate heavy property-test / oracle suites:** Put dedicated multi-invariant stateful property-test / oracle tickets (and large doc/deploy syncs) in a follow-up testing PR wave whenever bundling would push a behavior wave over budget. Production bugs discovered in a testing-only wave are fixed in a separate `fix(...)` PR first—never mixed into the testing PR.
- **Forward wave DAG only:** No `implementation` ticket in Wave *k* may be `Blocked by` an `implementation` ticket in Wave *m* with `m > k`. Non-implementation tickets (`research`, `grilling`, `prototype`, `task`) omit `**Wave:**` and stay unblocked across wave pauses.

For a brand-new scaffold where the very first ticket introduces or precedes the repo's verification entry, identify which ticket creates `scripts/verify.sh`; only a user-approved pre-entry ticket carries `**Test exception:** no-test-entry`.

**Wide refactors** (mechanical cross-codebase renames/retypes that cannot land green in one vertical slice): sequence as **expand -> migrate in batches -> contract**, each batch a ticket blocked by expand, and contract blocked by all migrate batches.

**Blocking edges decide parallelism.** Two tickets with no edge between them will be dispatched in parallel by `dispatch-tickets` in separate worktrees. Include an edge for **only** these two reasons:

1. **Needs**: ticket B uses a module, public entry, fixture, characterization/watch-list baseline, convention, or decision produced by ticket A.
2. **Same code**: tickets A and B do not depend on each other logically, but will edit the same passage of code and would collide at rebase/merge. Inspect the spec's target areas and the codebase to compare every pair of unlinked implementation tickets, and order colliding pairs with an explicit edge. Keep `**Blocked by:**` strictly to clean `NN-slug` tokens (or `None`); put any rationale or external-branch notes in a separate `**Blocker notes:**` line so the dispatcher and linter never choke on narrative text.

Remove any edge added merely to keep numbering sequential.

### 4. Audit granularity in a fresh-context subagent

Before presenting the draft batch to the user, spin up one **fresh-context, read-only subagent** to pressure-test ticket and wave granularity against the actual codebase:

- **Model & dispatch:** Read `AGENTS.md` for the configured **code-review model and reasoning effort** (inherit the caller's default if unset). Launch a read-only, fresh-context subagent (`delegate_task` with `role: "review"` when a different provider/model/reasoning setting is configured, or a native read-only subagent when inheriting) and wait for its verdict.
- **Subagent brief:** Give it:
  - Read-only mandate: inspect repository files and report findings without editing files or spawning subagents.
  - Absolute paths to the main working tree (or integration worktree), `spec.md`, `map.md` (when present), and `docs/agents/testing-policy.md` (when present), plus the full drafted ticket batch, proposed `waves.md` table, and blocking edges.
  - Core question: *"Think from first principles whether the granularity of this ticket plan is appropriate. Make sure that every agent that claims the tickets won't bloat their context window and can stay focused."*
  - Grounded checks: inspect the actual target files and callers in the repo to weigh real read fan-out (production + test line counts), state-machine/caller coupling, `run-ticket` TDD + 3-axis review amplification, hidden schema/migration or shared-code traps, and over-fragmentation into non-verifiable slices.
  - Reply contract: start with `VERDICT: APPROVE` or `VERDICT: REVISE`. Under `VERDICT: REVISE`, list concrete ticket splits, merges, wave adjustments, or prerequisite research/edge fixes backed by exact file paths, separately from genuine granularity trade-offs for the user.
- **Adjust on the verdict:**
  - On `VERDICT: APPROVE`, proceed to Step 5.
  - On `VERDICT: REVISE`, verify each finding against the codebase and adjust ticket splits, merges, wave boundaries, and blocking edges — keeping flat sequential numbering (`01`, `02`, ... and Wave `1`, `2`, ...) — before Step 5. Surface any disputed findings or remaining trade-offs alongside a brief verdict summary in Step 5.

Done when the subagent's verdict has been acted on and every valid granularity adjustment is reflected in the draft presented in Step 5.

### 5. Confirm with the user

Present the proposed batch as a numbered list (plus the proposed `waves.md` mode and wave table when multiple PR waves are used, and a brief summary of Step 4's granularity verdict and adjustments) showing for each ticket:

- **Title**, **Type** (plus `Loop: structure | behavior` and `Wave: <N>` when `waves.md` is used)
- **Blocked by**: blocking ticket numbers/titles (noting when an edge exists solely for shared code, and which code)
- **Deliverable**: observable behavior, evidence, or decision produced
- **Invariants / faults** *(when `spec.md` defines `INV-*`/`F-*`)*: exact `INV-*` and `F-*` IDs cited

Explicitly flag any proposed ticket whose title combines multiple behaviors, cites `> 2` `F-*` rows, or spans `> 1` major state machine/subsystem, any unresolved granularity trade-offs from Step 4, **and** any proposed PR wave exceeding `3` implementation tickets, `~1,500` hand-written LOC, `> 1` major subsystem, or `> 2` `F-*` fault families so the user can approve keeping it combined or split it before publishing. Ask the user to verify wave mode, PR boundaries, ticket granularity, and blocking edges (especially shared-code ordering). Iterate until approved.

### 6. Publish under `tracker.lock`

Stage the approved ticket files (`<NN>-<slug>.md`, plus `waves.md` for multi-wave / `sub-pr` features and `spec.md`/`map.md` if new) in a temporary staging directory (allocating the next unused two-digit numbers without modifying existing tickets' numbers or claims), then publish atomically and lint in one command:

```powershell
pwsh -NoProfile -File scripts/_ticket.ps1 -Feature <feature-slug> -Action publish -FromDir <staging-dir>
```

`_ticket.ps1 -Action publish` acquires `tracker.lock`, refuses to overwrite existing tickets unless `-AllowOverwrite` is passed, normalizes every file to UTF-8 (no BOM) + LF via atomic replace, and runs `scripts/_lint-tickets.ps1` automatically.

<local-ticket-template>

# <NN>: <Ticket title>

**Type:** implementation | research | prototype | grilling | task

**Loop:** structure | behavior (include for `implementation` tickets only)

**Wave:** <N> (positive integer; include for `implementation` tickets when `waves.md` is present)

**What to build:** (for `implementation`: the observable behavior from the caller's perspective. For `research`/`prototype`/`grilling`/`task`, replace with **Question:** and **Evidence required:** naming the question, sources/experiment, and what counts as done.)

**Blocked by:** `<NN>-<slug>, ...` or `None`

**Blocker notes:** `<optional: why shared-code edges exist or any external branch dependency>`

**Design sources:** <relevant design doc/section and spec section, or map destination and linked evidence>

**Status:** ready-for-agent

- [ ] Acceptance criterion 1
- [ ] Acceptance criterion 2

## Comments

</local-ticket-template>

Avoid brittle line numbers or full code snippets inside tickets (exception: a concise prototype excerpt that encodes a settled state machine, schema, or type shape).

### 7. Lint the published tickets

After publishing, run `pwsh -NoProfile -File scripts/_lint-tickets.ps1 -Feature <feature-slug>` in the main working tree (if not already run via `_ticket.ps1 -Action publish`). It parses every ticket and `waves.md` (when present) with the same rules as the `dispatch-tickets` dispatcher and finishes in well under a second. Fix every reported **error** (unrecognized `**Blocked by:**` text with no ticket number, blocker numbers matching no ticket, cycles, duplicate numbers, malformed `Type`, heading/filename number mismatches, invalid `waves.md` mode/table, missing/unknown/merged `**Wave:**` references, or backward cross-wave blockers) by editing the offending files under `tracker.lock`, and re-run until it exits `0`. **Warnings** are informational (narrative `Blocked by:` pieces the dispatcher parses only by luck, missing `**Base branch:**` in `spec.md`, or findings on already-resolved tickets): prefer clean `NN` / `NN-slug.md` references in new tickets, but warnings must not block publishing.
