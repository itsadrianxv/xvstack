---
name: code-review
description: "Review changes since a fixed point (commit, branch, tag, or merge-base) along two axes: Standards (documented repo standards + smell baseline) and Spec (faithfulness to the ticket/spec). Runs both reviews in parallel fresh-context sub-agents and reports them side by side."
---

# Code Review

Two-axis review of the diff between `HEAD` and a fixed point:

- **Standards**: does the code conform to this repo's documented coding standards and avoid code smells?
- **Spec**: does the code faithfully implement the originating ticket / spec?

Both axes run as **parallel sub-agents with fresh context windows** so neither axis pollutes the other, then this skill aggregates both reports side by side.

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

### 4. Spawn both sub-agents in parallel

Launch both fresh-context sub-agents together using the configured **code-review model and reasoning effort** (via `delegate_task` if a different provider/model/reasoning setting is configured in `AGENTS.md`, or native subagent when inheriting).

**Standards sub-agent prompt**:

- Full diff command (`git -C <main-worktree> diff <fixed-point>...<head-sha>`) and commit list. Always run read-only `git diff`/`log`/`show` from `<main-worktree>` (all worktrees share `.git/objects`), avoiding transient Windows ticket-worktree `Permission denied` errors.
- Absolute paths to the standards-source files found in step 3, plus the full **smell baseline** pasted inline.
- Brief: *"Report per file/hunk: (a) violations of documented standards citing file + rule (distinguish hard violations from judgement calls); (b) any baseline smell you spot, named and quoted (always judgement calls; repo standards override). Skip anything tooling enforces. Under 400 words."*

**Spec sub-agent prompt** (skipped if no spec/ticket exists):

- Full diff command (`git -C <main-worktree> diff <fixed-point>...<head-sha>`) and commit list.
- Absolute paths (or contents) of the ticket and `spec.md`.
- Brief: *"Report: (a) spec/ticket requirements missing or partial; (b) unrequested behavior (scope creep); (c) requirements that appear wrong. Quote the exact spec/ticket line for each finding. Under 400 words."*

### 5. Aggregate

Present the two reports verbatim (or lightly cleaned) under `## Standards` and `## Spec`. Do **not** merge or rerank findings across axes.

End with a one-line summary: total findings per axis and the worst issue within each axis (if any).
