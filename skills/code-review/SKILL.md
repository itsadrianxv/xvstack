---
name: code-review
description: "Review changes since a fixed point (commit, branch, tag, or merge-base) along Standards, Spec, and (when docs/agents/testing-policy.md exists and triggers on stateful/persistence/concurrency/queue/clock/protocol changes) Adversarial & Invariant axes in parallel fresh-context sub-agents."
---

# Code Review

Multi-axis review of the diff between `HEAD` and a fixed point:

- **Standards**: does the code conform to this repo's documented coding standards and avoid code smells?
- **Spec**: does the code faithfully implement the originating ticket / spec?
- **Adversarial** *(trigger-activated when `docs/agents/testing-policy.md` exists)*: when the diff touches stateful lifecycles, persistence/recovery, concurrency/atomics, queues/backpressure, clocks/cutoffs/timeouts, or venue/wire protocols, stress-test invariants and failure interleavings. Skip if `docs/agents/testing-policy.md` is absent or for pure docs, config-only, or thin schema diffs.

All active axes run as **parallel sub-agents with fresh context windows** so no axis pollutes another, then this skill aggregates all reports side by side.

## Process

### 1. Pin the fixed point

Resolve the fixed point (`<fixed-point>` such as `feat/<feature>`, `main`, a commit SHA, or `HEAD~N`; ask if omitted). Confirm `git rev-parse <fixed-point>` succeeds and `git diff <fixed-point>...HEAD` is non-empty. Capture `git log <fixed-point>..HEAD --oneline`.

### 2. Identify the spec source

Locate the originating spec/ticket in this order:

1. A ticket or spec path passed as an argument.
2. Local `.scratch/<feature>/issues/<NN>-<slug>.md` and `.scratch/<feature>/spec.md` in the Windows main working tree matching the current branch name.
3. Spec files under `docs/` or `specs/` matching the feature.
4. If nothing is found, ask the user where the spec is. If none exists, skip the **Spec** sub-agent and note `"no spec available"`.

### 3. Identify standards sources and review model

- Search the main working tree and repo root for every coding-standards source: `AGENTS.md` (its coding-standards section), `CLAUDE.md`, `CONSTITUTION.md`, `CODING_STANDARDS.md`, and `CONTRIBUTING.md` (include whichever exist).
- Read `AGENTS.md`'s model table for the configured **code-review model and reasoning effort** (if unset or `inherit`, use the caller's default model).

On top of documented repo standards, the Standards axis always carries the **Fowler smell baseline** below. Two rules bind it:

- **The repo overrides.** A documented repo standard always wins over a baseline smell.
- **Always a judgement call.** Baseline smells are heuristics ("possible Feature Envy"), never hard violations. Skip anything automated linters/formatters already enforce.

Baseline smells (*what it is* -> *how to fix*):

- **Mysterious Name**: name hides what the symbol does or holds -> rename it.
- **Duplicated Code**: same logic shape repeated across hunks/files -> extract and reuse.
- **Feature Envy**: method reaches into another object's data more than its own -> move it to that object.
- **Data Clumps**: same fields/params travel together repeatedly -> bundle into one type.
- **Primitive Obsession**: raw primitive/string standing in for a domain concept -> give it a small type.
- **Repeated Switches**: same `switch`/`if` dispatch on one type repeated -> replace with polymorphism or a shared map.
- **Shotgun Surgery**: one logical change scatters edits across many files -> gather what changes together into one module.
- **Divergent Change**: one module changes for several unrelated reasons -> split by reason to change.
- **Speculative Generality**: abstraction, params, or hooks not needed by the spec -> delete and inline.
- **Message Chains**: long `a.b().c().d()` caller navigation -> hide behind one method on the first object.
- **Middle Man**: wrapper that mostly delegates onward -> remove and call the target directly.
- **Refused Bequest**: subclass/implementer ignores most of what it inherits -> replace inheritance with composition.

### 4. Spawn active sub-agents in parallel

If `docs/agents/testing-policy.md` exists, check the diff against its `Trigger scope` to determine whether the **Adversarial** axis fires. Launch all active fresh-context sub-agents together using the configured **code-review model and reasoning effort** (via `delegate_task` if a different provider/model/reasoning setting is configured in `AGENTS.md`, or native subagent when inheriting).

**Standards sub-agent prompt**:

- Full diff command (`git -C <main-worktree> diff <fixed-point>...<head-sha>`) and commit list. Always run read-only `git diff`/`log`/`show` from `<main-worktree>` (all worktrees share `.git/objects`), avoiding transient Windows ticket-worktree `Permission denied` errors.
- Absolute paths to the standards-source files found in step 3, plus the full **smell baseline** pasted inline.
- Brief: *"Report per file/hunk: (a) violations of documented standards citing file + rule (distinguish hard violations from judgement calls); (b) any baseline smell you spot, named and quoted (always judgement calls; repo standards override). Skip anything tooling enforces. Under 400 words."*

**Spec sub-agent prompt** (skipped if no spec/ticket exists):

- Full diff command (`git -C <main-worktree> diff <fixed-point>...<head-sha>`) and commit list.
- Absolute paths (or contents) of the ticket and `spec.md`.
- Brief: *"Report: (a) spec/ticket requirements missing or partial; (b) unrequested behavior (scope creep); (c) requirements that appear wrong. Quote the exact spec/ticket line for each finding. Under 400 words."*

**Adversarial sub-agent prompt** *(spawned only when `docs/agents/testing-policy.md` exists and its Trigger scope fires)*:

- Full diff command (`git -C <main-worktree> diff <fixed-point>...<head-sha>`) and commit list.
- Absolute path to `docs/agents/testing-policy.md`, plus the ticket and `spec.md` (when present).
- Brief: *"Apply the Adversarial & Invariant review checklist in `docs/agents/testing-policy.md`. Report concrete bugs or missing `INV-*`/`F-*` enforcement separately from spec invariant ambiguities or behavioral trade-offs, citing exact file/line and a concrete counterexample trace. Under 400 words."*

### 5. Aggregate

Present the active reports verbatim (or lightly cleaned) under `## Standards`, `## Spec`, and (when triggered) `## Adversarial` (otherwise note `"Adversarial: skipped (no testing-policy.md or outside Trigger scope)"`). Do **not** merge or rerank findings across axes.

End with a one-line summary: total findings per axis and the worst issue within each axis (if any).
