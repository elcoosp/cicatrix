# cicatrix vs salsa — head-to-head harness

The rust harness in [salsa/](salsa/) is the competitor's side only (the one place in this repo a
non-Blood file is legitimate). It is pinned to **salsa 0.29.0** in `Cargo.toml` and `Cargo.lock`
is committed so the versions can never drift. The cicatrix side is the recorded Blood release
numbers from [evidence/G24.md](../../evidence/G24.md) (and G10/G17/G18), re-measurable with
`blood test -k 'gate G10' --release --timeout=900`.

## Run

```sh
cd bench/compare/salsa
cargo run --release
```

The program prints the individual timed passes (one discarded warm-up plus 5 timed passes, wall
`std::time::Instant`, median reported) for:

- **B4-iso** — 1000 independent chains of 100 nodes (100 000 nodes); cold build, then edit
  `input[0]` to 777 and re-query all 1000 roots. Re-executions are counted from the salsa
  `salsa::Event` (`EventKind::WillExecute`) callback installed on `Storage::new`.
- **B1-iso** — 1000 derived entries, then 1 000 000 calls of the tracked query at the same
  revision, ns/hit.
- **B7-ish** — a tracked query that cycles (depth 100) with no cycle recovery function; salsa
  panics (`dependency graph cycle ...`) and the panic is caught and reported factually.

## How the salsa model maps to `bench/bench.blood`

- `#[salsa::input] struct Input { value: u64 }` is one chain input (1000 inputs), matching
  cicatrix's `b4_in` keys.
- `#[salsa::interned] struct NodeKey { input: Input, idx: u32 }` + `#[salsa::tracked] fn node(db,
  key: NodeKey<'db>) -> u64` is one graph node. `idx == 0` reads the input and returns
  `3*x+1`; otherwise it calls `node(idx-1) + idx`. The tracked function returns a `u64` by copy.
- B1 is `#[salsa::tracked] fn b1_query(db, input: Input) -> u64 { input.value(db) + 1 }`.

## Differences that make the comparison not strictly apples-to-apples

- **Query key.** salsa needs a `#[salsa::db]` database struct (`Storage<Self>`) and tracks
  queries by salsa structs; every `node(...)` call interns a `NodeKey` (a hash lookup) while
  cicatrix uses a raw `u64` `Key`. The intern cost is included in the salsa numbers.
- **B1 return type.** salsa returns a `Copy` `u64` (no allocation); cicatrix's `Snapshot.get`
  returns an owned `Value` and allocates exactly one block per hit (ADR-001).
- **Execution counts.** salsa counts `WillExecute` events; cicatrix reports
  `Runtime.stats().executions`. Both sides report 100 000 cold executions and 100 post-edit
  executions, so the structural answer matches.
- **Cycle handling.** salsa's default is a panic (it supports `cycle_fn` / `cycle_initial`
  fixpoint recovery, not an error return); cicatrix returns `Error.Cycle` with the path.
- **B4 cold build.** salsa times its cold build; cicatrix's `B4Outcome` has no cold-time field, so
  no recorded cicatrix cold-build number exists to compare.
- **Host load.** The salsa run was taken on a loaded shared host (load average ~50 on 10 cores,
  see [docs/internal/bench-vs-salsa.md](../../docs/internal/bench-vs-salsa.md)); the recorded cicatrix
  numbers are quiet-host. Salsa's numbers are therefore pessimistic, not optimistic.
