# TLA+ model — engine memo fetch / validate / execute

The engine's invariants (`ARCHITECTURE.md` §3, I4 / I5 / I6 / I13 / I14) are pinned by
Blood gates that run one interleaving at a time. `specs/cicatrix_engine.tla` is a small
TLA+ model of the memoised validation algorithm checked by TLC (sTLA+ v1.14.0, no JVM);
it enumerates every interleaving of input writes, snapshot reads, validation, execution,
single flight and eviction over a bounded chain.

| File | Role |
|---|---|
| `specs/cicatrix_engine.tla` | model: memo entries with `value`/`changed_at`/`verified_at`, revision `rev`, input history, in-flight counts, last read, reading/validating/executing/evicting |
| `specs/cicatrix_engine.cfg` | main config: `ValidateGuard`, `CutoffCheck`, `FlightGuard` all true; `MaxSeq = 2` |
| `specs/cicatrix_engine-mutant-skipvalidate.cfg` | mutant: `ValidateGuard = FALSE` — reuse a suspect entry without validating — must fail |
| `specs/cicatrix_engine-mutant-cutoff.cfg` | mutant: `CutoffCheck = FALSE` — keep `changed_at` even when the value changed — must fail |
| `specs/cicatrix_engine-mutant-noflight.cfg` | mutant: `FlightGuard = FALSE` — let a second concurrent caller execute the in-flight slot — must fail |
| `specs/tla.runs` | manifest: `main ok` + the three mutant `violation` runs |
| `tools/tla/tlc.sh` | pinned sTLA+ v1.14.0 runner (downloads once into `STLA_HOME`, checks sha256) |
| `tools/tla/gate.sh` | gate: runs every `specs/tla.runs` line, fails on zero work, requires a passing `ok` run and a failing `violation` run, writes `--json gates/TLA1.json` |
| `gates/TLA1.json` | gate record |

## Run

```sh
tools/tla/gate.sh                                  # exit 0 when every verdict matches
tools/tla/gate.sh --json gates/TLA1.json           # regenerate the gate record
tools/tla/tlc.sh specs/cicatrix_engine.tla specs/cicatrix_engine.cfg   # one config directly
```

The gate runs in well under a second on a quiet host (no wall-clock threshold is part of
the gate). It fails on zero work: a config that generates no states fails, the manifest
must contain at least one `ok` and one `violation` run, and every run must match its
expected verdict.

## What is modelled

Two inputs `A`, `B` (values 0..1) and a two-query chain: `Q1 = f(A)` returns `A`,
`Q2 = g(Q1, B)` returns `Q1 AND B` (so changing `B` while `Q1 = 0` is an early cutoff).
Revisions are `rev = 0..MaxSeq` (at most two writes). The true value of a query at a
revision is `TrueValAt(q, r)`.

An entry is `{present, value, changed_at, verified_at}`. A derived entry is fresh when
`verified_at = rev` and suspect otherwise. Validation makes the entry's dependencies fresh
and checks whether any dependency's `changed_at` moved past the entry's `verified_at`; if
none moved the stored value is reused with `verified_at := rev` (early cutoff keeps
`changed_at`); if one moved the query executes again. `FinishExec` stores the new value,
keeps `changed_at` when the value is equal (early cutoff) and advances both stamps
otherwise. `lastRead` records the value returned by every read and the true value at that
revision, so a stale return is caught by an invariant.

| Action | Source in the library |
|---|---|
| `WriteInput` | `engine/engine.blood` `cicatrix.engine.Runtime.set`: value change bumps `seq` by 1, stores the input entry at the new revision (I2); a same-fingerprint write is a no-op (I3, not modelled as a separate transition) |
| `ReadInput` | `engine/engine.blood` `lookup_entry_sh` / `fetch_probe` (`is_input` short-circuit: an input entry is fresh whenever `changed_at <= now`) |
| `FreshHit` | `graph/graph.blood` `cicatrix.graph.decide` (`.Fresh` when `verified_at == now`) and `engine/engine.blood` `lookup_entry_sh` `EntryLookup.Hit` |
| `ValidateReuse` | `engine/engine.blood` `fetch_probe` `.Suspect` → `val_run`/`cell_step` phase 1 checking `cicatrix.graph.dep_changed` per dep, then `validate_entry` (`verified_at = now`, `dirty = true`) |
| `DepsFresh` / `DepMoved` | recursive dependency validation in `engine/engine.blood` `val_cell_frame`/`cell_step` and `graph/graph.blood` `cicatrix.graph.dep_changed` |
| `BeginExec` | `engine/engine.blood` `begin_flight` / `flight_begin` (in-flight set + `WaitFlag`) and `fetch_cell` `FlightStep.Wait`/`Own` |
| `FinishExec` | `engine/engine.blood` `finish_exec` / `finish_flight`: equal `value_fp` keeps the old `changed_at` and stamps `verified_at = now`; a changed value creates an entry at `now` |
| `Evict` | `engine/engine.blood` `cicatrix.engine.Runtime.flush` ranking + `drop_slot`; `memo/memo.blood` `Table.evict` / `Table.oldest` / `Table.drop` / `Table.take` |
| `SkipValidateHit` | mutant only: the `Suspect` branch returning `Hit` without running validation — the bug `ValidateGuard` prevents |
| entry stamps | `memo/memo.blood` `Entry` (`value`, `value_fp`, `changed_at`, `verified_at`, `deps`) and `core/core.blood` `Stamp` |

## Invariants checked (main config, `Safety`)

| Invariant | Statement | ARCHITECTURE id |
|---|---|---|
| `InputsCurrent` | every input entry present holds the true input value at `rev` | I4 |
| `FreshAnswerable` | every entry with `verified_at = rev` holds the value the query computes at `rev` (fresh means answerable) | I4 |
| `ReadCorrect` | the value returned by the last read equals the true value at that snapshot revision (no stale hit after a change) | I4 |
| `ReturnFresh` | a returned value leaves its entry present with `verified_at >= snapshot.revision` unless it was later evicted | I5 |
| `StampMeaning` | an entry's value equals the true value at its `changed_at` revision — `changed_at` only advances when the value changes, and early cutoff keeps it | I6 |
| `StampsSane` | `changed_at <= verified_at <= rev` for every present entry | I2 |
| `SingleFlight` | at most one concurrent execution per slot (`dupExec = FALSE`) | I13 |
| eviction | `Evict` only drops an entry and leaves every value invariant intact; the next read recomputes | I14 |

## Why the mutant configs are the sensitivity proof

Each mutant turns off one guard constant in the same model and the gate requires TLC to
find a counterexample:

| Mutant | Guard | Counterexample TLC finds | Broken invariant |
|---|---|---|---|
| `mutant-skipvalidate` | `ValidateGuard = FALSE` | `BeginExec(Q1)` → `FinishExec(Q1)` at rev 0, `WriteInput(A, 1)`, then `SkipValidateHit(Q1)` reuses the stale 0 with `verified_at = 1` | `FreshAnswerable` (I4) |
| `mutant-cutoff` | `CutoffCheck = FALSE` | rev 0 computes `Q1 = 0`, `WriteInput(A, 1)`, `FinishExec(Q1)` changes the value to 1 but keeps `changed_at = 0` | `StampMeaning` (I6) — and the stale `changed_at` lets a dependent validate as unchanged (stale `Q2`) |
| `mutant-noflight` | `FlightGuard = FALSE` | two callers both run `BeginExec(Q1)` while `Q1` is already in flight | `SingleFlight` (I13) |

If the model lost its ability to catch one of these regressions the corresponding run
would pass `ok`, and `tools/tla/gate.sh` would fail the whole gate. The mutations live as
constants in the model, not as edits to the spec: the main config (all guards true) is the
protocol being proved, and each mutant is the minimal weakening of its guard.

## Results (2026-12-30, sTLA+ v1.14.0 / TLC 2026.12.16, macOS arm64, `-workers 4`)

| Config | Verdict | States generated / distinct |
|---|---|---|
| `cicatrix_engine.cfg` | no error | 10,071 / 1,722 |
| `cicatrix_engine-mutant-skipvalidate.cfg` | `Safety` violated (expected) | 314 / 112 |
| `cicatrix_engine-mutant-cutoff.cfg` | `Safety` violated (expected) | 582 / 199 |
| `cicatrix_engine-mutant-noflight.cfg` | `Safety` violated (expected) | 36 / 23 |

## Limits of the model

- Reads happen at the runtime's current revision; a snapshot reading an older revision
  through the retained history (`lookup_version_sh`) is not modelled.
- The input-transitive bloom fast path (`bloom_may_have_changed`) is not modelled:
  validation always walks every recorded dependency, which is the conservative path.
- Durability, disk persistence, restoration (`verified_at = STAMP_BASE`) and cancellation
  are not modelled; neither are the table's bucket/rehash mechanics (`Table.put/take`
  are modelled as an abstract map).
- Concurrency is the interleaving of atomic actions with an in-flight counter per slot,
  which is sufficient for single flight (I13) and value correctness (I4/I5/I6/I14).
