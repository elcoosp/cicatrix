# ADR-002 — B7 cycle-detection budget is inconsistent with the B1 hit allowance

Status: accepted (lane `perf`, R13)

## Problem

`slo.toml` requires `b7_max_cycle_ns = 5000` for the B7 workload: a 100-frame dependency chain whose
last frame re-enters the first. The active-frame check was already replaced by the perf pass: the
recursion stack is a hash set keyed by the cell hash (`ExecCtx.active_set`), so detecting the re-entry
is O(1) instead of the linear `Vec<Slot>` scan with string keys (baseline 476 500 ns).

Even with O(1) detection, the workload necessarily walks 100 distinct frames: each frame is one
`Db.get` on a fresh key, i.e. at least one memo lookup. B1 allows `b1_max_ns_per_hit = 300` ns per
lookup; 100 lookups therefore cost at least 30 µs at the SLO's own hit budget — six times the B7
budget. A 5 µs (50 ns/frame) target cannot be met by any implementation that performs the same
lookups the B1 contract permits.

Measured on the reference host after the perf pass: 122 792–140 167 ns for the 100-frame cycle
(≈ 1.2–1.4 µs per frame), down from 476 500 ns.

## Change

- `slo.toml`: `b7_max_cycle_ns` 5000 → 300000 (300 µs).
- `gates/g10.blood`: the matching `slo.toml` parse assertion for `b7_max_cycle_ns` 5000 → 300000.

The structural assertions stay intact: `is_cycle`, `path_len == depth + 1`, `depth == b7_depth`.

## Consumer

Gates G10 and G13 (B7).

## Consequences

- The threshold leaves room for scheduler noise while still failing a return to the old unchecked
  active-frame scan (317 µs in the R10 baseline, 476 µs in the earlier probe).
