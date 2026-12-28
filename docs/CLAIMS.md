# Claims ledger

Every claim the README makes, and where it is proven.

| Claim | Evidence |
|---|---|
| No `unsafe`, no FFI | `rg -w unsafe` over `*.blood` returns 0 matches; no `extern` declarations in the tree |
| 27 gates, 311 tests, green | `blood test` over `gates/`; CI job `gates` in `.github/workflows/ci.yml`; per-gate table in [docs/STATUS.md](STATUS.md) |
| Warm hit 215 ns, one allocation, ≤ 400 ns budget | `bench/bench.blood` B1, `slo.toml b1_max_ns_per_hit`, evidence `evidence/G18.md`, ADR-001 / ADR-005 |
| 100k-node graph edit: 0.1 % executions, 99.9 % hits | `slo.toml` B4 budgets, `evidence/G10.md` |
| Restore of a 10k-entry store: 24 ms (budget ≤ 300 ms) | `evidence/G20.md` (packed `CICX` index), ADR-003 |
| 8 fibers ≥ 2.5× speedup | `slo.toml b5_min_speedup_milli`, ADR-004, `evidence/G17.md` |
| Cross-process store lock with stale reclaim | `gates/g22.blood`, ADR-006 |
| Per-call cancellation token | `gates/g21.blood`, `cicatrix.engine.Token` |
| Fuzz targets via coag v0.1.0 | `fuzz/`, `ledger/cicatrix.jsonl`, `gates/g25.blood`, evidence `evidence/G25.md` |
| Diagnostics through thrombin | `gates/g26.blood`, `evidence/G26.md` |
| No record above 64 MiB is ever decoded | `cicatrix.disk.MAX_RECORD_BYTES`, gate G16, [docs/threat-model.md](threat-model.md) §5 |
| Corrupt store records never become values | `gates/g6.blood`, `gates/g16.blood`, `gates/g12.blood` |

Claims are re-measured by the gates; the numbers above quote the last recorded evidence.
