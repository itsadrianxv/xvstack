# Local Markdown tracker

All specs, maps, and tickets live as local UTF-8 Markdown files under `.scratch/<feature-slug>/` in the **Windows main working tree** (`git worktree list --porcelain`, first entry).

## Layout

- `.scratch/<feature-slug>/map.md`: multi-session planning index created by `$wayfinder` when needed.
- `.scratch/<feature-slug>/spec.md`: confirmed observable behavior, `**Base branch:**` (PR target branch, e.g. `main` or stacked `feat/<parent>`), optional `**Design repo baseline:**`, acceptance criteria, optional `## Watch list`, and trigger-activated `## Invariant Register` / `## Adversarial Fault Matrix` (when `docs/agents/testing-policy.md` exists).
- `.scratch/<feature-slug>/waves.md`: optional PR-wave manifest (`Mode` + ordered wave table) for multi-PR or `sub-pr` features. When absent, the feature defaults to a single `sequential` wave (`Wave: 1`).
- `.scratch/<feature-slug>/issues/<NN>-<slug>.md`: one file per ticket, shared numbering across all types starting at `01`.

## Ticket fields

| Field | Meaning |
| --- | --- |
| `**Type:**` | `implementation`, `research`, `prototype`, `grilling`, or `task`. Missing defaults to `implementation`. |
| `**Loop:**` | `structure` or `behavior` (implementation tickets only). |
| `**Wave:**` | Positive integer PR wave (`1`, `2`, ...) on `implementation` tickets when `waves.md` is present. Omit (defaults to `1`) for single-PR features. |
| `**Blocked by:**` | Clean blocking ticket tokens in this feature (`NN-slug`, across any types), or `None`. Every blocker must be `resolved` before claiming. Put rationale/external notes in `**Blocker notes:**`, never inside `**Blocked by:**`. |
| `**Design sources:**` | Design document paths and sections (or map destination and linked evidence). |
| `**Status:**` | `ready-for-agent` (open), `claimed` (active), `waiting-human` (paused on an offline human-only checkpoint such as SIM/E2E — releases dispatcher worker slot), `blocked-external` (paused on an external prerequisite), `resolved` (done), or user-retired (`closed` / `wontfix`). |

## PR waves

A single `.scratch/<feature-slug>/` epic may ship across multiple focused PRs instead of one monolithic PR. Runtime wave state is recorded explicitly in `waves.md` because squash-and-merge PRs do not preserve ticket commit ancestry on the base branch.

### `waves.md` format

```markdown
# PR Waves: <feature-slug>

**Mode:** sequential | sub-pr
**Branch prefix:** feat  <!-- optional; validated ^[a-z0-9-]+$, defaults to feat (e.g. perf) -->

| Wave | Title | Status | PR |
| --- | --- | --- | --- |
| 1 | refactor(core): extract steppable seams | open | - |
| 2 | feat(core): enforce ready gate and bounded drain | open | - |
```

- `**Mode:**` is either `sequential` (default) or `sub-pr`.
- `**Branch prefix:**` is optional (validated `^[a-z0-9-]+$`, defaulting to `feat`). When set (e.g. `perf`), wave integration branches use `<prefix>/<feature>` (or `<prefix>/<feature>-w<N>` in `sub-pr` mode) under `.worktrees/<prefix>/...`, and `Get-WaveVerifySlot` returns `branches/<prefix>/<feature>[-w<N>]` (while `_verify-worktree.sh` also resolves `features/<feature>[-w<N>]` from `waves.md`).
- `Status` is `open` or `merged`; `PR` is `-` until merged (`#<number>` recorded by `_merge-sync.ps1`, or `local` when closed without a remote).
- `_lint-tickets.ps1` rejects invalid modes, invalid branch prefixes, duplicate wave numbers, open `implementation` tickets pointing at missing or already-`merged` waves, and backward cross-wave dependencies (a Wave *k* implementation ticket `Blocked by` a Wave *m* implementation ticket with `m > k`).

### Mode A (`sequential`, default)

Use when each wave leaves the primary branch strictly valid and safe on its own:

1. Active wave branch is `<prefix>/<feature>` (`.worktrees/<prefix>/<feature>`, default `feat/<feature>`, cut from the primary branch).
2. `dispatch-next.ps1` wave-gates `implementation` tickets to the earliest `open` wave (`research`, `grilling`, `prototype`, and `task` tickets stay unblocked across wave pauses).
3. When all `implementation` tickets in Wave *N* are `resolved`, the finishing `$run-ticket` session (or the dispatcher via a `wave-N-pr` thread if no draft PR exists yet) runs `<verify-slot> clean` (`features/<feature>` for `feat/`, or `branches/<prefix>/<feature>` for custom prefixes), pushes `<prefix>/<feature>`, and opens a **draft PR** into the base branch automatically — without waiting for human confirmation — while the dispatcher pauses Wave *N+1*.
4. After human review and squash-merge of the Wave *N* PR, run:
   `pwsh -NoProfile -File scripts/_merge-sync.ps1 -Feature <feature> -Wave <N> -PullRequest <number>`
5. `_merge-sync.ps1` fast-forwards the primary branch, skips redundant `main clean` on unchanged intermediate waves (override with `-ForceMainVerify`; always runs `main clean` on the final wave or if the base moved concurrently), cleans up `<prefix>/<feature>`, marks Wave *N* `merged` in `waves.md`, and automatically recreates `.worktrees/<prefix>/<feature>` from updated primary if another `open` wave remains.

### Mode B (`sub-pr`)

Use only when partial merges to the primary branch do not make sense (an indivisible new pipeline or breaking cutover):

1. Keep one long-lived `<prefix>/<feature>` branch (`.worktrees/<prefix>/<feature>`, default `feat/<feature>`, cut from primary; push once to `origin` before opening Wave 1's sub-PR).
2. Waves execute sequentially on `<prefix>/<feature>-w<N>` (`.worktrees/<prefix>/<feature>-w<N>`, cut from `<prefix>/<feature>`). `_merge-ticket.ps1` and `$run-ticket` target `<prefix>/<feature>-w<N>` automatically from `waves.md` + `**Wave:**`.
3. When Wave *N* completes: run `<verify-slot> clean`, push `<prefix>/<feature>-w<N>`, open and squash-merge a sub-PR `<prefix>/<feature>-w<N>` → `<prefix>/<feature>`, then run:
   `pwsh -NoProfile -File scripts/_merge-sync.ps1 -Feature <feature> -Wave <N> -PullRequest <number>`
   This fast-forwards `.worktrees/<prefix>/<feature>`, cleans up `<prefix>/<feature>-w<N>`, marks Wave *N* `merged`, and creates `.worktrees/<prefix>/<feature>-w<N+1>` from `<prefix>/<feature>` if open waves remain.
4. Once all waves are `merged` into `<prefix>/<feature>`, run `<verify-slot> clean`, open and squash-merge the final PR `<prefix>/<feature>` → primary, and finish with `scripts/_merge-sync.ps1 -Feature <feature> -PullRequest <finalNumber>` (without `-Wave`).

### Local-only closure (`remote: none`)

When the repository has no git remote (no `_merge-sync.ps1`):

1. Complete all tickets in the active wave / feature and run cold verification (`<verify-slot> clean`) under the verification lock.
2. Do **not** push or run `gh pr` commands. Report verification results and wait for explicit human approval before locally merging `<prefix>/<feature>` into the primary branch, marking the wave `merged` (`PR: local`) in `waves.md` if applicable, and cleaning up the feature worktree, branch, and WSL mirror.

## Locking and atomic writes

Prefer `scripts/_ticket.ps1` (`claim`, `comment`, `tick-ac`, `ready`, `stop`, `wait-human`, `resolve`, `set-status`, `abandon`, `publish`, `rewire`; supports `-Message`, `-MessageFile`, or `-Stdin` piping) for standard ticket operations under `.scratch/.locks/tracker.lock` (UTF-8 no-BOM, LF, replaced atomically via `[IO.File]::Move($tmp, $dst, $true)`). For custom multi-file tracker edits, pipe a script into `scripts/_with-lock.ps1 -Lock tracker -Stdin` (or `-File <temp.ps1>`) — never nest multi-line quotes in `-CommandLine` and never use `[IO.File]::Replace($tmp, $dst, $null)`.

**No tombstones**: when correcting a spec, map, or ticket, update the text directly or append a dated comment under `## Comments`; never leave tombstone phrases ("stop point lifted") or strikethrough leftovers.

## Execution and feedback

- Claim the exact ticket under `tracker.lock` before starting work and append session identity under `## Comments`. A session waiting on an inline chat reply keeps its claim; if only an offline human step (e.g. SIM/E2E verification) remains, transition to `waiting-human` (`scripts/_ticket.ps1 -Action wait-human`) so the dispatcher frees the worker slot.
- Before marking `ready to merge`, tick every satisfied `- [ ]` Acceptance Criterion (`- [x]`). `_merge-ticket.ps1` rejects tickets with unchecked boxes unless `-AllowUncheckedAc` is passed.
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
