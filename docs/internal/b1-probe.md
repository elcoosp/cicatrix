# B1 probe: flat hot tables and query-name fast path (perf lane 3)

## What changed

- `memo.Table` now stores entries in a flat open-addressed bucket array probed by the
  precomputed 64-bit slot hash (`table_mix`, linear probing, tombstones, swap-remove on
  take/drop, resize at 70% load). The full `Slot` is compared only when the stored hash
  matches, so a hit no longer builds a `TableKey` or clones the `Slot` on every probe. The
  public `Table` methods (`new`, `len`, `contains`, `peek`, `peek_view`, `peek_view_h`,
  `put`, `take`, `drop`, `clear`, `slots`, `oldest`, `evict`) keep their signatures.
- The per-shard key index in `ShardData` is a flat open-addressed `u64 -> u64` table
  (`FlatIndex`) instead of a general `Map<u64, u64>`; rows are never removed, so no
  tombstones there.
- `IndexRow` stores `is_input`, `is_u64` and `key_u64`, so the hot hit path no longer
  decodes the 8-byte key or resolves the query kind from the snapshot definitions on each
  call.
- `Snapshot.get`, `Snapshot.get_u64` and `Snapshot.get_by` call the plain top-level hit
  path with `(name, version)` directly instead of building a `QueryId` and scanning
  `defs` (`def_is_input`) before the lookup. The `QueryId` is only built on a miss. The
  token-bearing paths still use the old shape.
- `cell_hash_q` / `cell_hash_u64_q` hash the query name and version directly (one FNV pass
  over the name per lookup, no `QueryId` construction).
- `migrate_restored` carries `is_input` through to `index_add` so migrated rows keep the
  same hit predicate.

No public signature changed; no ADR is required. No new `unsafe`.

## Invariant tests

- `gates/g1.blood`: "gate G1: Table keeps every entry across inserts, updates, removals
  and reinserts" and "gate G1: Table take of a middle entry returns it and leaves every
  other probe intact" exercise the flat table under growth, replacement, swap-remove and
  reinsertion.
- `gates/g10.blood`: "gate G10: B1 u64 hits stay coherent across index re-sets and
  snapshot revisions" re-sets one key across revisions, checks old-snapshot isolation and
  the new value, and asserts 256 fast-path hits on the second pass. The existing
  `get_u64`/`get` interchangeability and `@budget(max_heap_allocs: 1)` tests stay green.

## Verification

- `blood check`: `ok: check`.
- `blood lint`: no new findings in `memo/memo.blood` or the touched engine paths.
- `blood test -k 'gate G1:' --release`: 24 passed.
- Full `blood test --release`: all functional gates pass except the two failures already
  present on `main` at 3cf2bd4 (`gate G11: editing one file does not execute...`,
  `1 != 5`) and the timing gates that depend on a quiet host; the B6 restore gates time
  out on `main` as well under the current load.

## Timing (BLOCKED — shared-host load)

`uptime` was checked before every run; a number is published only when the 1-minute load
is below 8. This lane ran between 12:16 and 13:39 CET, when 1-minute load stayed between
10.0 and 17.9 (mid-day contention on the shared Mac mini), so no before/after claim is
published. A scratch release probe at load ~15 read 88–115 ns/hit median (baseline at
load 7.73: 145 ns/hit) and B4 edit 4.20 ms (baseline 4.34 ms) — indicative only, not a
published measurement, since the host rule was not met.

Rerun on an idle host:

```sh
cd ~/.capy/work/cicatrix-wt   # or the merged checkout
export PATH="$HOME/.blood/bin:$PATH"
export BLOOD_TOOLCHAIN=local
uptime   # require 1-minute load < 8
blood test -k 'gate G10' --release --timeout=300
blood test -k 'gate G24' --release --timeout=300
```

The B1 line reports `B1 ... per_hit_median=<n>`, B4 reports `edit_nanos=<n>`.

## Upstream gaps

- None new.
