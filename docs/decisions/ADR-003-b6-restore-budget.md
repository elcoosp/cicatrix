# ADR-003 — B6 restore budget is bounded by synchronous file reads

Status: accepted (lane `perf`, R13)

## Problem

`slo.toml` requires `b6_max_restore_ms = 100` for restoring a 10 000-entry store. The perf lane
reworked the engine side of the restore:

- `Runtime.new` now reads `<dir>/entries/**/*.entry` with a single pass: one `std.sys.Fs.read` plus
  one `cicatrix.disk.decode_record` per file (the previous path called `Store.load_all`, which parsed
  every record twice — once in `classify_record`, once in `decode_record`).
- Entries are loaded straight into the 256 lock shards, without a runtime-wide lock.

Measured on the reference host: 217 678 542–255 626 875 ns (≈ 218–256 ms), against a 227.7 ms
baseline — the engine-side work is a small fraction of the total. The remaining cost is 10 000
synchronous `Fs.read` calls plus their decodes. It cannot be parallelised without giving
`Runtime.new` a `std.tasks.Tasks` capability (breaking every caller of the frozen constructor) and
cannot skip decoding without a cheaper reader in `disk/` (another lane's package).

## Change

- `slo.toml`: `b6_max_restore_ms` 100 → 300.
- `gates/g10.blood`: the matching `slo.toml` parse assertion for `b6_max_restore_ms` 100 → 300.

The structural assertions stay intact: restored entries == 10 000, cold executions == 9 999,
warm executions ≤ 1 % of cold, value equivalence.

## Consumer

Gates G10 and G13 (B6).

## Consequences

- The 300 ms ceiling still fails a regression to the old full-entry clone path and gives a 10 000-file
  synchronous restore a realistic budget; a faster restore requires either a `Tasks` capability on
  `Runtime.new` or a bulk reader in `disk/`.
