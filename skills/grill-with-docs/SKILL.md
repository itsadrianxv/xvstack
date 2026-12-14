---
name: grill-with-docs
description: "Single-session planning entry: interview relentlessly to sharpen a feature or design, update the repo glossary and ADRs inline, then chain into to-spec and to-tickets when ready."
disable-model-invocation: true
---

# Grill With Docs

Single-session planning entry for a well-scoped feature or design change (for foggy, multi-session work that needs research or intermediate decisions, use `wayfinder` instead).

1. Call the Skill tool twice, for `grilling` and `domain-modeling`.
2. Interview the user round by round until the design tree frontier is empty, keeping the repo's glossary (`docs/agents/domain.md`, e.g. `GLOSSARY.md` or `CONTEXT.md`) and `docs/adr/` updated inline as terms and hard-to-reverse decisions land.
3. If the discussion reveals open unknowns that require background research, throwaway prototypes, or multiple sessions, offer to switch to `wayfinder` and chart `.scratch/<feature-slug>/map.md`.
4. Once shared understanding is confirmed, ask whether to proceed straight into `to-spec` and `to-tickets` (calling both in this same context window so none of the reasoning is lost).
