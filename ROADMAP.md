# cicatrix — roadmap (swarm)

Status: draft v1 · this file is the **single source of truth** for row status. A row is done only when its
gate has an evidence file (`evidence/G<n>.md`) and this file's status line says `done`.

Toolchain: Blood **v0.0.25** or newer. Everything below is pure Blood — no `.sh`, no `.py`, no heavy YAML.

---

## Machine-readable status (updated by the closing agent of each row, in the same commit as its gate)

```yaml
rows:
  - id: R0  status: done  gate: G0  deps: []                      est_agent_days: 0.5  lane: skeleton
  - id: R1  status: done gate: G1  deps: [R0]                    est_agent_days: 2    lane: core
  - id: R2  status: done gate: G2  deps: [R1]                    est_agent_days: 1.5  lane: core
  - id: R3  status: done gate: G3  deps: [R1, R2]                est_agent_days: 4    lane: engine
  - id: R4  status: done gate: G4  deps: [R3]                    est_agent_days: 2    lane: engine
  - id: R5  status: done gate: G5  deps: [R3]                    est_agent_days: 3    lane: engine
  - id: R6  status: done gate: G6  deps: [R1]                    est_agent_days: 3    lane: disk
  - id: R7  status: done gate: G7  deps: [R3, R6]                est_agent_days: 2    lane: engine
  - id: R8  status: done gate: G8  deps: [R1]                    est_agent_days: 1.5  lane: obs
  - id: R9  status: done  gate: G9  deps: [R6, R8]                est_agent_days: 2    lane: cli
  - id: R10 status: done  gate: G10 deps: [R3, R6] est_agent_days: 2 lane: bench
  - id: R11 status: done  gate: G11 deps: [R3]                    est_agent_days: 1.5  lane: examples
  - id: R12 status: done  gate: G12 deps: [R3, R6]                est_agent_days: 2    lane: tests
  - id: R13 status: done  gate: G13 deps: [R10]                   est_agent_days: 3    lane: perf
  - id: R14 status: done  gate: G14 deps: [R13]                   est_agent_days: 3    lane: hardening
  - id: R15 status: done  gate: G15 deps: [R13]                   est_agent_days: 1    lane: docs
  - id: R16 status: done  gate: G16 deps: [R13]                   est_agent_days: 2    lane: disk-hardening
  - id: R17 status: done  gate: G17 deps: [R14]                   est_agent_days: 1    lane: timing
  - id: R18 status: done  gate: G18 deps: [R17]                   est_agent_days: 2    lane: perf2
  - id: R19 status: done  gate: G19 deps: [R17]                   est_agent_days: 2    lane: stress
  - id: R20 status: done  gate: G20 deps: [R18]                   est_agent_days: 1.5  lane: restore
  - id: R21 status: done  gate: G21 deps: [R20]                   est_agent_days: 1.5  lane: cancel
  - id: R22 status: done  gate: G22 deps: [R20]                   est_agent_days: 1.5  lane: lock
  - id: R23 status: done  gate: none  deps: [R21, R22]            est_agent_days: 0.2  lane: skeleton
  - id: R24 status: gated gate: G24 deps: [R23]                   est_agent_days: 1    lane: timing2
  - id: R25 status: todo  gate: G25 deps: [R23]                   est_agent_days: 2    lane: fuzz
  - id: R26 status: done  gate: G26 deps: [R23]                   est_agent_days: 1.5  lane: thrombin
  - id: R27 status: "blocked: clot 0.14.0 package caps [.Clock] refuses external migration-planner consumers (clot.migrate.files needs .Fs, clot.migrate.pg_enabled needs .Env)" gate: G27 deps: [R23] est_agent_days: 2 lane: interop
```

Status vocabulary: `todo` → `active` → `gated` (gate green, waiting on review) → `done`; `blocked: <reason>`
when it genuinely is. **Never `done` without `evidence/G<n>.md`.**

Critical path: `R0 → R1 → R3 → R7`. R1/R2 unlock everything else; R3 (the fetch/validate/execute loop) is the
single hard dependency for R4, R5, R7, R10, R11, R12.

```mermaid
flowchart LR
  R0 --> R1
  R1 --> R2
  R1 --> R6
  R1 --> R8
  R1 --> R2 --> R3
  R3 --> R4
  R3 --> R5
  R6 --> R7
  R3 --> R7
  R6 --> R9
  R8 --> R9
  R3 --> R10
  R6 --> R10
  R3 --> R11
  R3 --> R12
  R6 --> R12
```

---

## Lanes — one directory owner per row (swarms do not collide)

| Lane | Owns (write) | Reads | Never edits |
|---|---|---|---|
| `skeleton` | `package.blood`, `workspace.blood`, `cicatrix.blood`, `blood-lint.json`, `gates/g0.blood`, `AGENTS.md`, `ARCHITECTURE.md`, `ROADMAP.md`, `README.md` | everything | package bodies |
| `core` | `core/`, `memo/`, `graph/`, `gates/g1.blood`, `gates/g2.blood`, `evidence/G1.md`, `evidence/G2.md` | ARCHITECTURE §5.1–5.3, §6 | any other lane |
| `engine` | `engine/`, `gates/g3.blood`, `gates/g4.blood`, `gates/g5.blood`, `gates/g7.blood`, `evidence/G3.md`, `G4.md`, `G5.md`, `G7.md` | §6–§8, §9 (restore) | `disk/`, `core/` |
| `disk` | `disk/`, `gates/g6.blood`, `evidence/G6.md` | §9, §5.5 | `engine/` |
| `obs` | `obs/`, `gates/g8.blood`, `evidence/G8.md` | §5.6, §10 | any other lane |
| `cli` | `cli/`, `gates/g9.blood`, `evidence/G9.md` | §11, §5.4–5.6 | `disk/` |
| `bench` | `bench/`, `slo.toml`, `gates/g10.blood`, `evidence/G10.md` | §12 | `engine/` |
| `examples` | `examples/`, `examples/README.md`, `gates/g11.blood`, `evidence/G11.md` | §5.4, §6 | `engine/` |
| `tests` | `gates/g12.blood`, `gates/model.blood`, `evidence/G12.md` | everything | lane packages |
| `perf` | `memo/`, `engine/`, `bench/`, `slo.toml`, `gates/g13.blood`, `evidence/G13.md`, `docs/decisions/` | everything | other lanes |
| `hardening` | `engine/`, `memo/`, `graph/`, `gates/g14.blood`, `evidence/G14.md` | everything | `disk/`, `core/` |
| `docs` | `README.md`, `ARCHITECTURE.md`, `docs/guide.md`, `gates/g15.blood`, `evidence/G15.md` | everything | lane packages |
| `disk-hardening` | `disk/`, `gates/g16.blood`, `evidence/G16.md` | §9 | `engine/` |
| `timing` | `bench/`, `slo.toml`, `gates/g17.blood`, `evidence/G17.md`, `docs/decisions/` | §12 | other lanes |
| `perf2` | `engine/`, `memo/`, `bench/`, `slo.toml`, `gates/g18.blood`, `evidence/G18.md`, `docs/decisions/` | everything | `disk/`, `obs/` |
| `stress` | `gates/g19.blood`, `gates/stress.blood`, `evidence/G19.md` | everything | lane packages |
| `restore` | `disk/`, `engine/` (restore path only), `README.md` measured rows, `gates/g20.blood`, `evidence/G20.md` | §9, §12 | other gates |
| `cancel` | `engine/`, `gates/g21.blood`, `evidence/G21.md` | §7, §5.4 | `disk/` |
| `lock` | `disk/`, `gates/g22.blood`, `evidence/G22.md` | §9, §5.5 | `engine/` |
| `timing2` | `bench/`, `gates/g10.blood`, `gates/g13.blood`, `gates/g17.blood`, `gates/g18.blood`, `gates/g20.blood`, `gates/g24.blood`, `evidence/G24.md`, `docs/decisions/` | §12 | `engine/` |
| `fuzz` | `fuzz/`, `ledger/`, `package.blood` deps, `workspace.blood` members, README `Fuzzing` section, `gates/g25.blood`, `evidence/G25.md` | everything | lane packages |
| `thrombin` | `core/` (derive only), `cli/`, `gates/g26.blood`, `evidence/G26.md` | §13 | `engine/`, `disk/` |
| `interop` | `adapters/`, `package.blood` deps, `workspace.blood` members, `gates/g27.blood`, `evidence/G27.md` | everything | lane packages |

Cross-lane contract changes go through `docs/decisions/ADR-NNN-*.md` **first**, then one commit touching the
contract (the skeleton files above), then the lane that consumes it. A row that finds a missing upstream
helper stops and records the gap in its evidence file under `## Upstream gaps`.

---

## Meta-gates (permanent, every row keeps them green)

| Id | What | How |
|---|---|---|
| M1 **determinism** | same inputs, same event trace | one seeded workload replayed twice → identical `Runtime.events()`; also under `blood test --engine vm` |
| M2 **oracle** | incremental == naive | `gates/g12.blood` random DAGs + edit sequences against a naive recompute model |
| M3 **no-alloc hits** | a memo hit allocates nothing on the hot path | `@budget(max_heap_allocs: 0)` wrapper around `Snapshot.get` on a fresh entry (B1) |
| M4 **fail-closed** | corrupt records never become values | `disk.decode_record` over every single-byte corruption of a valid record returns `.None` |
| M5 **clean** | `blood check` and `blood lint` clean at the end of every row | `blood check && blood lint` |
| M6 **no skeleton left** | no shipped path returns `Error.Unimplemented` | `rg Unimplemented` finds it only in its enum arm, never in a `fail .Unimplemented` body |

---

## Rows

### R0 — skeleton · lane `skeleton` · **done**

Workspace, facade constants, every package manifest, the frozen signatures with stub bodies, `gates/g0.blood`.
Gate G0: `blood test -k 'gate G0'` green (3 tests).

### R1 — core types and the memo table · lane `core` · gate G1

Owns `core/`, `memo/`.

- `Fingerprint`, `Stamp`, `QueryId`, `Slot`, `Dep`, `Spec`, `Key`, `Value`, `Error` as in ARCHITECTURE §5.1.
- Codecs: `encode_u64` / `decode_u64`, `str` / `bytes` keys, `Value.as_u64`, `Value.as_str` (never traps on
  invalid UTF-8: `.None`).
- `cicatrix.memo.Entry.new` computes `value_fp = BLAKE3(value)`, `changed_at = verified_at = at`,
  `dirty = true`, `executions = 1`.
- `Table`: `peek` (clone), `take` (remove + hand over), `put`, `drop`, `contains`, `len`, `clear`,
  `slots`, `oldest`, `evict`.
  - `oldest(n)`: ascending by `(durability, changed_at, value.len())` — `Low < Medium < High`, oldest first.
  - `evict(cap)`: drops exactly `max(0, len - cap)` entries, returns the count, leaves the rest intact.

**Gate G1** (`gates/g1.blood`, ≥ 14 tests):
fingerprint determinism + distinctness; `Stamp` ordering is lexicographic on `(epoch, seq)`; `Key.from_str`
and `Key.from_u64` produce the documented fingerprints; `decode_u64` rejects 0/7/9-byte inputs;
`Entry.new` fields; `Table.put`/`peek`/`take`/`drop` counts; `peek` returns an owned clone (mutating it
does not touch the table); `oldest` order over a mixed `Low`/`High` fixture; `evict(0)` empties the table;
`evict(cap >= len)` drops nothing.
Numeric: `evict` on a 100-entry table with `cap = 40` returns `60`.

### R2 — dependency graph and cycle detection · lane `core` · gate G2

Owns `graph/`.

- `Active`: `enter` returns `Err(Error.Cycle { path })` when the slot is already on the stack; `path` is the
  active stack root-first followed by the repeated slot's `QueryId`; a successful `enter` returns the new
  depth; `leave` pops; a cycle error leaves the stack unchanged.
- `decide`: `.Fresh` when `verified_at == now`; `.Recompute` when `deps` is empty; `.Validate` otherwise.
- `dep_changed` / `first_changed` / `stale_deps` preserve declaration order.

**Gate G2** (`gates/g2.blood`, ≥ 10 tests): three-slot cycle path exact; self-cycle path
`[q, q]`; depth after a failed `enter` unchanged; 200 nested `enter`/`leave` round-trip; `decide` truth
table; `first_changed` returns the first moved dep; `stale_deps` keeps order; `dep_changed` is strict `>`.

### R3 — engine: fetch, validate, execute, early cutoff · lane `engine` · gate G3

Owns `engine/` (first pass: single-threaded correctness).

- `Runtime` state: `Table`, declared specs (`Map<QueryId, Spec>` + name index), current `Stamp { epoch, seq }`,
  `Stats`, event ring (capacity `Options.event_capacity`, 0 = off).
- `declare<Q>` registers `Q.spec()`; duplicate `(name, version)` → `DuplicateQuery`.
- `input(spec)` registers an input (kind forced `.Input`); `set` implements ARCHITECTURE §7 exactly
  (no-op write does not bump; `UnknownQuery` / `BadValue` as specified; `durability` from the spec).
- `Snapshot` pinned at the revision it was issued at; `get_by` / `get<Q>` implement `fetch` and `execute`
  from ARCHITECTURE §6 with the `Db` dependency-recording frame.
- Cycle detection through `Active` (`Error.Cycle`), `MissingInput` for an unset input read.
- `Db.get` records `Dep { query, key, changed_at: dep.changed_at }` for every read, deduplicated by slot and
  kept in first-read order.

**Gate G3** (`gates/g3.blood`, ≥ 18 tests):
cold chain of 5 computes 5 executions; second snapshot all hits (0 new executions); edit the input → 5
executions; `set` with the same bytes → same stamp, no execution; diamond from ARCHITECTURE §6 with early
cutoff → exactly 2 executions and ≥ 1 cutoff; saturation query (`v.len()`) over a chain → 1 execution after
an edit; cycle → `Error.Cycle` with the exact path; `MissingInput`; `UnknownQuery`; `DuplicateQuery`;
`BadValue`; a snapshot taken before a `set` still returns the old value; `Runtime.revision` moves by 1 per
effective write.

### R4 — engine: events, stats, explain · lane `engine` · gate G4

Owns `engine/` (second pass) + `obs` consumption.

- Emit `WillExecute`, `DidValidate`, `DidExecute`, `DidCutoff`, `DidCancel`, `Cycle`, `DidEvict` at the
  exact points of ARCHITECTURE §6; ring bounded by `event_capacity` (oldest dropped first).
- `Runtime.stats` returns the live counters (semantics in §5.6); `Runtime.explain` builds a `Trace` (§10)
  using `obs` types; `Runtime.dot` renders `obs.dot` over the table entries.

**Gate G4** (`gates/g4.blood`, ≥ 12 tests): exact event sequence for the diamond (executions, cutoff,
validation); ring capacity 4 keeps the last 4; counters after a cold run and after a warm run; `explain`
reason `.Input` / `.Computed` / `.Cached` / `.Missing`; `explain` deps report `changed_since`.
Note: R4 needs `obs.render_*` only to be *called*; type-correct stubs are enough to compile, the rendering
tests belong to G8.

### R5 — snapshots across fibers: single flight and cancellation · lane `engine` · gate G5

Owns `engine/` (third pass).

- Share one core state across fibers (`std.sync.Shared` + `Mutex`/`WaitFlag`, per `blood guide concurrency`).
- Single flight: concurrent `get`/`get_by` on the same slot at the same revision computes once
  (I13); the other callers wait and read the stored entry.
- Cancellation: `Runtime.cancel()` marks every snapshot issued at or before the current revision cancelled;
  checkpoints per ARCHITECTURE §7; a cancelled call returns `Error.Cancelled` and writes no entry.
- Everything must pass under `blood test --engine vm` (deterministic fibers) and natively (`PoolTasks`).

**Gate G5** (`gates/g5.blood`, ≥ 8 tests): 8 fibers requesting the same 100 slots → 100 executions total;
8 fibers on disjoint chains → results equal the serial model; cancel mid-run → `Cancelled` and no new
entry; cancelled snapshot cannot be revived by `Runtime.set`; snapshot pinned to its revision while a
later snapshot sees the edit.

### R6 — disk: CIC1 record codec and the store · lane `disk` · gate G6

Owns `disk/`.

- `encode_record` / `decode_record` exactly per ARCHITECTURE §9 (byte layout, checksum trailer, fail-closed
  decode rules with `skipped` vs `corrupt` classification helpers).
- `Store`: `open` (manifest create/read), `put` (atomic via `tmp/`), `get`, `remove`, `load_all`, `verify`,
  `gc` (priority order, `dry_run`), `count`, `epoch`, `path_of`.
- All store paths `needs { std.sys.Fs }`; tests use `provide { std.sys.MemFs }` where they can and a
  `TempDir` where they must.

**Gate G6** (`gates/g6.blood`, ≥ 16 tests): encode→decode identity over a fixture with 3 deps and a 100-byte
value; byte length equals the offset table; flip each of the 40 sampled byte positions → decode `.None`;
truncate at every length < record → `.None`; append 1 byte → `.None`; format 0 → `skipped`; format 99 →
`corrupt`; `put`/`get`/`remove` round-trip; `load_all` counts; `verify` clean then with one corrupted file;
`gc(max_entries)` removes exactly the lowest-priority entries; manifest epoch reads back after reopen.

### R7 — durable runtime: restore, flush, eviction · lane `engine` · gate G7

Owns `engine/` (fourth pass). `engine/package.blood` already depends on `cicatrix.disk` (caps `.Fs`).

- `Runtime.new` with `dir != ""`: open the store, set `epoch = manifest.epoch + 1` (or the explicit
  `Options.epoch`), load entries unverified (`verified_at = Stamp.BASE`, `dirty = false`), emit `Restored`.
- `flush`: write every `dirty` entry, clear the flag, return the count; when `max_entries > 0`, evict first
  and emit `DidEvict` per dropped slot.
- `close`: flush + release the store.
- A restored entry validates at the new revision exactly like an in-memory suspect entry (I11).

**Gate G7** (`gates/g7.blood`, ≥ 10 tests, `TempDir`): flush then reopen → same values, `executions` ≤ 1%
of a cold run on an unchanged 1k graph; edit one input between runs → only the affected chain recomputes;
`Restored` event counts; `max_entries = 50` after a 100-entry run leaves 50 entries; `close` twice is an
error or a no-op, never a trap; memory-only runtime `flush` returns 0.

### R8 — observability rendering · lane `obs` · gate G8

Owns `obs/`.

- `render_event`: one line per variant, exact shape in ARCHITECTURE §10 (`key8` = first 8 hex chars).
- `render_stats`: one `name value` line per counter, fixed order (the field order of `Stats`).
- `render_trace`: header line, `reason <name>`, then `  dep query#version key8 at=e.s changed=bool`.
- `dot(entries)`: valid Graphviz, one quoted node per slot, edges from the consumer to its dependency,
  deterministic order (entries by `query.name`, then `key` bytes).

**Gate G8** (`gates/g8.blood`, ≥ 10 tests): each of the 8 event variants renders the documented line;
stats render 10 lines in order; trace render round-trips its reason and 2 deps; dot has `digraph cicatrix`,
N node lines, M edge lines; hex rendering is lowercase and 8 chars; an empty table renders an empty graph.

### R9 — the `cicatrix` CLI · lane `cli` · gate G9

Owns `cli/`. Reads the store only (no `Runtime`).

- Subcommands and exit codes per ARCHITECTURE §11.
- Argument parsing hand-written (`std.os.args()`), usage error → exit 2, store corruption on `verify` → 3.
- Works on both a real `TempDir` and the repo `fixtures/store` fixture (write the fixture from the CLI's own
  `encode_record`, not by hand).

**Gate G9** (`gates/g9.blood`, ≥ 10 tests): each subcommand on a fixture store returns the exact expected
stdout lines; `version` line; `inspect` on a missing dir prints `empty`; `verify` exit codes 0 and 3;
`gc --dry-run` does not modify the store; unknown subcommand → exit 2.

### R10 — benchmarks and SLO gates · lane `bench` · gate G10

Owns `bench/`, `slo.toml`, `evidence/G10.md`.

- Implement the 7 workloads of ARCHITECTURE §12 with fixed sizes; expose `run(Workload) -> Measurement`
  and a `report() -> str` printer (`<id> iters=<n> nanos=<n> per=<n>`).
- `slo.toml` carries every numeric threshold as flat `key = value`.
- `evidence/G10.md` records the machine, the commit and the measured numbers.

**Gate G10** (`gates/g10.blood`, ≥ 7 tests): every workload meets its SLO on the host; the structural
targets hold exactly (B3 executions ≤ 8 and cutoff ≥ 1; B4 executions ≤ 0.5% cold; B6 executions ≤ 1%;
B7 cycle ≤ 5 µs); `slo.toml` values parsed and reported.

### R11 — worked example: a miniature compiler pipeline · lane `examples` · gate G11

Owns `examples/`.

- Seven queries over three source files: `source` (input) → `tokens` → `names` → `types` → `diagnostics`,
  with `doc_source` (input) → `doc` as a second path into `types` (the diamond of ARCHITECTURE §6).
- `examples/README.md` walks the edit: change one token → `tokens`, `names`, `types` recompute; a comment
  edit → `tokens` recomputes, its value fingerprint is unchanged → cutoff at `names`; `diagnostics` validated.

**Gate G11** (`gates/g11.blood`, ≥ 8 tests): the cold run touches every query once per file; the comment
edit produces a cutoff and ≤ 2 executions; the token edit recomputes the chain and no `doc` execution; the
example's claimed numbers match the measured event counts.

### R12 — model oracle, determinism, record fuzzing · lane `tests` · gate G12

Owns `gates/model.blood`, `gates/g12.blood`.

- A naive recompute oracle: given a declaration list and an input map, evaluate the same DAG from scratch.
- Seeded random DAG generator (fan-in 2, ≤ 200 nodes), random edit sequences (≥ 200 edits), and the
  comparison: after every edit, every root's incremental value equals the oracle value.
- Determinism (M1): replay one workload → identical rendered event logs.
- Record fuzz (M4): random bytes of every length 0..=512 → `decode_record` never traps and returns `.Some`
  only for a byte-exact re-encode.

**Gate G12** (`gates/g12.blood`, ≥ 10 tests): ≥ 500 random cases pass against the oracle; determinism
holds for both engines; fuzz loop over 2,000 random buffers holds; M6 grep holds (no `fail .Unimplemented`
outside the enum).

### R13 — performance pass · lane `perf` · gate G13

Closes the four R10 shortfalls without moving a threshold silently: every contract change goes through
`docs/decisions/ADR-NNN-*.md` first, and gates G1–G12 stay green.

- **Hit path** (B1: 508 ns > 300 ns, one entry clone + one value clone per hit): stop cloning the whole
  `Entry` on a hit; one allocation for the returned value is the floor of the frozen `-> Value` signature —
  if a view accessor is added it is an ADR + additive API, and the SLO measures the hit path without it.
- **Memo table** (B4: 114 s for 100k): `Table.take`/`put` are O(n) through `Map.shift_remove`; make
  take/put O(1) while `Table.oldest`/`evict` stay deterministic.
- **Parallel** (B5: 0.303× < 3.0×): the global `Mutex<Core>` serializes fibers; single flight must be per
  slot, not per runtime, and G5 must still hold.
- **Restore** (B6: 227.7 ms > 100 ms) and **cycle depth** (B7: 317 µs > 5 µs: the `Active` stack does a
  linear `contains` over `Slot`s with string ids).

Gate G13: `blood test -k 'gate G13'` re-runs B1, B4, B5, B6, B7 with the SLO thresholds of `slo.toml` and
asserts every one; `blood test` still passes G0–G12.

### R14 — hardening: adversarial edge cases and invariants · lane `hardening` · gate G14

Adversarial gate over the shipped engine, derived from the invariants I1–I14 in ARCHITECTURE §3:
interleaved `set`/snapshot/snapshot-validation at stale revisions; chains 1,000 deep; empty keys, empty
values, 1 MiB values, non-UTF-8 keys; dependency dedup and first-read order; cutoff on equal values across
3 levels; cycle entered at depth > 1 and after a prior cycle error; cancel then `set` then reuse; eviction
of an entry currently re-validated; restore after a format bump; `explain` on a missing slot; `dot` with
duplicate edges; unicode query names. Fix every defect found in `engine/`, `memo/`, `graph/` in this lane.

Gate G14: `blood test -k 'gate G14'` ≥ 30 tests, one per invariant or edge case, every one green, and
`blood test` (full suite) still green.

### R15 — docs reconciliation and guide · lane `docs` · gate G15

ARCHITECTURE §12 and the README table must match `slo.toml` and ADR-001..004; add `docs/guide.md` (how to
use the engine: a worked host query graph, snapshot loop, durable runtime, CLI tour, explain) checked
against the shipped API; fix drift (e.g. the `doc` join note of the example, the ADR list, the R10/R13
numbers).

Gate G15: `blood test -k 'gate G15'` reads `slo.toml`, README and ARCHITECTURE.md and asserts every SLO
number appears consistently in the three places, the ADR index lists every ADR file, and every frozen
symbol of ARCHITECTURE §5 is present in the tree.

### R16 — disk hardening: record fuzzing and store invariants · lane `disk-hardening` · gate G16

Property and adversarial tests over `disk/`: random-byte records never trap; every prefix of a valid
record is rejected; `decode(encode(e)) == e` over generated entries (0–64 deps, 0–4 KiB values, all three
durabilities); pointer-free structural invariants of the store (no orphan, no duplicate digest, atomic
replace leaves no `tmp/` file behind); store operations are idempotent; `gc` determinism across fresh
handles; manifest epoch transitions. Fix defects found in `disk/` in this lane.

Gate G16: `blood test -k 'gate G16'` ≥ 15 tests, all green, plus `blood check`.

### R17 — timing gate stability · lane `timing` · gate G17

B1 (300 ns), B5 (2.5×) and B7 (300 µs) flake when the host is loaded (observed: B7 and B5 fail on one run,
pass on the next of the same commit; B1 measured 302–312 ns under load).

- Make the bench measurements robust: median of N ≥ 5 runs for B1/B5/B7 with a warm-up, and report
  median + min + max in the outcome so the gate reads a stable statistic.
- Record the observed spread in `evidence/G17.md`. If the stable median still sits within 20 % of the
  threshold, raise the threshold via `docs/decisions/ADR-005+` with the measured spread as the reason.
- The gate G17 re-runs B1, B5 and B7 three times and asserts all three stable medians meet `slo.toml`.

Gate G17: `blood test -k 'gate G17' --release` green, and three consecutive `gate G10`/`gate G13` runs pass.

### R18 — perf follow-up: one shard per cell · lane `perf2` · gate G18

Close the ADR-004 residual: the index and the table live in different shards, so one operation grabs
several shard locks (B5 ~3.1× against 2.5× today; B1 257 ns; B6 218 ms). Co-locate the cell index and
the entry table by cell hash, measure before/after with the stabilised bench (median of 5), and keep every
gate green. Targets: B5 ≥ 3.5× median, B1 ≤ 220 ns, B6 ≤ 150 ms. Any threshold moved goes through an ADR.

Gate G18: `blood test -k 'gate G18' --release` re-runs B1, B5, B6 and asserts the new measured medians.

### R19 — concurrency stress and engine fuzzing · lane `stress` · gate G19

Attack the engine from the outside: 20 fibers mixing `Runtime.set`, snapshots, `cancel`, eviction caps and
restores over a shared seeded DAG, then compare every answer to the naive oracle; random DAGs that contain
cycles (the engine must report `Error.Cycle`, never hang); random eviction pressure mid-validation; random
snapshot lifetimes. Record defects precisely in the evidence file (do not edit engine/; report the
reproducer to the captain).

Gate G19: `blood test -k 'gate G19'` ≥ 12 tests; any failure is reported with a minimal reproducer.

### R20 — packed restore index: close R18's B6 target · lane `restore` · gate G20

R18 is blocked on the stretch target B6 restore ≤ 150 ms (measured 225 ms: 10 000 synchronous
`Fs.read` calls plus directory listing). Close it without changing a frozen signature and without breaking
the store invariants:

- Preferred: a packed index written on flush (e.g. `<dir>/index` holding the concatenated CIC1 records, or
  offsets into the entry files), verified by its own checksum/fingerprint; `Store.load_all` prefers it and
  falls back to the per-file sweep when it is missing, stale or corrupt. `put`/`remove`/`gc` keep it
  consistent (invalidate or rewrite).
- Alternative if the index is not enough: parallel reads inside restore (an ADDITIVE entry point is fine;
  a `needs` change on the frozen `Runtime.new` is not).
- `verify`, `gc`, `count` and the G16 invariants stay exact; corrupt index never yields a value.

Gate G20: `blood test -k 'gate G20' --release` asserts B6 restore ≤ 150 ms, `Runtime.new` on a store
without an index still restores, and a corrupted index falls back safely. If the target is missed, record
the measured number and leave R18/R20 blocked instead of touching `slo.toml`.

### R21 — per-call cancellation token · lane `cancel` · gate G21

ARCHITECTURE §14 deferred item: cancellation today is snapshot-level only. Add an ADDITIVE per-call
cancellation handle (e.g. `cicatrix.engine.Token` created by `Runtime.token()`, or a `std.tasks.CancelToken`
bridge) so a host can abort one query call and everything it triggers:

- a call given a cancelled token returns `Error.Cancelled` at the next checkpoint and writes no memo entry;
- a token cancelled mid-execution stops nested `Db.get` chains the same way;
- the frozen signatures of §5.4 do not change (new functions only);
- `gates/g21.blood`: cancel before the call, cancel from another fiber mid-chain, reuse after cancel,
  snapshot-level `Runtime.cancel` still works.

### R22 — cross-process store lock · lane `lock` · gate G22

ARCHITECTURE §14 deferred item: two runtimes opening the same store directory today can corrupt the
index. Add a lock file (`<dir>/lock`, atomic create, owner epoch recorded) taken by `Store.open`, released
on close, with stale-lock recovery (a lock whose epoch is older than the manifest epoch can be stolen):

- a second `Store.open` on a locked store fails with a named `cicatrix.core.Error` (an existing variant
  such as `Io`/`Full` is fine, a new variant is additive);
- `blood close`/drop releases the lock; a crashed owner leaves a stale lock that a later open reclaims;
- the CLI's read-only commands (`inspect`, `list`, `verify`, `dot`, `explain`) still work while a runtime
  holds the lock;
- `gates/g22.blood` covers lock, contention, stale reclaim, release, and the CLI read path.

### R23 — deferred-list sync · lane `skeleton`

ARCHITECTURE §14 and the README "Known limits" drop what R20–R22 shipped.

### R24 — timing estimator that survives host contention · lane `timing2` · gate G24

The timing gates still flake when the shared host is busy (G17/G18 lost one of four tests in a
loaded run; G20's restore test can exceed the 30 s per-test default); the median of 5 runs is biased by
any contended pass. Make the gate read a contention-insensitive estimator:

- bench: record the **best** (minimum) pass alongside the median over N >= 5 timed passes after a warm-up
  for B1, B5, B6 and B7 (add `*_best` fields; keep the existing fields and names);
- gates G10, G13, G17, G18, G20 assert the best-pass estimator (the median stays in the reporting line);
- prove it: run the release timing gates three times, and once more with a CPU-load generator running in
  parallel (e.g. a few `yes > /dev/null` jobs), and record both in `evidence/G24.md`;
- ADR-007 records the estimator change and why (load only ever adds time; the minimum is the unbiased
  estimate under contention); thresholds in `slo.toml` do not change;
- `gates/g24.blood` re-runs B1, B5, B6, B7 and asserts the best-pass estimator meets `slo.toml`.

Gate G24: `blood test -k 'gate G24' --release` green three times in a row, including under load.

### R25 — coag dogfooding: real fuzz targets, CI gate, reference ledger · lane `fuzz` · gate G25

Add Louis's fuzzing stack as a **GitHub** dependency pinned to a coag commit SHA (never a local path):
`coag.campaign`, `coag.corpus`, `coag.cov`, `coag.fit`, `coag.gram`, `coag.report`, `coag.sched` from
`elcoosp/coag` (`blood pkg add github:elcoosp/coag@<sha> --path <pkg> --name <pkg>`, then `blood pkg lock`).

A real `fuzz/` package (workspace member) with `coag.campaign.Target` implementations for cicatrix:

- **equivalence**: random DAGs (fan-in <= 3) + random edits -> the engine's incremental answers equal a
  naive from-scratch recompute after every edit, and early cutoffs never change a value;
- **invalidation**: random sequences of `set`, eviction, restore and re-query keep memo values consistent
  with the oracle;
- **graph stress**: large random dependency graphs (up to a few thousand nodes), deep chains, wide fan-out.

`gates/g25.blood` runs a short seeded campaign (512-4096 execs) for CI; `ledger/cicatrix.jsonl` is the
committed reference ledger; the README gains a `Fuzzing` section (how to run, what it covers, last
results). Any coag defect (packaging friction, a witness that does not replay, missing API, doc drift) is
reported precisely (command, seed, expected vs got) on the COAG-1 thread and/or an issue on
`elcoosp/coag` — never patched inside coag.

### R26 — thrombin diagnostics for cicatrix errors · lane `thrombin` · gate G26

Adopt `thrombin` (GitHub pinned dep, `v0.1.0`) for cicatrix errors:

- `@derive(thrombin.Error)` on `cicatrix.core.Error`: stable codes (e.g. `CIC-001`), help text, severity
  per variant; additive `code()`/`help()`/`severity()` accessors — the enum variants stay frozen;
- the CLI renders errors through a thrombin handler (graphical/compact) instead of ad-hoc lines;
- `gates/g26.blood` asserts the codes/help are populated for every variant and the CLI still exits with the
  documented codes (G9 stays green).

### R27 — cicatrix consumed by clot: memoised migration diffs · lane `interop` · gate G27

Inter-library dogfood: `clot`'s migration planner computed as cicatrix queries so an edit to one entity
recomputes only the affected diff. `adapters/clot/` (workspace member) takes clot as a pinned GitHub dep,
declares the schema as inputs, the diff plan as derived queries, and prints the recompute saved on a
one-entity edit. Gate G27 asserts the incremental plan equals a from-scratch plan and reports the saved
executions. If clot's public API cannot be consumed that way, record the exact blocker and report it to
the CLOT-1 thread instead of guessing.

---

## Evidence format

`evidence/G<n>.md` carries: the exact commands run, their tail output, the measured numbers for every
numeric threshold in the gate, and `## Upstream gaps` (or `none`). A row is `gated` only when its evidence
file exists and `blood test -k 'gate G<n>'` is green on the lane branch.
