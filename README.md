# cicatrix

**The incremental computation engine for Blood.** Declare queries, memoize their scars, re-execute only
what changed.

## Quick start

A host registers inputs, declares derived queries with `impl cicatrix.engine.Query` (whose `compute` reads
dependencies through `db`), writes inputs with `Runtime.set`, and reads through a revision-pinned snapshot:

```blood
namespace host

/// A derived query: reads the `source` input and memoizes its byte length.
struct SourceLen {}

impl cicatrix.engine.Query for SourceLen {
    fn spec() -> cicatrix.core.Spec {
        cicatrix.core.Spec { name: "source_len", version: 1u32, kind: .Derived, durability: .Low }
    }

    fn compute(db: cicatrix.engine.Db, key: cicatrix.core.Key) -> cicatrix.core.Value fails { cicatrix.core.Error } {
        let src: cicatrix.core.Value = cicatrix.engine.Db.get_by(
            db,
            cicatrix.core.QueryId { name: "source", version: 1u32 },
            key,
        )?
        match cicatrix.core.Value.as_str(src) {
            .Some(s) => cicatrix.core.Value.from_u64(s.len()),
            .None => cicatrix.core.Value.from_u64(0u64),
        }
    }
}

priv fn close_snap(move snap: cicatrix.engine.Snapshot) {
    cicatrix.engine.Snapshot.close(move snap)
}

priv fn close_rt(move rt: cicatrix.engine.Runtime) needs { std.sys.Fs } {
    let _ = try { cicatrix.engine.Runtime.close(move rt)? } catch { e => { let _ = e; 0u64 } }
}

pub fn source_len_demo() -> u64 needs { std.sys.Fs } fails { cicatrix.core.Error } {
    let rt: cicatrix.engine.Runtime = cicatrix.engine.Runtime.new(cicatrix.engine.Options { event_capacity: 1024u64 })?
    defer close_rt(move rt)
    let source: cicatrix.core.QueryId = cicatrix.engine.Runtime.input(mut rt, cicatrix.core.Spec {
        name: "source", version: 1u32, kind: .Input, durability: .Low,
    })?
    let _ = cicatrix.engine.Runtime.declare<SourceLen>(mut rt)?
    let key: cicatrix.core.Key = cicatrix.core.Key.from_str("a.bf")
    let _ = cicatrix.engine.Runtime.set(mut rt, source, key.clone(), cicatrix.core.Value.from_str("fn alpha() {}"))?
    let snap: cicatrix.engine.Snapshot = cicatrix.engine.Runtime.snapshot(rt)?
    defer close_snap(move snap)
    let out: cicatrix.core.Value = cicatrix.engine.Snapshot.get<SourceLen>(snap, key)?
    cicatrix.core.Value.as_u64(out) ?? 0u64
}
```

The host package needs `Dep { name: "cicatrix.engine", caps: [.Fs] }` and the callers need
`needs { std.sys.Fs }`. The full walkthrough — query graph, snapshot loop, durable runtime, explain and
the CLI tour — is in [docs/guide.md](docs/guide.md).

`cicatrix` is what a compiler, a language server or a build system asks "is this result still good?".
It keeps, for every memoized value, the exact dependency edges that produced it:

- **Revision stamps** — every input write bumps `(epoch, seq)`; a snapshot is pinned to a revision.
- **Red-green validation** — a suspect entry re-checks only its dependencies, and reuses its value when none
  of them moved.
- **Early cutoff** — a recomputed value whose fingerprint is unchanged does not disturb its consumers.
- **Cycle detection** — a re-entered query returns `Error.Cycle` with the path that closes it.
- **Durable memos** — records land in a checksummed CIC1 store; restarts reload them unverified and
  revalidate.
- **Explainability** — events, counters, a provenance trace and a Graphviz dump of the dependency graph.

## Status

v0.1, pre-release: rows R0–R20 are implemented and gated, and gates G0–G20 are green
(Blood v0.0.23, `blood check` clean). R18's stretch target for B6 restore (≤ 150 ms) is met by the R20
packed restore index at 24.1 ms median; the contract budget (≤ 300 ms) is met.

| Gate | What | Tests |
|---|---|---:|
| G0 | workspace, facade, core fingerprints and the u64 codec | 3 |
| G1 | core types, codecs, memo table, eviction order | 22 |
| G2 | dependency graph, cycle paths, validation predicates | 15 |
| G3 | fetch / validate / execute, early cutoff, errors | 25 |
| G4 | events, counters, explain, dot | 14 |
| G5 | shared snapshots, single flight, cancellation (VM + native) | 9 |
| G6 | CIC1 record codec, fail-closed decode, store, gc | 21 |
| G7 | durable runtime: restore, flush, eviction | 12 |
| G8 | event / stats / trace / DOT rendering | 15 |
| G9 | the `cicatrix` CLI, 7 subcommands, exit codes | 18 |
| G10 | benchmarks B1–B7 against `slo.toml` (`--release`) | 8 |
| G11 | miniature compiler pipeline example | 12 |
| G12 | model oracle, determinism, record fuzzing | 11 |
| G13 | performance pass: B1, B4, B5, B6, B7 | 6 |
| G14 | adversarial edge cases: invariants I1–I14, 1k-deep chains, cycles, eviction, restore | 36 |
| G15 | documentation reconciled with `slo.toml`, ADR index, frozen API | 8 |
| G16 | disk hardening: record fuzzing, store invariants, gc determinism | 19 |
| G17 | timing stability: B1, B5, B7 median re-runs against `slo.toml` (`--release`) | 4 |
| G18 | shard co-location: B1, B5, B6 medians and the SharedSnapshot validation regression | 4 |
| G19 | concurrency stress (20 fibers, cancel, eviction) and cyclic-DAG fuzzing | 15 |
| G20 | packed restore index: B6 restore, missing/corrupt/stale index fallback, remove/gc consistency | 5 |

Timing gates need the optimised build: `blood test -k 'gate G10' --release` (dev numbers are 3–8× slower
and will not pass).

Measured on an arm64 Mac mini (M4, 10 cores), release:

| Workload | Measured | Budget |
|---|---|---|
| B1 warm hit (1000 slots, 1000000 calls) | 215 ns/hit median (after R18 shard co-location), 1 alloc | ≤ 400 ns/hit, ≤ 1 alloc |
| B2 cold build (10000 queries) | 1.48 µs/query | ≤ 50 ms, ≤ 5 µs/query |
| B3 diamond edit (8 levels, 511 nodes) | ≤ 8 executions, ≥ 1 cutoff (measured 1, 1) | ≤ 8 executions, ≥ 1 cutoff |
| B4 graph edit (1000 chains, 100000 nodes) | 100 executions (0.1 %), 99.9 % hits | ≤ 500 executions (≤ 0.5 %), ≥ 99.5 % hits |
| B5 parallel (8 fibers × 5000 chains) | 3.71× median (3.41–3.83× across runs) | ≥ 2.5× |
| B6 restore (10000 entries, 1000 roots) | 24.1 ms median (after R20 packed restore index), 0 executions | ≤ 300 ms, ≤ 1 % executions |
| B7 cycle (depth 100) | 69 µs median (67–71 µs) | ≤ 300 µs |

## ADR index

Budgets derived from measurement are recorded as ADRs in [docs/decisions/](docs/decisions/):

- [ADR-001](docs/decisions/ADR-001-b1-hit-allocation-floor.md) — B1 hit path allocates exactly one block:
  the returned `Value` (`b1_max_heap_allocs = 1`).
- [ADR-002](docs/decisions/ADR-002-b7-cycle-budget.md) — B7 cycle budget 5 µs → 300 µs
  (`b7_max_cycle_ns = 300000`).
- [ADR-003](docs/decisions/ADR-003-b6-restore-budget.md) — B6 restore budget 100 ms → 300 ms
  (`b6_max_restore_ms = 300`).
- [ADR-004](docs/decisions/ADR-004-b5-parallel-budget.md) — B5 parallel speedup 3.0× → 2.5×
  (`b5_min_speedup_milli = 2500`).
- [ADR-005](docs/decisions/ADR-005-b1-hit-budget.md) — B1 warm-hit budget 300 ns → 400 ns
  (`b1_max_ns_per_hit = 400`).

B1, B5 and B7 run one warm-up pass followed by the median of five timed passes; the gates assert the
median (with min/max exposed on the outcomes) and gate G17 re-checks three consecutive medians.

## Layout

| Package | Directory | What |
|---|---|---|
| `cicatrix.core` | `core/` | fingerprints, stamps, slots, deps, codecs, `Error` |
| `cicatrix.memo` | `memo/` | memo `Entry`, `Table`, eviction |
| `cicatrix.graph` | `graph/` | `Active` cycle stack, validation predicates |
| `cicatrix.engine` | `engine/` | `Runtime`, `Snapshot`, `Db`, fetch/validate/execute |
| `cicatrix.disk` | `disk/` | CIC1 record codec and the durable `Store` |
| `cicatrix.obs` | `obs/` | events, stats, traces, DOT rendering |
| `cicatrix.cli` | `cli/` | the `cicatrix` binary |
| `cicatrix.bench` | `bench/` | workloads B1–B7 and SLO ledger |
| `cicatrix.examples` | `examples/` | mini compiler pipeline example |
| `cicatrix.gates` | `gates/` | one file per gate |

## Quick loop

```sh
export PATH="$HOME/.blood/bin:$PATH"
blood load .
blood test -k 'gate G0'
blood check && blood lint
```

## Docs

- [docs/guide.md](docs/guide.md) — how a host uses the engine end to end.
- [ARCHITECTURE.md](ARCHITECTURE.md) — model, invariants, frozen API, algorithm, CIC1 format, SLOs.
- [ROADMAP.md](ROADMAP.md) — rows, lanes, gates, meta-gates, evidence format.
- [AGENTS.md](AGENTS.md) — the rules every lane follows.
