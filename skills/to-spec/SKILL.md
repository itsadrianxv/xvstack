---
name: to-spec
description: "Synthesize the current planning conversation into .scratch/<feature-slug>/spec.md: no interview, just capture confirmed behavior, seams, and acceptance criteria."
argument-hint: "<feature-slug>"
disable-model-invocation: true
---

# To Spec

Synthesize confirmed decisions from the current conversation and codebase into `.scratch/<feature-slug>/spec.md` in the **Windows main working tree**. Do not interview the user; capture what is already agreed.

## Process

1. **Ground in the codebase and domain.** Explore the relevant integration branch worktree (if it exists) or main checkout to confirm current behavior. Use the repo's glossary vocabulary (check `docs/agents/domain.md`, e.g. `GLOSSARY.md` or `CONTEXT.md`) throughout and respect existing ADRs in `docs/adr/`. If `.scratch/<feature-slug>/map.md` exists, fold its confirmed *Decisions so far* into the spec.

2. **Sketch test seams and check testing policy triggers.** Identify the highest public seams where this feature will be verified (prefer existing seams; fewer is better — ideal: one). If `docs/agents/testing-policy.md` exists and the feature hits its Trigger scope (stateful lifecycles, persistence/recovery, concurrency, queues/backpressure, clocks/cutoffs, or venue/wire protocols), include compact one-line `## Invariant Register` (`INV-*`) and `## Adversarial Fault Matrix` (`F-*`) tables; otherwise omit both sections. Confirm seams (and any invariants) with the user before writing the file.

3. **Write `.scratch/<feature-slug>/spec.md`** (creating `.scratch/<feature-slug>/` if needed). Write only confirmed, verifiable behavior—leave unsettled unknowns in `map.md` or investigation tickets.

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

## Out of Scope

Explicitly excluded work for this feature.

## Further Notes

Any remaining constraints or cross-references.

</spec-template>
