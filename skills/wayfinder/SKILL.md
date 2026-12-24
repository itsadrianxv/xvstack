---
name: wayfinder
description: "Multi-session planning entry: chart foggy or large work in .scratch/<feature>/map.md, resolve decisions through grilling and investigation tickets, and hand off confirmed behavior via to-spec and to-tickets."
argument-hint: "[feature-slug or grilling-ticket-path]"
disable-model-invocation: true
---

# Wayfinder

Plan a large or foggy effort that spans multiple sessions. Chart the route in `.scratch/<feature-slug>/map.md` (in the Windows main working tree), publish decision and investigation tickets under `.scratch/<feature-slug>/issues/`, and keep refining until the route to the destination is clear.

Wayfinder orchestrates planning on its own: call `grilling` and `domain-modeling` internally during discussions, and read and follow `.agents/skills/to-spec/SKILL.md` and `.agents/skills/to-tickets/SKILL.md` when publishing confirmed behavior or new ticket batches. The user does not need to invoke four skills by hand.

## The Map

`.scratch/<feature-slug>/map.md` is a low-resolution **index** a fresh session can read in one sitting. Keep detailed evidence in tickets and link to them by title (never bare numbers).

```markdown
## Destination

<One or two lines stating what reaching the end of this effort looks like.>

## Notes

<Domain context, key design docs, constraints, and standing preferences.>

## Decisions so far

- [<Ticket title>](issues/<NN>-<slug>.md): <one-line gist of the decision and its consequence>

## Not yet specified

<In-scope fog too vague to turn into a sharp ticket yet; note what would narrow it.>

## Out of scope

<Matters explicitly excluded by the user and why; link any retired tickets by title.>
```

**Fog or ticket?** The test is whether you can state the question precisely *now*, not whether you can answer it now.

- **Ticket** when the question is sharp (even if blocked by another ticket).
- **Not yet specified** when you cannot phrase the question sharply yet. Promote items out of this section as soon as they become tickets.
- **Out of scope** when ruled beyond the destination. If an existing ticket turns out out of scope, close it (`closed` or `wontfix`), link it here with the reason, and never put it in *Decisions so far*.

## Spec & invariant review gate

Whenever `wayfinder` writes or updates `.scratch/<feature-slug>/spec.md` — or drafts/revises an `## Invariant Register` (`INV-*`) and `## Adversarial Fault Matrix` (`F-*`) — read and follow `.agents/skills/to-spec/SKILL.md` in full, including its **sequential invariant & fault-matrix review loop**:

1. After drafting or materially revising the invariant list and adversarial fault matrix, launch fresh-context review subagents **strictly one by one (at most 3 total)** using the reviewer brief and `code-review` model settings in `.agents/skills/to-spec/SKILL.md`.
2. On `VERDICT: APPROVE` from **Reviewer 1** (or **Reviewer 2**), stop immediately without launching another reviewer.
3. On `VERDICT: REVISE`, fix verified concrete defects and settle any reviewer-flagged behavioral trade-offs with the user via `grilling`, then launch the next fresh-context reviewer (**Reviewer 2**, then at most **Reviewer 3**).
4. Stop at **3 review subagents maximum**. If Reviewer 3 still reports problems, apply verified concrete fixes and present remaining findings to the user as open items for confirmation (reaching 3 reviewers is a cap, not approval).

Finish this gate before confirming/writing `spec.md` and before generating tickets via `.agents/skills/to-tickets/SKILL.md` that cite `INV-*`/`F-*` IDs.

## Mode 1: Chart a new map

When invoked with a loose idea or new feature slug:

1. **Name the destination.** Call `grilling` and `domain-modeling` to pin down the completion condition first (the destination fixes the scope).
2. **Explore breadth-first.** Grill across the whole space to surface open decisions, dependencies, and unknowns. Check the repo glossary (`docs/agents/domain.md`, e.g. `GLOSSARY.md` or `CONTEXT.md`), `docs/adr/`, and existing design docs.
   - If a single conversation clears all fog, tell the user no `map.md` is needed and continue directly with `.agents/skills/to-spec/SKILL.md` (including the *Spec & invariant review gate*) and `.agents/skills/to-tickets/SKILL.md`.
3. **Write `.scratch/<feature-slug>/map.md`** with the five sections above.
4. **Publish initial spec and tickets.**
   - If verifiable behavior is already confirmed, write `.scratch/<feature-slug>/spec.md` via `.agents/skills/to-spec/SKILL.md` (passing the *Spec & invariant review gate* when invariants and the adversarial fault matrix are drafted). A first round may deliver only `map.md` and investigation tickets.
   - Turn every sharp question, experiment, prototype, or ready implementation slice into approved tickets using `.agents/skills/to-tickets/SKILL.md` (allocated under `tracker.lock` across all five types: `implementation`, `research`, `prototype`, `grilling`, `task`), referencing reviewed `INV-*`/`F-*` IDs from `spec.md` when applicable.
   - Leave ticket execution (including parallel `research` tickets) to `dispatch-tickets`.

## Mode 2: Work through an existing map (or a dispatched `grilling` ticket)

When invoked with an existing `<feature-slug>` or a dispatched `grilling` ticket path:

1. **Load context.** Read `.scratch/<feature-slug>/map.md`, `spec.md` (if present), and new results from recently resolved tickets on demand.
   - If dispatched for a specific `grilling` ticket: claim that exact ticket under `tracker.lock` (`scripts/_with-lock.ps1 -Lock tracker`) first, read its opening question and linked evidence, and start there.
   - If user-initiated: follow the user's topic or propose the next decision whose prerequisite evidence has landed.
2. **Discuss decisions.** Call `grilling` and `domain-modeling`. Clearly separate observed facts (from `research`/`prototype` tickets) from choices that belong to the human. Update the repo glossary (`docs/agents/domain.md`, e.g. `GLOSSARY.md` or `CONTEXT.md`) and `docs/adr/` inline when terms or hard-to-reverse decisions crystallize.
3. **Update the map, spec, and tickets.**
   - Append settled decisions to *Decisions so far*, promote newly sharp fog out of *Not yet specified*, and record any newly excluded topics in *Out of scope*.
   - Update `spec.md` via `.agents/skills/to-spec/SKILL.md` for newly confirmed observable behavior (passing the *Spec & invariant review gate* whenever `INV-*`/`F-*` tables are drafted or materially revised).
   - Publish newly approved follow-up tickets via `.agents/skills/to-tickets/SKILL.md` (under `tracker.lock`).
4. **Close a dispatched `grilling` ticket safely.** Follow *Ending a grilling ticket* in `docs/agents/issue-tracker.md`:
   - If more evidence is needed, publish the `research`/`prototype`/`task` ticket(s) and, when a follow-up human decision is required, publish a **new `grilling` ticket** blocked by them.
   - Under `tracker.lock`, redirect any direct dependents of the current ticket that still need the final decision to the new `grilling` ticket (preserving unrelated blockers).
   - Save all successor tickets, rewired edges, and updated map/spec **before** marking the current `grilling` ticket `resolved` last.
5. **Report outcome.** Summarize decisions made, tickets published or unblocked, and whether the route is clear for execution or feature closure (the human decides when to close a feature and open its PR).
