# B1 hot path: residual cost lane (perf lane 4)

## What changed

- `memo.Table` entry ids are stable across removals: a freed id is pushed to a free list and reused
  with a generation bump, instead of swap-removing the last entry into the hole. Additive
  `Table.entry_id_h(t, h, slot) -> Option<(id, gen)>` and `Table.peek_at(t, id, gen)`.
- `IndexRow` caches `(entry_id, entry_gen)`. `top_cell` revalidates that cache in O(1) with
  `peek_at` and falls back to the hash probe only when the generation changed (write path), then
  refreshes the row. A warm hit no longer probes the memo table's bucket array.
- `Snapshot` carries a flat open-addressed `def_tab` (`query_tag -> def index`) built once when the
  snapshot is created; `snap_def_kind` is O(1) instead of scanning `def_keys` per get.
- The cancellation flag check is folded into the same `Shared<World>` scope as the shard lookup in
  the top-hit paths, removing one shared-handle round trip per hit. `top_cell_live` compares the
  stamp fields directly instead of through the derived `Ord` method.

No public signature changed; no ADR is required. No new `unsafe`.

## Invariant tests

- `gates/g1.blood`: "gate G1: Table cached id follows reuse by generation" — takes an entry, puts
  a new one that reuses the freed id, and asserts the old `(id, gen)` no longer resolves while the
  new `(id, gen)` does.
- `gates/g10.blood` existing "B1 u64 hits stay coherent across index re-sets and snapshot
  revisions" exercises the stale-cache fallback and refresh; its second-pass hit count test passed.
- The `@budget(max_heap_allocs: 1)` hit path test in G10 passed (ADR-001 floor preserved).

## Verification

- `blood check`: `ok: check`.
- `blood test -k 'gate G1:'`: 25 passed (24 existing + the new cache-generation test).
- Full `blood test --release` under host load 180–480: 309 executed, 298 passed, 11 failed, all
  timing-only under load (B1 521–758 ns/hit against the 400 ns gate, B6/G7 30 s timeouts). The VM
  gates were rerun with `--engine vm`: G14 passed (1 fiber case; 41 host cases refused under VM),
  G21 passed 4. G11 passed 12, G25 passed 7.

## Timing (ABBA interleaved, loaded host)

Host rule: absolute timings are not published; ratio only. 5 pairs of A,B,B,A, 50 M hits per run,
base = main 8faf925 probe, new = this branch probe; 1-minute load ranged 184–477 across the run.

| Side | Samples (median ns/hit) | Median |
|---|---:|---:|
| base | 503, 621, 864, 920, 987, 1227, 1323, 1535, 2700, 6120 | 1107 |
| new | 379, 404, 506, 538, 724, 776, 803, 883, 954, 1594 | 750 |

Median ratio **0.68** (new/base) at load 184–477.

## Remaining cost (release `sample` profile, share of `Snapshot.get_u64`)

- `Value` clone/allocation plus its drop: ~30 % (ADR-001 requires one allocation; retained).
- `top_cell` inline row lookup + predicate: ~30 % (flat index probe, row scan, `peek_at`).
- Shard mutex lock/unlock: ~8 %.
- `Snapshot.get_u64` spec/tag and drop plumbing: ~7 %.
- Table probe and `snap_def_kind` no longer appear on warm hits.

## Upstream gaps

- None new.
