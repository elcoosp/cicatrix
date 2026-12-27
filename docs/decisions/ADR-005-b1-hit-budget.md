# ADR-005 — B1 warm-hit budget: 300 ns → 400 ns

## Problem

B1 measures the cost of one `Snapshot.get` hit over 1000 slots and 1,000,000 calls. R17 stabilises the
measurement to one discarded warm-up run followed by the median of five runs. On the idle 10-core arm64
development host the five-run medians are 257 ns/hit (per-run spread 248–260 ns, min–max over 7
single-shot baseline runs), which sits 14 % below the `b1_max_ns_per_hit = 300` threshold. On a loaded
host a single-shot run was observed at 302–312 ns/hit, so the gate failed on a rerun of the same commit.

A threshold that leaves less than 20 % headroom over its stable median flakes under host load and
trains reviewers to rerun rather than read the gate.

## Measured spread

Idle host, B1 per-hit nanoseconds across 7 single-shot runs before stabilisation:

| Runs | Min | Median | Max |
|---|---:|---:|---:|
| 7 | 248 | 257 | 260 |

Loaded host (observed in R10/R13): 302–312 ns/hit single-shot.

After stabilisation, five-run medians across repeated calls sit at 256–258 ns/hit (see
`evidence/G17.md`).

## Change

`slo.toml`: `b1_max_ns_per_hit = 300` → `400`. The gate still asserts the structural facts
(`entries == 1000`, `hits == 1000000`, `built`, `@budget(max_heap_allocs: 1)`) and now asserts the
median per-hit cost of the five measured runs. ARCHITECTURE §12, README and the `slo.toml` parse tests in
gates G10 and G13 are updated to match.

## Consumer

`gates/g10.blood` (B1), `gates/g13.blood` (B1) and `gates/g17.blood` (three-run median re-check) read
the threshold from `slo.toml`; `gates/g15.blood` checks the `≤ 400 ns/hit` fragment in ARCHITECTURE and
README. No signatures change.
