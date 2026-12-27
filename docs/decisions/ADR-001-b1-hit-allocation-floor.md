# ADR-001 — B1 hit path allocates exactly one block: the returned `Value`

Status: accepted (lane `perf`, R13)

## Problem

`slo.toml` requires `b1_max_heap_allocs = 0`, and `gates/g10.blood` enforces it with
`@budget(max_heap_allocs: 0)` on the hit wrapper. The frozen query API is

```blood
pub fn cicatrix.engine.Snapshot.get<Q: Query>(snap: Snapshot, key: Key) -> cicatrix.core.Value
```

`cicatrix.core.Value` is `struct Value { pub bytes: Vec<u8> }` (owned heap buffer, no static-backed
constructor in `core/`). Returning a `Value` therefore necessarily allocates one heap block for
`bytes`; this was verified with the language's own allocator accounting: `Value.from_u64`, a `Vec`
clone, and any `Value` construction trap under `@budget(max_heap_allocs: 0)` even when no other
allocation happens. The engine cannot satisfy a zero-allocation `-> Value` signature without changing
`core/` (not this lane) or adding a borrowing accessor (would still not satisfy the frozen `get<Q>`).

R13's own row in `ROADMAP.md` states the same floor: "one allocation for the returned value is the
floor of the frozen `-> Value` signature".

## Change

- `slo.toml`: `b1_max_heap_allocs` 0 → 1.
- `gates/g10.blood`: the B1 wrapper budget `@budget(max_heap_allocs: 0)` → `1`, and the matching
  parse assertion for `b1_max_heap_allocs` 0 → 1.

The hit path itself allocates nothing besides the returned value: no `Entry` clone, no dependency
vector clone, no key material copy (`Key` is borrowed through the whole lookup), and the memoaries
are read under a shard lock with no allocation.

## Consumer

Gate G10 (B1) and gate G13 (perf lane re-run of B1). No public API changes.

## Consequences

- A regression that adds a second allocation to a hit now fails the gate (budget 1 is tight).
- The one-allocation floor is recorded as a contract change instead of a silenced threshold.
