# Testing & Invariant Policy

Single source of truth for invariants, test layer selection, deterministic seams, and adversarial review in this repository. Skills (`to-spec`, `to-tickets`, `run-ticket`, `code-review`) point here instead of repeating these rules.

## Trigger scope

The invariant sections in `spec.md`, ID-linked ticket checks, and the 3rd Adversarial review axis fire **only** when a feature or diff touches any of these branches (customize examples for this repository):

1. **Stateful lifecycles** (entity state machines, workflow/review/publish transitions, background heartbeats or cooldowns)
2. **Persistence, migrations, or crash recovery** (schema migrations, atomic writes/publishing, immutable history, rollback/recovery)
3. **Concurrency or idempotency** (in-flight deduplication, worker polling/locks, concurrent merges or retries)
4. **Queues, quotas, budgets, or backpressure** (rate limits, bounded drains, quota accounting, pagination reuse)
5. **Clocks, cutoffs, timeouts, or schedules** (timezone cutoffs, rollovers, deadlines, cron/timer boundaries)
6. **Auth boundaries or external protocols** (principal/permission guards, external API/wire adapters, secret/error redaction)

Pure docs, config-only edits, or thin DTO/formatting features skip the invariant spec sections and the 3rd review axis (`+0` ceremony).

## Contract & mechanism ladder

Push every invariant as far left as the narrowest mechanism can express it:

1. **Types & domain models**: make illegal states unrepresentable; keep state and invariant-preserving transitions together.
2. **Checked boundary validators**: validate untrusted inputs, external responses, and persisted payloads strictly at system boundaries; trust validated models internally.
3. **Storage constraints & explicit migrations**: enforce uniqueness, immutability, foreign keys, and atomic transitions at the persistence layer.
4. **Fail-closed runtime guards**: reject ambiguous auth, quota exhaustion, or unsafe state transitions explicitly with sanitized errors.

## Testing ladder & projection rule

Start at the lowest layer that proves the guarantee; climb only when lower layers cannot cover the state space:

| Module shape | Default verification layer | Escalation (when triggered) |
| --- | --- | --- |
| Pure domain models, parsers, calendars, classifiers | Unit + parametrized boundary tests | Property / state-sequence tests over generated inputs |
| Stateful services & persistence | Public-seam unit + real disposable DB / storage integration tests | Crash / interleaving / duplicate-delivery tests |
| Workers, schedulers, loops | Steppable deterministic seams (injected clock + single-step tick) + integration tests | End-to-end or human-only live verification |
| External adapters & auth boundaries | Boundary transport doubles + malformed/partial payload & redaction tests | Explicit operator live probes (human-only) |

### Seam & assertion discipline

- **Offline deterministic gates**: automated verification never loads live secrets or calls live external vendors.
- **Steppable seams**: inject clocks, transports, and external clients rather than constructing them inside business logic; keep loops steppable so tests drive cutoffs, retries, and failures without `sleep()` races.
- **Observable assertions**: assert public return values, HTTP/RPC responses, persisted state, or sanitized errors. Avoid asserting private fields, internal call counts, or raw log strings (except when redaction is itself the contract).
- **Independent oracles**: pair small worked examples or reference calculations with implementation-independent invariants (e.g., conservation, idempotency, immutability).

## Spec & ticket templates (ID-only discipline)

### In `spec.md` (include only when Trigger scope fires)

Keep each row compact and atomic — one guarantee per `INV-*` row and one fault scenario per `F-*` row:

```markdown
## Invariant Register

| ID | Class | Guarantee | Enforced at |
| --- | --- | --- | --- |
| INV-01 | Safety | <what must never happen> | <type / migration / integration test> |

## Adversarial Fault Matrix

| ID | Fault Scenario | Required Observable Outcome |
| --- | --- | --- |
| F-01 | <crash / duplicate request / malformed reply / cutoff rollover> | <fail-closed / atomic rollback / idempotent reuse> |
```

Invariant classes: `Safety` (never do the bad thing), `Liveness` (never wedge), `Equivalence` (optimized path equals reference behavior), `Conservation` (counts/quotas/revisions reconcile).

### In `issues/<NN>-<slug>.md` (IDs only)

- Cite `INV-*` and `F-*` IDs from `spec.md` in 1–2 concise acceptance criteria without copying prose definitions or fault tables, e.g.:
  `- [ ] Preserves INV-01 and INV-02 under F-01 via integration test`
- When an invariant or fault scenario requires a steppable seam or clock injection that does not yet exist, create a prerequisite `Loop: structure` ticket before dependent `Loop: behavior` tickets.

## Adversarial & Invariant review checklist

Used by the trigger-activated 3rd parallel fresh-context sub-agent in `code-review` and `run-ticket`. Inspect the diff, commit log, ticket, and `spec.md` (`Invariant Register` / `Adversarial Fault Matrix` when present) for concrete counterexamples:

1. **Transaction & crash boundaries**: If the process crashes or raises mid-operation between writes or publish steps, can partial state commit, history mutate, or accounting leak/double-count?
2. **Idempotency & concurrent callers**: Under concurrent identical requests, duplicate polls, or retried jobs, can duplicates be created or state windows drift?
3. **Clocks, timezones & cutoffs**: Around daily/weekly cutoffs, rollovers, timeouts, or missing timestamps, can off-by-one boundary logic misclassify or include incomplete periods?
4. **Auth & isolation boundaries**: Can untrusted callers bypass guards, mutate restricted resources, leak secrets in errors/logs, or touch live/external systems unexpectedly?
5. **Malformed / partial external responses & schema drift**: If an external boundary returns truncated payloads, error bodies on HTTP 200, unexpected nulls, or out-of-sync schemas, does the system fail closed cleanly?
6. **Enforcement rung & test quality**: Are triggered `INV-*`/`F-*` guarantees proved through real public seams (and real persistence when storage/migrations are touched), with no `sleep()` races or tautological assertions?

Report every finding with exact file/line + concrete counterexample trace, classifying each as either a **concrete bug / missing `INV-*`/`F-*` check** or a **spec invariant ambiguity / behavioral trade-off**. Stay under 400 words.
