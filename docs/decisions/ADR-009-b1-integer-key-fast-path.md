# ADR-009 — B1 integer-key fast path and cheaper shard/table probes

## Problem

The B1 warm-hit path still cost ~214 ns/hit. A release `sample` profile of the hit path showed:

- `Key.from_u64` allocates an 8-byte `Vec` on every call in the harness.
- `std.sync.Shared.with_mutex` moves the whole 1 KiB `Shard` payload out of the mutex and zeroes
  the original before running the closure, then copies it back — three kilobytes of traffic per
  hit.
- `index_find` and `memo.Table.peek_view` both probe hashed maps; the table probe rehashes the
  32-byte key fingerprint through `Hash_for_Slot`, and the hit clones and drops a `Slot`
  (including its query-name string refcount) on the way out.
- `Snapshot.get` clones the matching `QueryDef` from the snapshot definition list before the
  fast-path lookup.

## Change

- Additive API: `Snapshot.get_u64<Q>(snap, v: u64)` (with internal `top_hit_plain_u64`,
  `cell_hash_u64`, `fnv_u64_le`). It treats `v` as the eight little-endian bytes of
  `Key.from_u64(v)`, computes the identical cell hash and key comparison without allocating the
  key buffer, and resolves the same indexed row/table entry as the `Key` path. The existing
  `Snapshot.get` signature and behaviour are unchanged.
- `Shard` now holds a one-element `Vec<ShardData>`; `with_mutex` moves a 24-byte handle instead of
  the full shard payload.
- `IndexRow` no longer duplicates the query name/version (it uses `slot.query`) and stores a
  precomputed `slot_hash`.
- `cicatrix.memo.Table` keys its private map on a `TableKey { h, slot }` with a manual
  `std.Hash` returning the precomputed `h`; it exposes additive
  `Table.slot_hash(slot)` and `Table.peek_view_h(t, h, slot)`. The hot lookup passes the
  index row's precomputed hash and no longer rehashes the 32-byte fingerprint.
- `Snapshot.get` / `Snapshot.get_u64` use `has_def` on the hit path and only clone a `QueryDef`
  on the slow path.

## Consumer

`cicatrix.engine` (`Snapshot.get`, `Snapshot.get_u64`, `top_hit*`, `top_cell`, shard/table
lookups) and `cicatrix.bench` B1 (`bench/bench.blood` now times `Snapshot.get_u64`). Gates G10 and
G13 keep the old `Snapshot.get` allocation-budget wrapper; G10 adds an interchangeability test
(old write → new hit and new write → old hit) and a `@budget(max_heap_allocs: 1)` wrapper for
`get_u64`.

## Consequences

- The B1 hit still allocates exactly one block: the returned `Value` (ADR-001 floor preserved;
  no second allocation on the hit path).
- Determinism, events, stats and traces are unchanged: the same slot is addressed by both entry
  points and the hit still bumps the same `hits` counter.
- `get_u64` is additive; `Snapshot.get` and all existing callers keep working unchanged.
