# B1 warm-hit fast path (perf lane 2)

## What changed

- Additive `Snapshot.get_u64<Q>(snap, v: u64)` fast path: same slot as `Key.from_u64(v)` without
  allocating the 8-byte key buffer.
- `Shard` payload moved behind a one-element `Vec<ShardData>` so `Shared.with_mutex` copies a
  24-byte handle instead of moving/zeroing the whole 1 KiB shard on every lock.
- Combined index-row + table peek (`top_cell`) removes the per-hit `Slot` clone; `IndexRow`
  carries its precomputed `slot_hash`.
- `memo.Table` uses a prehashed key (`TableKey { h, slot }`) and exposes additive
  `Table.peek_view_h` / `Table.slot_hash`; the hot lookup no longer rehashes the 32-byte key
  fingerprint.
- `Snapshot.get` / `get_u64` avoid cloning `QueryDef` on the hit path.
- B1 harness (`bench/bench.blood`) now times `Snapshot.get_u64`.

## Invariant test

`gates/g10.blood`:
- "gate G10: Snapshot.get_u64 and Snapshot.get address the same memo cells in both directions"
  builds 8 cells through one path and reads them through the other, asserting values, zero extra
  executions and 8 counted hits in each direction.
- "gate G10: Snapshot.get_u64 warm hit allocates only the returned Value"
  (`@budget(max_heap_allocs: 1)`, matching ADR-001).

## Verification

- `blood check`: `ok: check`.
- Full suite result and host load are recorded in the lane report; the timing claim is blocked by
  the shared-host load rule.

## Timing (BLOCKED — host loaded)

`uptime` at measurement attempts showed 1-minute load averages 35–65 (rule: publish a timing
number only when 1-minute load < 8). No before/after ns/hit number is claimed.

Rerun on an idle host:

```sh
cd /Users/adm/Documents/Repos/cicatrix
export PATH="$HOME/.blood/bin:$PATH"
export BLOOD_TOOLCHAIN=local
uptime   # require 1-minute load < 8
blood test -k 'gate G10' --release
:  # or: blood test -k 'gate G13' --release / 'gate G17' / 'gate G24'
```

The B1 line reports `B1 entries=1000 hits=1000000 nanos=... per_hit_best=...`, compare against
the baseline recorded in `docs/internal/bench-vs-salsa.md` (214 ns/hit median, 211 best).

## Upstream gaps

- None new. `Shared.with_mutex` still moves its payload; the shard-handle wrapper avoids the cost
  on the existing API without a stdlib change.
