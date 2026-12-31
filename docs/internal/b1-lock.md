# B1 hot path: shard lock and value copy (perf lane 5)

## What changed

- The cell index hash is word-at-a-time instead of a byte-at-a-time FNV loop:
  `query_tag` reads up to the first eight name bytes branch-free (no loop for the usual short
  query names), `hash_bytes` folds 8-byte chunks and `cell_hash_u64_tag` computes the same
  mixed hash in one multiply for an integer key. `get` and `get_u64` still address the same
  cell: `hash_bytes` over an 8-byte little-endian key equals `cell_hash_u64_tag`.
- `flat_index_lookup` loads the key/value slice views once and walks them directly instead of
  matching an `Option` from `get_view` on every probe.
- `top_cell` is split into a thin wrapper and `top_cell_d` that takes the single `ShardData`
  element mutably, so the 1 KiB shard payload is not indexed and bounds-checked repeatedly.
  The `RowOutcome` enum is gone: `top_cell_d` returns `TopCell` directly from the row match,
  removing the extra enum move/drop per hit, and refreshes the cached `(entry_id, entry_gen)`
  exactly when the old cache was stale.
- The returned value is copied with `copy_bytes` (`Vec.with_capacity(len)` + `push_bytes`)
  instead of `Vec.clone()`, which is one exactly-sized allocation (no growth realloc) and
  measured ~30% cheaper than the clone path while keeping the ADR-001 one-Value floor.
- The declaration check (`snap_def_kind`) stays on the early hit path: a snapshot taken before
  a query was declared must reject that query even after another snapshot indexed its row
  (G3 invariant). Deferring it to the miss path broke that gate and was reverted.

No public signature changed; no ADR is required. No new `unsafe`.

## Invariant tests

- `gates/g10.blood`: "gate G10: an undeclared query never resolves through the declared hit
  path" — declares and warms one query, then asks the same snapshot for an undeclared
  `QueryId` (same key bytes) and an undeclared `Query` type; both must fail `UnknownQuery`,
  and the declared query must still hit afterwards.
- Existing `gate G10: Snapshot.get_u64 and Snapshot.get address the same memo cells in both
  directions` covers the new cell hash agreement between byte and u64 keys.
- Existing `gate G10: Snapshot.get_u64 warm hit allocates only the returned Value`
  (`@budget(max_heap_allocs: 1)`) covers the `copy_bytes` exact-size single allocation; G10's
  alloc probe still reports `probe == 2`.
- Existing G3 "a snapshot taken before a query is declared rejects that query on the hit
  path" guards the declaration check.
- G19 (fibers/single-flight), G11, G21, G22, G25 stay green; no lock or eviction ordering
  changed.

## Verification

- `blood check`: `ok: check`.
- `blood test -k 'gate G1:'`: 26 passed.
- `blood test -k 'gate G3:'`: 27 passed.
- `blood test -k 'gate G11:'`: 12 passed; G15: 8 passed; G19: 15 passed; G21: 4 passed;
  G22: 8 passed; G25: 7 passed.
- `blood test -k 'gate G14:' --release`: 41 passed, 1 refused (VM-only fiber case).
- `blood test -k 'gate G10:'`: all structural tests passed, including the new undeclared
  test and the `@budget` warm-hit test; the B1 ns/hit assertion failed under host load
  (4812 ns/hit vs the 400 ns gate) and reported that failure is timing-only.
- Full `blood test`: shared-host timing gates fail; see the run log summary.

## Timing (ABBA interleaved, loaded host)

Host rule: absolute timings are not published; ratio only. 5 pairs of A,B,B,A against main
3886dc0 (`/tmp/b1probe_base` vs the branch probe), 2 × `b1_warm` per run, 1-minute load
recorded before/after every run (156.6–194.4).

| Side | 10 best-pass samples (ns/hit) | Median |
|---|---:|---:|
| base | 355, 528, 565, 597, 647, 649, 812, 1169, 1324, 1996 | 648 |
| new | 245, 308, 330, 330, 401, 440, 651, 912, 1093, 1310 | 421 |

Median ratio **0.65 (new/base)**; per-pair ratios 0.76, 0.79, 0.53, 0.62, 0.63 (median 0.63),
load 156.6–194.4.

## Remaining cost (release `sample` profile, share of `Snapshot.get_u64`, loaded host)

- Returned `Value` allocation + copy + drop: ~30–40% (ADR-001 floor; one allocation, retained).
- Shard mutex lock/unlock (`with_mutex`, `Shared.with<World>`): ~25%.
- `top_cell` row predicate and stamp comparisons: ~10–15%.
- `query_tag` over the query name: was ~19% before the unrolled short-name hash.
- Flat index probe: ~10%.
- Declaration lookup (`snap_def_kind` + `def_tab`): ~5%.

The lock is the largest avoidable-looking cost left, but the shard payload (`Vec`/`Map`
inside `ShardData`) can only be read under the mutex in safe Blood; a seqlock would need
unsafe shared reads, and hoisting shard handles into a snapshot would still leave the
per-hit mutex plus a 2048-handle refcount cost per snapshot, so it was not taken.

## Upstream gaps

- None new.
