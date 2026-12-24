# Feature tracker

All sessions read and update the same local Markdown files under `.scratch/<feature-slug>/` in the **Windows main working tree** (`git worktree list --porcelain`, first entry).

## Files

- `.scratch/<feature-slug>/map.md`: multi-session planning index (when `wayfinder` was used).
- `.scratch/<feature-slug>/spec.md`: confirmed behavior, acceptance criteria, and optional `## Watch list`.
- `.scratch/<feature-slug>/issues/<NN>-<slug>.md`: one file per ticket, shared numbering across all types starting at `01`.

## Ticket fields

| Field | Meaning |
| --- | --- |
| `**Type:**` | `implementation`, `research`, `prototype`, `grilling`, or `task`. Missing defaults to `implementation`. |
| `**Loop:**` | `structure` or `behavior` (implementation tickets only). |
| `**Wave:**` | Positive integer PR wave (`1`, `2`, ...) on `implementation` tickets when `waves.md` is present. Omit (defaults to `1`) for single-PR features. |
| `**Blocked by:**` | Blocking ticket numbers in this feature, or `None`. Every blocker must be `resolved` before claiming. |
| `**Design sources:**` | Design document paths and sections (or map destination/evidence). If absent, proceed from `spec.md` + ticket and note the omission in comments. |
| `**Status:**` | `ready-for-agent` (open), `claimed` (in progress), `waiting-human` (paused on an offline human-only checkpoint such as SIM/E2E — releases dispatcher worker slot), `blocked-external` (paused on an external prerequisite), `resolved` (completed), or user-retired (`closed` / `wontfix`). |

## Atomic updates under tracker.lock

Prefer `scripts/_ticket.ps1` for standard ticket transitions (`claim`, `comment`, `tick-ac`, `ready`, `stop`, `wait-human`, `resolve`, `set-status`, `abandon`, `publish`, `rewire`; supports `-Message`, `-MessageFile`, or `-Stdin` piping; normalizes UTF-8 no-BOM + LF and replaces atomically via `[IO.File]::Move($tmp, $dst, $true)`). Exit codes: `10` already claimed, `11` wrong status, `12` unresolved blocker, `13` overwrite refused on publish, `14` lint failed after publish.

For any custom write to a ticket or `spec.md`'s watch list:

1. Pipe a script into `scripts/_with-lock.ps1 -Lock tracker -Stdin` (or `-File <temp.ps1>`; never nest multi-line quotes in `-CommandLine`).
2. Re-read the target file inside the lock to avoid clobbering concurrent sessions.
3. Update only your own ticket (or your own confirmed watch-list row), preserving other comments and edits.
4. Write UTF-8 (no BOM) + LF via temp file + `[IO.File]::Move($tmp, $dst, $true)` (never `[IO.File]::Replace($tmp, $dst, $null)`).
5. **No tombstones**: replace superseded prose directly or append a dated comment under `## Comments`; never leave tombstone notes like "stop point lifted" or strikethrough leftovers.

| Event | Status and comment |
| --- | --- |
| Claim | Set `claimed`. Append `- <YYYY-MM-DD> claimed. Branch <feature>/<NN>-<slug>. Worktree <abs-path>.` |
| Design check (unrelated change) | Keep `claimed`. Append `- <YYYY-MM-DD> design sources checked up to <hash>. Changed outside this ticket's scope.` |
| Stop / Interrupted | Keep `claimed`. Append `- <YYYY-MM-DD> stopped. Loop/step: <step>. Uncommitted: <none or files>. Waiting: <decision>.` |
| Waiting on human-only step (e.g. SIM/E2E) | Set `waiting-human`. Append `- <YYYY-MM-DD> waiting-human. <what human step remains>.` Releases dispatcher slot without resolving blockers. |
| Ready to merge | Keep `claimed`. Tick every satisfied `- [ ]` Acceptance Criterion (`- [x]`). Append `- <YYYY-MM-DD> ready to merge. Commits: <hashes>. Changed: <summary>. Watch-list rewritten: <names or none>. Left for later tickets: <items or none>. Review: <outcome>.` |
| Integrated (written by `_merge-ticket.ps1`) | Sets `resolved` and appends `- <YYYY-MM-DD> done. Integrated <sha>.` |

`Left for later tickets` names modules, public entries, fixtures, test doubles, or conventions later tickets should reuse (`none` if nothing).

## Watch list

Only needed when modifying existing behavior that could regress unintentionally (typically legacy codebases). Planning assigns watch-list preparation to an explicit prerequisite structure ticket so dependent behavior tickets block on it.

Add this section to `.scratch/<feature-slug>/spec.md` once the baseline characterization tests pass:

```markdown
## Watch list

Design sources: <paths and sections>, repo <path>, read at commit <hash>
Full suite at baseline: <command, result, and duration>

| # | Public entry | Today's behavior | Watch-list test | Decided new behavior |
| --- | --- | --- | --- | --- |
| 1 | <module/entry> | <current behavior> | <file>::<test> | <empty until a stop decides> |
```

### Building the watch list

1. Find places the feature could alter unintentionally (shared checks, defaults, formulas, step ordering). One row per place.
2. Write one characterization test per row through a public entry, asserting today's observable behavior and side effects.
3. Run the characterization tests in the structure ticket's worktree. Every test must pass on unmodified source. If no public entry reaches a target, add the minimal test seam (or **Stop B** if cross-cutting); on baseline failure, follow [stop points](stop-points.md) (**Stop C** if unrecoverable).
4. Record `## Watch list` in `spec.md` and commit the watch-list tests via the structure ticket.

### Checking design sources

Before claiming and again before committing, if `## Watch list` (or `spec.md`) records a design-source baseline commit:

```powershell
git -C <design-repo> log <commit>..HEAD -- <design-files>
git -C <design-repo> diff -- <design-files>
```

An upstream change that directly contradicts this ticket's contract is **Stop A**. Adapt to non-contradictory updates, note unrelated changes in a one-line comment after claim, and continue.
