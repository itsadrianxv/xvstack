# Local Markdown tracker

All specs, maps, and tickets live as local UTF-8 Markdown files under `.scratch/<feature-slug>/` in the **Windows main working tree** (`git worktree list --porcelain`, first entry).

## Layout

- `.scratch/<feature-slug>/map.md`: multi-session planning index created by `$wayfinder` when needed.
- `.scratch/<feature-slug>/spec.md`: confirmed observable behavior, acceptance criteria, and optional `## Watch list`.
- `.scratch/<feature-slug>/issues/<NN>-<slug>.md`: one file per ticket, shared numbering across all types starting at `01`.

## Ticket fields

| Field | Meaning |
| --- | --- |
| `**Type:**` | `implementation`, `research`, `prototype`, `grilling`, or `task`. Missing defaults to `implementation`. |
| `**Loop:**` | `structure` or `behavior` (implementation tickets only). |
| `**Blocked by:**` | Blocking ticket numbers in this feature (across any types), or `None`. Every blocker must be `resolved` before claiming. |
| `**Design sources:**` | Design document paths and sections (or map destination and linked evidence). |
| `**Status:**` | `ready-for-agent` (open), `claimed` (active), `resolved` (done), or user-retired (`closed` / `wontfix`). |

## Locking and atomic writes

Protect concurrent reads/writes of tickets and `map.md` / `spec.md` with `scripts/_with-lock.ps1 -Lock tracker` (per-repo lock at `.scratch/.locks/tracker.lock`). Re-read inside the lock, allocate next numbers without reusing old ones, write UTF-8 via temp file + atomic replace, and preserve existing comments and claims.

## Execution and feedback

- Claim the exact ticket under `tracker.lock` before starting work and append session identity under `## Comments`. A session waiting on the human keeps its claim.
- Record concrete outcomes on completion:
  - `implementation`: integrated commit SHA (written by `_merge-ticket.ps1`) plus `ready to merge` summary.
  - `research`: primary-source citations or reproducible experiment observations.
  - `prototype`: throwaway branch / artifact path and observed results (including user reaction if needed).
  - `task`: observable outcome and resulting facts downstream tickets need.
- When a worker's result answers or narrows an open question in `map.md`, name the question, evidence, suggested map/spec wording, and remaining decision in the ticket and report, and invite the human to run a planning session.

## Ending a grilling ticket

A `grilling` ticket delivers one planning conversation with the human:

1. Record settled decisions and update `map.md` / `spec.md` as agreed.
2. If more evidence is required, publish the `research` / `prototype` / `task` ticket(s). If another human decision will be needed afterwards, publish a **new `grilling` ticket** blocked by those evidence tickets.
3. Under `tracker.lock`, inspect direct dependents of the current grilling ticket and redirect those still needing the final decision to the new grilling ticket (preserving unrelated blockers).
4. Save successors, rewired edges, and planning artifacts first; set the current grilling ticket to `resolved` **last** so retries remain safe.

## Retiring an obsolete ticket

When the user marks a ticket `closed` or `wontfix`, preserve the reason and any successor link. It leaves the queue and releases its slot, but does **not** satisfy blocking edges (`resolved` only). Report direct dependents so the user can retire them, swap the blocker, or remove the edge.
