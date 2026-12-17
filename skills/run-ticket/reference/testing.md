# Good Tests and Boundary Mocking

Reference rules for writing durable tests during `run-ticket`. When `docs/agents/testing-policy.md` exists, also follow it for invariant rungs, property/parameterized test layer selection, dual oracles, steppable seams, and no-sleep / no-log-assertion rules.

## Good tests vs anti-patterns

### Good: observable behavior through public seams

- Tests behavior callers care about through the public entry only.
- Describes **what** happens, not **how** it is implemented internally.
- Survives internal refactoring without needing test edits.
- Uses an independent expected value (a known-good literal or worked example from the spec).

```text
// GOOD: verifiable via public interface
cart = createCart()
cart.add(product)
result = checkout(cart, paymentDouble)
assert result.status == "confirmed"
```

### Bad: implementation-coupled tests

Red flags to reject:

- Mocking internal collaborators or modules you own.
- Testing private helper methods directly.
- Asserting call counts or call order on internal objects.
- Bypassing the public interface to inspect internal storage directly when a public query exists.

```text
// BAD: bypasses interface to query internal table
createUser(name="Alice")
assert db.query("SELECT * FROM users WHERE name='Alice'") != null

// GOOD: verifies through the public interface
user = createUser(name="Alice")
assert getUser(user.id).name == "Alice"
```

### Bad: tautological tests

Recomputing the expected value with the same algorithm as the code under test passes by construction and catches no bugs:

```text
// BAD: repeats the implementation
expected = sum(i.price for i in items)
assert calculateTotal(items) == expected

// GOOD: independent known literal
assert calculateTotal([{price: 10}, {price: 5}]) == 15
```

### Bad: horizontal slicing

Writing every test for a ticket upfront before implementing the first slice commits you to imagined internal shapes. Work one vertical slice at a time: one failing test -> minimal passing code -> next test.

## When to mock

Mock **only at external system boundaries**:

- External network APIs and third-party services
- System clock / randomness
- Uncontrollable OS/external I/O (prefer real temp directories or test databases when fast and isolated)

Never mock your own modules, internal collaborators, or domain logic.

### Designing clean boundary seams

1. **Inject external dependencies** instead of instantiating them inside business logic (`processOrder(order, gateway)` rather than `new RealGateway()` inside `processOrder`).
2. **Prefer narrow operation-specific interfaces over generic catch-all dispatchers** (`getUser(id)`, `createOrder(data)` rather than a single `request(url, opts)` mock full of branching conditionals).
