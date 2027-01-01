# Changelog

All notable changes to cicatrix. Versions follow the versions of the workspace packages; the
`0.1.0` line is the first public cut.

## [0.2.0] — 2027-01-01

Performance, correctness and proof work after 0.1.1.

### Performance (measured; salsa 0.29.0 head-to-head in docs/internal/bench-vs-salsa.md)

- B1 warm hit: 214 ns/hit → ~99 ns/hit quiet-host (ABBA: 0.65× then 0.896× of the previous commit
  on loaded hosts): flat open-addressed memo table with stable entry ids and generations, flat
  per-shard index, per-snapshot def table, \`get_u64\` integer-key fast path, word-at-a-time cell
  hash, direct top-cell walk, exact-size value copy. One owned \`Value\` per hit (ADR-001) unchanged.
- B4 edit pass on 100 000 nodes: 205 ms → ~4.8 ms, 100 re-executions (transitive-input bloom,
  ADR-008) — faster than salsa 0.29.0 (5.76 ms) in the same interleaved run.

### Fixed

- Release-mode stack overflow on 1000-deep chains: validation is an explicit heap worklist.
- A forged cyclic restored dep record no longer loops (depth cap → recompute), and a capped walk
  recomputes instead of failing.
- A stale cached entry that re-executes counts an execution, never a hit.
- \`Table.clear()\` no longer lets an \`(id, gen)\` handle cached before it resolve after it.
- Packaging: the \`cicatrix\` facade lives in \`facade/\` so external repos can depend on subpackages.

### Proof

- \`specs/cicatrix_engine.tla\` + \`tools/tla/gate.sh\` (gate TLA1): main config 10071 states, three
  mutants violate; \`inv.toml\` invariant registry.
- Toolchain moved to Blood 0.0.29; lint advices 166 → 158.

## [Unreleased]

### Changed

- Moved to **Blood 0.0.30**: toolchain pin, refreshed package lock, CI installs 0.0.30, docs and tests
  badge (333). No source change was needed; \`blood lint\` surfaces the same advice classes as 0.0.29
  (no new rule fired).

### Changed

- Moved to **Blood 0.0.29**: toolchain pin, refreshed package lock, CI installs 0.0.29, docs pins and the
  tests badge (328). `blood lint` on 0.0.29 raises advice only: 4 `bool_param_flag` and 2
  `too_many_params` in the engine's internal `fetch_cell` / `fetch_probe` / `lookup_entry_slot` /
  `val_cell_frame` helpers (same two rules coag saw), plus pre-existing `unmarked_copy` /
  `needless_clone` advice.

### Changed

- Moved to **Blood 0.0.28**: workspace toolchain pin, `Grant` entries now carry their `source`,
  coag bumped to **v0.2.7** (and the transitive `coag.cov` grant added), thrombin bumped to
  **v0.2.0**, G25's pin assertion updated, CI installs 0.0.28.

## [0.1.1] — 2026-12-28

### Fixed

- **Packaging under Blood 0.0.26**: an external repository can now depend on the cicatrix subpackages.
  The `cicatrix` facade package moved out of the workspace root into `facade/` (a fetched checkout
  resolves a sibling dependency to a subdirectory), and the root package (`cicatrix.root`) keeps only
  the CLI `entry` declaration. Verified from a throwaway consumer pinned to a commit: `blood pkg lock`
  resolves `cicatrix.disk`, `cicatrix.engine`, `cicatrix.core` and the facade, `blood check` is clean
  and a store round-trip test passes.

## [Unreleased]

### Changed

- Moved to **Blood 0.0.26**: workspace toolchain pin, every package manifest declares the packages it
  references (facade `cicatrix` where `VERSION`/`FORMAT` are read, `cicatrix.obs` in the bench, `coag.corpus`
  in the fuzz package), the gate package's dependencies moved from `test_deps` to `deps` because its
  helpers use them, the workspace `coag` pin bumped to **v0.1.1** (0.0.26 declares the missing `verify`
  dependency in `coag.cov`), the obsolete `coag.corpus`/`coag.report` grants dropped, and the workspace
  entry declared in the root manifest so `cicatrix.cli.main` may still `provide { std.sys.SystemFs, … }`.
- CI installs Blood 0.0.26; the halyard job uses the published prebuilt installer
  (`halyard-install.sh`) instead of building halyard from source.

## [0.1.0] — 2026-12-28

First release: the full engine described in [ARCHITECTURE.md](ARCHITECTURE.md), 27 gates green.

### Added

- **Core** (`cicatrix.core`): `Fingerprint` (BLAKE3), `Stamp`, `QueryId`, `Slot`, `Dep`,
  `Durability`, `Spec`, `Key`, `Value`, the `Error` taxonomy, and the `u64` codec.
- **Memo table** (`cicatrix.memo`): `Entry`, the `MemoTable` with eviction by
  (durability, changed_at, slot) order, and the red-green validation predicates.
- **Dependency graph** (`cicatrix.graph`): reverse edges, cycle detection with a path, top-down and
  bottom-up reachability.
- **Engine** (`cicatrix.engine`): `Runtime` (inputs, `declare`, `set`, `snapshot`, durable flush and
  restore, eviction), `Snapshot` and `SharedSnapshot` queries, per-call cancellation token,
  single-flight verification, early cutoff, and the event ring with counters.
- **Observability** (`cicatrix.obs`): `explain`, `stats`, `trace` and `dot` renderings, with a stable
  iteration order.
- **Disk** (`cicatrix.disk`): the CIC1 record codec (checksummed, format-versioned, fail-closed
  decode), the sharded directory store, the packed `CICX` restore index, gc, a cross-process store
  lock with stale reclaim, and a 64 MiB cap on any one record.
- **CLI** (`cicatrix`): `explain`, `stats`, `trace`, `dot`, `verify`, `gc`, `version`.
- **Benchmarks** (`bench`): B1 warm hit (215 ns/hit, 1 allocation), B2 chain, B3 diamond early cutoff,
  B4 100k-node edit (100 executions, 99.9 % hits), B5 parallel speedup (3.7×), B6 restore (24 ms),
  B7 cycle detection (69 µs) — budgets in `slo.toml`.
- **Fuzzing**: record/codec, invalidation-model, equivalence, stress and edge corpora through coag
  v0.1.0, ratcheted by `ledger/cicatrix.jsonl` (gate G25).
- **Diagnostics**: errors implement `@derive(thrombin.Error)` and render through thrombin (gate G26).
- **Adapter**: `pkg/clot.cicatrix` in the `clot` repository consumes the engine (R27).
- **Docs**: `README.md`, `docs/guide.md`, `docs/STATUS.md`, `docs/CLAIMS.md`,
  `docs/threat-model.md`, `SECURITY.md`, seven ADRs under `docs/decisions/`.

### Security

- Added `cicatrix.disk.MAX_RECORD_BYTES`: a record above 64 MiB is classified `.Corrupt` before any
  hash or parse (see [docs/threat-model.md](docs/threat-model.md) §5).
- Threat model and adversarial-corpus audit published.

[0.1.0]: https://github.com/elcoosp/cicatrix/releases/tag/v0.1.0
