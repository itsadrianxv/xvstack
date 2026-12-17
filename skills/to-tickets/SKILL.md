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

For a brand-new scaffold where the very first ticket introduces or precedes the repo's verification entry, identify which ticket creates `scripts/verify.sh`; only a user-approved pre-entry ticket carries `**Test exception:** no-test-entry`.

**Wide refactors** (mechanical cross-codebase renames/retypes that cannot land green in one vertical slice): sequence as **expand -> migrate in batches -> contract**, each batch a ticket blocked by expand, and contract blocked by all migrate batches.

**Blocking edges decide parallelism.** Two tickets with no edge between them will be dispatched in parallel by `dispatch-tickets` in separate worktrees. Include an edge for **only** these two reasons:

1. **Needs**: ticket B uses a module, public entry, fixture, characterization/watch-list baseline, convention, or decision produced by ticket A.
2. **Same code**: tickets A and B do not depend on each other logically, but will edit the same passage of code and would collide at rebase/merge. Inspect the spec's target areas and the codebase to compare every pair of unlinked implementation tickets, and order colliding pairs with an explicit edge. Keep `**Blocked by:**` strictly to clean `NN-slug` tokens (or `None`); put any rationale or external-branch notes in a separate `**Blocker notes:**` line so the dispatcher and linter never choke on narrative text.

Remove any edge added merely to keep numbering sequential.

### 4. Confirm with the user

Present the proposed batch as a numbered list showing for each ticket:

- **Title** and **Type** (plus `Loop: structure | behavior` for implementation)
- **Blocked by**: blocking ticket numbers/titles (noting when an edge exists solely for shared code, and which code)
- **Deliverable**: observable behavior, evidence, or decision produced

Ask the user to verify granularity, blocking edges (especially shared-code ordering), and whether anything should be merged or split. Iterate until approved.

### 5. Publish under `tracker.lock`

Acquire `tracker.lock` via `scripts/_with-lock.ps1 -Lock tracker`. Re-read `.scratch/<feature-slug>/issues/`, allocate the next unused two-digit numbers (`01`, `02`, ...) in dependency order without modifying existing tickets' numbers or claims, and write one file per approved ticket atomically (`<NN>-<slug>.md`).

<local-ticket-template>

# <NN>: <Ticket title>

**Type:** implementation | research | prototype | grilling | task

**Loop:** structure | behavior (include for `implementation` tickets only)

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

### 6. Lint the published tickets

After publishing, run `pwsh -NoProfile -File scripts/_lint-tickets.ps1 -Feature <feature-slug>` in the main working tree. It parses every ticket with the same rules as the `dispatch-tickets` dispatcher and finishes in well under a second. Fix every reported **error** (unrecognized `**Blocked by:**` text with no ticket number, blocker numbers matching no ticket, cycles, duplicate numbers, malformed `Type`, heading/filename number mismatches) by editing the offending tickets under `tracker.lock`, and re-run until it exits `0`. **Warnings** are informational (narrative `Blocked by:` pieces the dispatcher parses only by luck, or findings on already-resolved tickets): prefer clean `NN` / `NN-slug.md` references in new tickets, but warnings must not block publishing.
