# Status

Head of `main` at the time of writing: see the repo history. Blood toolchain: **0.0.29** (pinned in
`workspace.blood`). CI: [`.github/workflows/ci.yml`](../.github/workflows/ci.yml) — install Blood 0.0.29,
`blood pkg fetch`, lockfile guard, `blood check`, then the deterministic gates.

## Tests

**328 `test` blocks** in `gates/` (all titled `gate G<n>: …`), run with `blood test`:

| Gate | Tests | What |
|---|---:|---|
| G0 | 3 | workspace loads, facade constants, core fingerprints, u64 codec |
| G1 | 22 | core types, codecs, memo table, eviction order |
| G2 | 15 | dependency graph, cycle paths, validation predicates |
| G3 | 25 | fetch / validate / execute, early cutoff, error taxonomy |
| G4 | 14 | events, counters, explain, dot |
| G5 | 9 | shared snapshots, single flight, cancellation (VM + native) |
| G6 | 21 | CIC1 record codec, fail-closed decode, store, gc |
| G7 | 12 | durable runtime: restore, flush, eviction |
| G8 | 15 | event / stats / trace / DOT rendering |
| G9 | 18 | the `cicatrix` CLI, 7 subcommands, exit codes |
| G10 | 8 | benchmark SLOs B1–B7 (`--release`) |
| G11 | 12 | miniature compiler pipeline example |
| G12 | 11 | model oracle, determinism, record fuzzing |
| G13 | 6 | performance pass: B1, B4, B5, B6, B7 (`--release`) |
| G14 | 36 | adversarial invariants I1–I14, deep chains, cycles, eviction, restore |
| G15 | 8 | docs reconciled with `slo.toml`, ADR index, frozen API |
| G16 | 20 | disk hardening: record fuzzing, store invariants, gc determinism |
| G17 | 4 | timing stability: B1, B5, B7 best-pass re-runs (`--release`) |
| G18 | 4 | shard co-location: B1, B5, B6 medians + SharedSnapshot regression |
| G19 | 15 | concurrency stress (20 fibers, cancel, eviction), cyclic-DAG fuzzing |
| G20 | 5 | packed `CICX` restore index, B6 ≤ 150 ms (`--release`) |
| G21 | 4 | per-call cancellation token |
| G22 | 8 | cross-process store lock, stale reclaim |
| G24 | 5 | best-pass timing estimator |
| G25 | 7 | coag fuzz targets (equivalence, invalidation, stress) + ledger ratchet |
| G26 | 4 | thrombin diagnostics (`@derive(thrombin.Error)`, CLI renderer) |

(Gate files: G0–G22 and G24–G26 locally; G27 lives with the adapter in the `clot` repository, so the
badge counts 27 gates. G23 was a docs-sync row and has no gate file.)

Timing gates (G10, G13, G17, G18, G20, G24) are release-only and calibrated on the arm64 Mac mini
development host:

```sh
blood test -k 'gate G10' --release --timeout=900
```

## TLA+ model gate (TLA1)

`specs/cicatrix_engine.tla` models the memo fetch/validate/execute algorithm and pins invariants
I4/I5/I6/I13/I14. `tools/tla/gate.sh` runs the main config (must hold) and three mutant configs
(each must produce a counterexample); the last run wrote `gates/TLA1.json`:

```
tla gate: main               ok        10071 states generated, 1722 distinct
tla gate: mutant-skipvalidate violation 314 states generated, 112 distinct
tla gate: mutant-cutoff      violation 582 states generated, 199 distinct
tla gate: mutant-noflight    violation 36 states generated, 23 distinct
```

Run it with `tools/tla/gate.sh --json gates/TLA1.json` (sTLA+ v1.14.0, macOS arm64 binary pinned
by sha256 in `tools/tla/tlc.sh`). Details in [docs/tla-model.md](tla-model.md) and `inv.toml`.

## Known limits

- The event ring keeps only the last `event_capacity` events.
- No per-query allocation budget is accounted for inside the engine (the B1 `@budget` probe is the only
  allocation gate).
- Timing gates can fail on a saturated host (see `evidence/G24.md`). Measured on this device with the
  shared host at load average 43 on 10 cores, G24's B1 best-pass read **3158 ns/hit** against the
  400 ns budget (quiet host: 215 ns/hit) — a scheduling artefact, not an engine regression. Run the
  timing gates (`G10`, `G13`, `G17`, `G18`, `G20`, `G24`) with `--release --timeout=900` on an idle
  machine; the default `blood test` run exercises them in a debug build and times them out.

## Upstream gap blocking a load-immune timing gate

`std.perf` exposes only `now_ns()` (wall clock) — no process or thread CPU-time clock — so a timing
gate on a shared host measures scheduler contention as well as the engine. The gates take the best
pass of N (ADR-007) and stay green on an idle host; they cannot be made immune to a host at load 40
without a CPU clock upstream.

## Not yet done / downstream

- R27 (cicatrix consumed by clot) is delivered in `clot` v0.15.0 as `pkg/clot.cicatrix`.
- No git tags / releases cut yet (halyard proposes `v0.0.1` for the 13 packages).
