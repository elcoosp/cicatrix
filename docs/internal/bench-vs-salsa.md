# BENCH — cicatrix vs salsa 0.29.0

Lane: `bench/compare/` (harness in [bench/compare/salsa/](../bench/compare/salsa/), README in
[bench/compare/README.md](../bench/compare/README.md)).
This is the competitor benchmark, not a timing gate: no engine, gate or `slo.toml` file was
changed.

## Hardware and versions

- Host: Mac mini 2 (`Mac-mini-2.local`), Apple M4 arm64, 10 logical CPUs, 32 GiB RAM,
  macOS 26.6.2 (build 25G83).
- Salsa side: `rustc 1.100.1 (20ddd0171 2026-11-25)`, `cargo 1.100.1`, **salsa 0.29.0**
  (pinned `salsa = "=0.29.0"` in `Cargo.toml`, `Cargo.lock` committed).
- cicatrix side: numbers recorded in [evidence/G24.md](G24.md) on the same class of host (Mac
  mini, arm64, 10 CPUs) with **Blood v0.0.25**, `--release`; they are quoted, not re-measured in
  this lane.

## Commands

Salsa side (run):

```sh
cd bench/compare/salsa
cargo run --release
```

cicatrix side (recorded in G24 — re-measurable on a quiet host):

```sh
export PATH="$HOME/.blood/bin:$PATH"
blood load .
blood test -k 'gate G10' --release --timeout=900   # and 'gate G17', 'gate G18', 'gate G24'
```

## Output tail — salsa run (verbatim)

Host load average during this run: **50.58 51.50 51.77** on 10 logical CPUs (uv/other agents).
That inflates every salsa number below; the minimum pass is shown for context.

```text
salsa benchmark harness (salsa 0.29.0, rustc-built release)
B4-iso: 1000 chains x 100 nodes = 100000 nodes; edit input[0]=777, re-query 1000 roots

B4-iso passes (salsa):
 pass          cold_ns        cold_ms  cold_exec          edit_ns        edit_ms  edit_exec
    1         11254375         11.254     100000          6934708          6.935        100
    2         15875791         15.876     100000          8127000          8.127        100
    3         10950958         10.951     100000          5689292          5.689        100
    4         63426750         63.427     100000         31689041         31.689        100
    5         80089209         80.089     100000         25682917         25.683        100
B4-iso median: cold=15.876 ms (100000 execs, min 10.951 ms), edit=8.127 ms (100 execs, min 5.689 ms), root 4954 -> 7282

B1-iso warm hits (salsa): 1000 entries, 1000000 calls/pass
  pass 1: 40134750 ns total, 40.1 ns/hit
  pass 2: 37130542 ns total, 37.1 ns/hit
  pass 3: 49081625 ns total, 49.1 ns/hit
  pass 4: 18573042 ns total, 18.6 ns/hit
  pass 5: 38498583 ns total, 38.5 ns/hit
  median: 38498583 ns total, 38.5 ns/hit (min 18.6 ns/hit)

B7-ish cycle (salsa, depth 100, no cycle recovery):
  panicked=true frames=102 message="dependency graph cycle when querying cycle_node(Id(0)), set cycle_fn/cycle_initial to fixpoint iterate." times_ns=[902208, 848875, 812000, 809625, 2100000] median=848875 ns
```

## Output tail — cicatrix (recorded in G24, quiet host, Blood 0.0.25 release)

```text
B1 entries=1000 hits=1000000 nanos=214027291 nanos_best=211588125 nanos_min=211588125 nanos_median=214027291 nanos_max=233833250 per_hit_ns=214 per_hit_best=211 per_hit_min=211 per_hit_median=214 per_hit_max=233 built=true
B4 nodes=100000 roots=1000 cold_executions=100000 edit_executions=100 edit_permille=1 nanos=205161875
B7 depth=100 is_cycle=true path_len=101 nanos=69959 nanos_best=65125 nanos_min=65125 nanos_median=69959 nanos_max=71125
```

`B4Outcome` carries no cold-build time field, so cicatrix has **no recorded cold-build number**
for the 100 000-node graph; only its 100 000 cold executions are recorded.

## The table (both directions)

| Axis | cicatrix 0.0.25 (recorded, quiet host) | salsa 0.29.0 (this run, loaded host) | Faster |
|---|---:|---:|---|
| B1 warm hit (1000 entries, 1M calls) | **214 ns/hit** median (211 best), 1 alloc/hit | **38.5 ns/hit** median (18.6 best), 0 alloc | salsa, ~5.6× on median |
| B4 cold build (100 000 nodes) | not recorded | **15.876 ms** median (10.951 min), 100 000 execs | — (no cicatrix number) |
| B4 edit pass (edit `input[0]=777`, re-query 1000 roots) | **205.16 ms**, 100 execs | **8.127 ms** median (5.689 min), 100 execs | salsa, ~25× on median |
| B7 cycle detection (depth 100) | **69 959 ns** median (65 125 best), returns `Error.Cycle` | **panics** (`dependency graph cycle …`, 848 875 ns median) | cicatrix |

Structural agreement on B4: both sides execute exactly 100 000 nodes cold and exactly 100 nodes
after the single input edit (the edited chain); the salsa harness checks its root value
4954 → 7282, and `bench/bench.blood` uses the same `3*x+1` / `+idx` formulas.

## Where we lose

Plainly: **salsa wins on warm-hit cost and on the edit pass.** Salsa has had about ten years of
optimisation (rust-analyzer's workload) and it shows:

- **B1 warm hits**: 38.5 ns/hit vs 214 ns/hit, even while the host was at load 50 (min pass
  18.6 ns/hit). Salsa's memo hit returns a `Copy` `u64`; cicatrix's `Snapshot.get` returns an
  owned `Value` and allocates one heap block per hit (ADR-001) — some of the gap is that, and
  some is the per-hit bookkeeping (`execs` map, query-id resolution) recorded in G10/G13.
- **B4 edit pass**: 8.1 ms vs 205 ms (~25×). Both re-execute the same 100 nodes out of 100 000;
  salsa's re-validation of the 99 900 unchanged nodes is far cheaper. This is the largest gap.
- **B4 cold build**: salsa builds all 100 000 nodes in ~16 ms (median under load); no cicatrix
  number is recorded for this exact shape, so no ratio is claimed.

## Where we win

- **Cycles**: cicatrix detects the cycle and returns `Error.Cycle` with the 101-node path
  (69 959 ns median recorded). salsa panics on an unrecovered cycle after 100 frames
  (`dependency graph cycle when querying cycle_node(Id(0)), set cycle_fn/cycle_initial to
  fixpoint iterate.`; 848 875 ns median in this run). salsa can recover from cycles with
  `cycle_fn`/`cycle_initial` (fixpoint iteration) but does not return an error value by default.

## Not apples-to-apples

- **API model.** salsa needs a `#[salsa::db]` database struct (`Storage<Self>`) and salsa
  structs as query keys; the harness uses `#[salsa::interned] NodeKey { input, idx }`, so every
  `node()` call pays an intern lookup. cicatrix keys are raw `u64` (`Key`). This makes salsa a
  little slower, not faster.
- **B1 return value.** salsa's tracked function is `#[salsa::tracked(returns(copy))] -> u64`;
  cicatrix's `Snapshot.get` returns an owned `Value`, one allocation per hit (ADR-001).
- **Execution counting.** salsa counts `EventKind::WillExecute` via the `salsa::Event`
  callback; cicatrix counts `Runtime.stats().executions`. Both report 100 000 cold / 100 edit.
- **salsa cycle support.** salsa supports cycle recovery (`cycle_fn`/`cycle_initial`) with
  fixpoint iteration; the harness deliberately uses the default (panic) configuration to match
  the B7 question, so that row records salsa's default, not its best cycle story.
- **Host load.** The salsa run happened while the shared machine was at load average ~50/10
  cores, so salsa's numbers are conservative (upper bounds); the cicatrix numbers were recorded
  on a quiet host. Re-running both on an idle machine would narrow, not reverse, the salsa wins
  and might change the cycle row's absolute time.
- **Cold build.** cicatrix B4 has no recorded cold-time field; only the execution count is
  recorded.

## Reproduction run (main, after merge)

Re-ran `cargo run --release` on `main` at 19:51 with the shared host at load average 61.70, 53.16,
52.12 (10 cores): the shape reproduces and the numbers move with load, exactly as the "Host load"
note above predicts — B4 edit median 45.990 ms (min 7.576 ms, still 100 re-executions of 100 000
nodes), B1 median 65.3 ns/hit (min 5.2 ns/hit), cycle panic reproduced. That is the honest reading:
on this machine salsa stays ahead on B1 and on the B4 edit pass, by a margin that depends on who
else is running, and the cycle row belongs to cicatrix either way.

## Perf lane re-measurement — blocked by shared-host load (2026-12-28)

The B4 O(1) unchanged-chain validation (`Entry.inputs_bloom`, ADR-008) and the B1 hot-path clone
cleanups landed, but the shared host never dropped below the crew rule's quiet-host threshold
(1-minute load average < 8). `uptime` samples during the window: `25.01 31.31 35.27`,
`31.14 34.91 40.83`, `35.89 35.24 38.62`, `108.61 92.07 73.02` (10 logical CPUs). Under those loads
the timing gates and the salsa harness are contention-dominated, so **no new timing number is
published here**; only the structural gates were checked (`gate G10: B4` 100 edit executions of
100 000 cold, `gate G14`/`G19` oracle and eviction/restore cases green).

Rerun the head-to-head on a quiet host (once `uptime` shows a 1-minute load < 8):

```sh
export PATH="$HOME/.blood/bin:$PATH"
export BLOOD_TOOLCHAIN=local
blood load .
blood test -k 'gate G10' --release --timeout=900
blood test -k 'gate G24' --release --timeout=900
cd bench/compare/salsa && cargo run --release
```

Record the load average, the exact command and the median of at least five interleaved runs before
updating the tables above.

## Measured after the two performance lanes (2026-12-29)

Host rule applied: a number is published only from a 1-minute load under 8, and the load is recorded.

**cicatrix** — clean worktree of `main` (2968e32: `get_u64` fast path, sharded probe, prehashed table
key, transitive-input bloom), release build, probe calling `cicatrix.bench.b1_warm` and `b4_edit`:

```
LOADS: 1-min load 7.73 before, 7.27 after
B1 entries=1000 hits=1000000 per_hit_median=145 per_hit_best=143 nanos_median=145136375
B4 nodes=100000 roots=1000 cold=100000 edit_executions=100 edit_nanos=4335833
```

- **B1 warm hit**: **145 ns/hit median, 143 ns best** (was 214 ns/hit median, 211 best before the
  lanes) — the integer-key fast path and the probe cuts bought ~1.5×.
- **B4 edit pass**: **4.34 ms** with 100 re-executions out of 100 000 nodes (was 205 ms) — the bloom
  shortcut made the 999 unchanged chains O(1), a ~47× gain.

**salsa 0.29.0** — same machine, `cargo run --release`, **load 13.9–14.5** (above the threshold, so
this row is indicative, not a published claim): B4 edit median 8.024 ms (min 6.874), B1 median
8.2 ns/hit (min 5.7), B7 cycle panic median 1.44 ms.

Reading, with the caveat that the salsa run was not on a quiet host: cicatrix is now ahead on the B4
edit pass (4.34 ms at load 7.7 vs salsa 8.02 ms at load 14 — a lower load flatters the faster time,
so the direction is right but the margin is not exact), and still behind on B1 warm hits (~145 ns vs
~8 ns) where the owned-`Value` return and the slot probe cost remain. The cycle row is unchanged:
`Error.Cycle` in ~70 µs vs a salsa panic.

## B1 probe lane (flat hot table) — blocked by shared-host load (2026-12-29)

The B1 probe lane (flat open-addressed `memo.Table`, flat per-shard key index, row-kind
and u64 key cached in `IndexRow`, `Snapshot.get*` reaching the top hit path without
building a `QueryId` or scanning `defs`) landed on branch `lane/b1probe`. The shared host
never showed a 1-minute load below 8 during the lane window (10.0–17.9 across 12:16–13:39
CET), so no new B1/B4 number is published here; see `docs/internal/b1-probe.md` for the
change, invariant tests and the rerun commands.

## ABBA interleaved comparison after lane/b1probe (main d9b7efd)

Crew rule: comparative runs are allowed under load when interleaved A,B,B,A with at least 5 pairs and
the load recorded. Load observed 9.39–9.78 during the whole run (raw log kept in the thread scratch,
`abba.log`). Each pass: salsa 0.29.0 harness (5 timed passes, median of them) and the cicatrix probe
(`b1_warm` / `b4_edit`, median of 8 passes). 5 pairs = 10 samples per side.

| Axis | cicatrix | salsa | winner |
|---|---:|---:|---|
| B1 warm hit (median ns/hit) | **99** (samples 93–115) | 6.1 (5.3–8.2) | salsa ~16× |
| B4 edit pass on 100 000 nodes (median ms) | **4.82** (3.99–8.38) | 5.76 (5.53–6.39) | cicatrix ~1.19× |

Both sides re-execute exactly 100 of 100 000 nodes on the B4 edit (verified in each pass).
B1 moved 145 → 99 ns/hit with the flat open-addressed table, the flat shard index and the
snapshot def cache; the remaining B1 cost is the slot probe and the owned `Value` return (ADR-001).

## ABBA after lane 4 (main b1076aa), heavily loaded host

Load 1-minute observed 64.05–69.34 for the whole run (5 pairs A,B,B,A; 10 samples per side).
Medians: cicatrix B1 **987 ns/hit** (584–1392) vs salsa **38.3 ns/hit** (7.9–78.1) → salsa ~26×
faster on the hit path; cicatrix B4 edit **12.96 ms** (7.58–47.05) vs salsa **45.86 ms**
(5.56–95.22) → cicatrix ~3.5× faster on the edit pass. The spread is huge at this load; the
directions match the quiet-host runs (B1 loss, B4 win) and no absolute claim is made from it.

## ABBA after the per-snapshot memo cache (main 1987201)

Load 1-minute observed 40.8–49.8 (5 pairs A,B,B,A; 10 samples per side). Medians: cicatrix B1
**620 ns/hit** (samples 325–1025, best 197) vs salsa **28.1 ns/hit** (14.5–87.8) → salsa ~22× faster
on the hit path at this load. B4 edit both sides 100 re-executions; the loaded timings are 4–75 ms
for cicatrix and 9–118 ms for salsa — no ratio claimed from a host this loaded.
