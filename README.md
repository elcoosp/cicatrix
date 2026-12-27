# cicatrix

**The incremental computation engine for Blood.** Declare queries, memoize their scars, re-execute only
what changed.

```blood
/// Write a spec'd query: pure function of its key and of what it reads through `db`.
fn spec() -> Spec { Spec { name: "tokens", version: 1, kind: .Derived, durability: .Low } }
fn compute(db: Db, key: Key) -> Value fails { Error } {
    let src: Value = db.get_by(source_id, key)?
    let mut out = ...
    Ok(Value.from_str(out))
}
```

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

v0.1, pre-release: every row R0–R13 is implemented and gated, and all 14 gates are green on `main`
(Blood v0.0.23, `blood check` clean).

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

Timing gates need the optimised build: `blood test -k 'gate G10' --release` (dev numbers are 3–8× slower
and will not pass).

Measured on an arm64 Mac mini (M4, 10 cores), release:

| Workload | Measured | Budget |
|---|---|---|
| B1 warm hit | 256 ns/hit, 1 allocation (the returned `Value`) | ≤ 300 ns, ≤ 1 alloc |
| B2 cold 10k chain | 1.48 µs/query | ≤ 5 µs/query |
| B3 diamond edit | 1 execution, 1 cutoff | ≤ 8 executions, ≥ 1 cutoff |
| B4 100k graph, 1 edit | 100 executions (0.1 %), 99.9 % hits | ≤ 0.5 %, ≥ 99.5 % hits |
| B5 8 fibers vs 1 | 2.6–3.3× | ≥ 2.5× |
| B6 10k-entry restore | 218 ms, 0 executions | ≤ 300 ms, ≤ 1 % |
| B7 cycle at depth 100 | 168 µs | ≤ 300 µs |

Four ADRs in [docs/decisions/](docs/decisions/) record the budgets derived from measurements:
[001](docs/decisions/ADR-001-b1-hit-allocation-floor.md) (the one-allocation floor of `-> Value`),
[002](docs/decisions/ADR-002-b7-cycle-budget.md), [003](docs/decisions/ADR-003-b6-restore-budget.md),
[004](docs/decisions/ADR-004-b5-parallel-budget.md). B5 stays load-sensitive on a busy host.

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

- [ARCHITECTURE.md](ARCHITECTURE.md) — model, invariants, frozen API, algorithm, CIC1 format, SLOs.
- [ROADMAP.md](ROADMAP.md) — rows, lanes, gates, meta-gates, evidence format.
- [AGENTS.md](AGENTS.md) — the rules every lane follows.
