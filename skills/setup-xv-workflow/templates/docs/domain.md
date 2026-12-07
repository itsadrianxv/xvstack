# Domain Docs

How engineering skills consume this repository's domain documentation.

## Where domain docs live

Single-context repository (default):

- `GLOSSARY.md` at the Windows main working tree root
- `docs/adr/` at the Windows main working tree root

Multi-context repository (only when `GLOSSARY-MAP.md` exists at the root):

- `GLOSSARY-MAP.md` pointing to per-context `GLOSSARY.md` files
- `docs/adr/` for system-wide decisions, plus per-context `docs/adr/` where configured

When working from a git worktree, reach local-only domain docs by absolute path in the Windows main working tree.

## Rules

- Read `GLOSSARY.md` (if present) and relevant ADRs before exploring or writing specs/tickets/tests.
- If these files do not exist yet, proceed silently; `/domain-modeling` creates them lazily when terms or hard-to-reverse decisions crystallize.
- Use the exact glossary vocabulary in specs, tickets, test names, and design discussions.
- If a proposal contradicts an existing ADR, flag it explicitly (`Contradicts ADR-NNNN, worth reopening because...`) rather than overriding silently.
