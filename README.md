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

v0.1, pre-release: the contract is frozen in [ARCHITECTURE.md](ARCHITECTURE.md), the work is split into
lanes and gates in [ROADMAP.md](ROADMAP.md), and the package tree in this repo compiles against Blood
v0.0.23 (`blood check`).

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
