---
name: to-spec
description: "Synthesize the current planning conversation into .scratch/<feature-slug>/spec.md: capture confirmed behavior, seams, sequentially reviewed invariants/fault matrices, and acceptance criteria."
argument-hint: "<feature-slug>"
disable-model-invocation: true
---

# To Spec

Synthesize confirmed decisions from the current conversation and codebase into `.scratch/<feature-slug>/spec.md` in the **Windows main working tree**. Do not interview the user; capture what is already agreed.

## Process

1. **Ground in the codebase and domain.** Explore the relevant integration branch worktree (if it exists) or main checkout to confirm current behavior. Use the repo's glossary vocabulary (check `docs/agents/domain.md`, e.g. `GLOSSARY.md` or `CONTEXT.md`) throughout and respect existing ADRs in `docs/adr/`. If `.scratch/<feature-slug>/map.md` exists, fold its confirmed *Decisions so far* into the spec.

2. **Sketch test seams and draft invariants & fault matrix (when triggered).** Identify the highest public seams where this feature will be verified (prefer existing seams; fewer is better — ideal: one). If `docs/agents/testing-policy.md` exists and the feature hits its Trigger scope (stateful lifecycles, persistence/recovery, concurrency, queues/backpressure, clocks/cutoffs, or venue/wire protocols), draft compact one-line `## Invariant Register` (`INV-*`) and `## Adversarial Fault Matrix` (`F-*`) tables; otherwise omit both sections and skip Step 3.

3. **Review the drafted Invariant Register and Adversarial Fault Matrix sequentially (at most 3 subagents).** Whenever Step 2 drafts or materially revises `## Invariant Register` and `## Adversarial Fault Matrix`, run fresh-context review subagents **strictly one by one** before confirming with the user or writing `spec.md`:
   - **Model & dispatch:** Read `AGENTS.md` for the configured **code-review model and reasoning effort** (inherit caller's default if unset). Launch each reviewer as a fresh-context, read-only subagent (`delegate_task` with `role: "review"` when a different provider/model/reasoning setting is configured, or native subagent when inheriting). Wait for each reviewer to finish before deciding whether to launch the next.
   - **Reviewer brief:** Give each fresh reviewer:
     - Read-only mandate: inspect files and report findings; do not edit files or spawn subagents.
     - Absolute path to the main working tree (or integration worktree), `docs/agents/testing-policy.md` (when present), `docs/agents/domain.md` glossary, and `docs/adr/`.
     - The full drafted spec context (Problem Statement, Solution, Observable Behaviors, Implementation Decisions, Testing Decisions/seams, Out of Scope, plus linked map/research/prototype paths if any) and the complete current `## Invariant Register` and `## Adversarial Fault Matrix`.
     - On rounds 2–3: a brief changelog of prior-round findings fixed, disputed (with evidence), or deferred as human decisions, while auditing the full tables with fresh eyes.
     - Audit criteria: (a) missing `INV-*` guarantees or `F-*` fault scenarios across every triggered branch; (b) claims contradicting actual codebase behavior, schemas, constraints, ADRs, or glossary terms; (c) enforcement placed too far right on the contract ladder, non-observable or tautological outcomes, missing public/steppable seams, or compound non-atomic rows; (d) contradictions across `INV-*`, `F-*`, decisions, and scope, or unconfirmed behavioral choices silently assumed instead of flagged for the human.
     - Reply contract: start with `VERDICT: APPROVE` or `VERDICT: REVISE`. Approve when no substantive defects or unresolved behavioral ambiguities remain. Under `VERDICT: REVISE`, list **Concrete defects** (`INV-*`/`F-*` ID or gap, codebase citation or counterexample, concise fix) separately from **Human decisions needed** (unsettled trade-offs). Under 400 words.
   - **Sequential loop (one by one, max 3):**
     1. Launch **Reviewer 1** and wait for its verdict.
     2. On `VERDICT: APPROVE`, stop immediately and proceed to Step 4 without launching another reviewer.
     3. On `VERDICT: REVISE`, verify each finding against the codebase and confirmed decisions: fix every valid concrete defect in the drafted tables (and affected seams/decisions), and record any genuine **Human decisions needed** or evidence-backed disputes without silently inventing unconfirmed policy. If the drafted tables changed and fewer than 3 reviewers have run, launch the next fresh-context reviewer (**Reviewer 2**, then at most **Reviewer 3**). If the tables did not change (only human decisions or disputed findings remain), stop the loop and present both sides to the user in Step 4 rather than re-running a reviewer on an unchanged draft.
     4. After **Reviewer 3** finishes, stop launching reviewers (hard cap: 3). Apply verified concrete fixes and present any remaining round-3 findings or open trade-offs to the user in Step 4 (hitting the 3-reviewer cap is not approval).

   Done when a reviewer returns `VERDICT: APPROVE`, or 3 sequential reviewers have completed (or the loop stopped solely on human decisions/disputes) with every remaining item ready for Step 4.

4. **Confirm with the user and write `.scratch/<feature-slug>/spec.md`.** Present the test seams, the reviewed `## Invariant Register` and `## Adversarial Fault Matrix` (when triggered), and a brief review summary (rounds run, verdict, key fixes, and any unresolved findings or human-decision trade-offs) for user confirmation. Once confirmed, write `.scratch/<feature-slug>/spec.md` (creating `.scratch/<feature-slug>/` if needed). Write only confirmed, verifiable behavior—leave unsettled unknowns in `map.md` or investigation tickets.

<spec-template>

**Base branch:** `<primary branch, or stacked feat/<parent-feature>>`
**Design repo baseline:** `<optional: path @ <commit-sha> when an external design repo is used>`

## Problem Statement

The problem from the user's or caller's perspective.

## Solution

The agreed solution from the caller's perspective.

## User Stories / Observable Behaviors

A comprehensive, numbered list of observable behaviors or user stories:

1. As an `<actor>`, I want `<capability>`, so that `<outcome>`.

## Implementation Decisions

Confirmed technical and architectural decisions:

- Modules built or modified and their public interfaces
- Schema changes, wire formats, or API contracts
- Key interactions and invariants
- Design sources (design document paths/sections and baseline commit if external or tracked)

Avoid brittle file paths or full code snippets. Exception: if a prototype settled a decision more precisely than prose can (state machine, schema, type shape), inline the decision-rich excerpt and note it came from a prototype.

## Testing Decisions

- Public seams to test through (observable behavior only, never internal details)
- Prior art in the codebase (similar test harnesses/fixtures)
- Legacy watch-list needs, if modifying existing behavior (handled by a prerequisite structure ticket)

<!-- When triggered per docs/agents/testing-policy.md, place the reviewed `## Invariant Register` and `## Adversarial Fault Matrix` tables here. -->

## Out of Scope

Explicitly excluded work for this feature.

## Further Notes

Any remaining constraints or cross-references.

</spec-template>
