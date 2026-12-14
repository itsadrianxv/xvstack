---
name: research
description: Investigate a question against high-trust primary sources and capture the findings as a Markdown file (or in a dispatched research ticket). Use when the user wants a topic researched, docs or API facts gathered, or reading legwork delegated to a background agent.
---

# Research

Spin up a **background agent** with a fresh context window to do the research so you keep working while it reads.

Check `AGENTS.md`'s model configuration table first: if the repository specifies a **research model, reasoning effort, or concurrency limit**, apply those settings when dispatching the research sub-agent (via `delegate_task` when a different provider/model/options are specified, respecting the max concurrency limit).

The researcher's job:

1. Investigate the question against **primary sources** (official docs, source code, specs, first-party APIs, or reproducible experiments), not secondary write-ups. Follow every claim back to the source that owns it.
2. **Persist incrementally (write as you go):**
   - Create the output skeleton file (or claim the ticket via `scripts/_ticket.ps1 -Action claim`) before deep-diving, and append cited findings after each major section so an interrupted or stalled child never loses its work.
3. Capture cited findings cleanly:
   - If dispatched for a `.scratch/<feature>/issues/<NN>-<slug>.md` research ticket: claim the ticket under `tracker.lock`, write the cited findings and verdict under `## Comments`, mark `Status: resolved` (via `scripts/_ticket.ps1 -Action resolve`), and note any suggested updates to `map.md`/`spec.md` in the final report.
   - Otherwise: write the findings to a single Markdown file where the repo keeps research notes (or a sensible scratch/docs path) and report its path.
