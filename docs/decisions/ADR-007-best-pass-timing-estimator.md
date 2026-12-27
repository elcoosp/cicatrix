# ADR-007 — contention-proof timing estimator: best pass of N, not the median

Status: accepted (lane `timing2`, R24)

## Problem

The release timing gates assert latency/throughput budgets from `slo.toml` on the shared 10-core
arm64 development host. R17 stabilised the bench functions to one warm-up pass followed by the
median of `TIMING_RUNS = 5` timed passes. That estimator still fails whenever the host is busy:

- on an otherwise-green commit, `gates/g17.blood` and `gates/g18.blood` each passed 3 of 4 tests in
  one loaded run (while G10 8/8, G13 6/6 and G20 5/5 passed in the same run);
- `gates/g20.blood`'s restore test once hit the 30 s per-test default timeout under load average
  ≈ 14.

A median over five passes is still an average of the host state during the whole call: a single
contended pass moves it, and in a heavily loaded run most passes can be contended. The gate then
reports a regression that is not in the code.

## Observation

Host contention is monotone in the direction that matters for these budgets:

- for latency budgets (B1 ns/hit, B6 restore ns, B7 cycle ns), another runnable process can only
  **add** wall time — it cannot make the workload faster than its uncontended cost;
- for the parallel speedup budget (B5), contention can only **erode** the parallel gain (it
  consumes the cores the eight fibers need more than it slows the single serial fiber), so the
  best pass is the **maximum** speedup, not the minimum.

Therefore the minimum timed pass (latency) / maximum timed pass (speedup) is the unbiased estimator
of the uncontended cost, while the median remains a useful report statistic. The budget itself
(`slo.toml`) is unchanged: a genuinely slower implementation raises the best pass too.

## Change

- `bench/bench.blood` keeps one discarded warm-up pass and `TIMING_RUNS = 5` measured passes, and
  adds the best-pass fields alongside every existing field (existing names and semantics preserved):
  - `B1Outcome`: `nanos_best`, `per_hit_best` (minimum pass).
  - `B5Outcome`: `serial_nanos_best`, `parallel_nanos_best` (minimum pass) and
    `speedup_milli_best` (maximum per-pass speedup).
  - `B6Outcome`: `restore_nanos_best` (minimum pass); `restore_nanos` remains the median. B6 was a
    single timed restore; it now seeds the 10k-entry store once and runs one warm-up restore plus
    `TIMING_RUNS` timed restores (each open/warm/close cycle released by `Runtime.close`).
  - `B7Outcome`: `nanos_best` (minimum pass).
  - `cicatrix.bench.diagnostics()` reports the `*_best` values next to the median; `report()` and
    `Measurement.line` keep reporting the median.
- `gates/g10.blood`, `gates/g13.blood`, `gates/g17.blood`, `gates/g18.blood` and `gates/g20.blood`
  assert the best-pass estimator; G17/G18 keep their three-independent-calls intent (each call
  asserts its own best pass). The median stays in the outcome and evidence reports.
- `gates/g24.blood` re-runs B1, B5, B6 and B7 and asserts the best-pass estimator against
  `slo.toml`.
- No SLO number in `slo.toml` or ARCHITECTURE §12 changes.

## Timeout note

Blood 0.0.25 has no per-test timeout annotation in a test source file; the per-test limit is the
default 30 s (`BLOOD_TEST_TIMEOUT_MS`, overridable per invocation with `--timeout SEC` or
`--timeout TEST=SEC`). B6's multi-pass restore seeds once (the expensive part) and only times cheap
restores, so the heavy release tests stay well inside the default; the matrix commands also raise
`--timeout=900`.

## Consumer

`gates/g10.blood`, `gates/g13.blood`, `gates/g17.blood`, `gates/g18.blood`, `gates/g20.blood`,
`gates/g24.blood`, and `cicatrix.bench.diagnostics()`/`report()`. No frozen API signature changes.

## Consequences

- A slower engine still raises the minimum pass and fails the unchanged budget, while host load
  only ever produces slower passes, which are discarded by the best-pass estimator.
- The timing gates report both the best pass and the median, so a reviewer can see the spread.
