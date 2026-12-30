# cicatrix — architecture

Status: frozen contract v0.1 · owned by the skeleton lane · changes go through `docs/decisions/ADR-NNN-*.md`
Toolchain pin: Blood **v0.0.28** (`blood --version`)
Upstream reference: [anomalyco/blood](https://github.com/anomalyco/blood), branch `dev`

`cicatrix` is the incremental computation engine for Blood. A host (compiler, language server, build
system, linter) declares **queries** — pure functions from a key to a value — and `cicatrix` memoizes each
result together with the dependency edges that produced it: the *scar* of the computation. A later call at
the same revision is a memo hit; an edited input re-executes only the queries whose inputs actually changed,
and a recomputed query whose value is unchanged cuts the propagation short (early cutoff).

Everything here is Blood 0.0.28 (`blood guide`, `blood guide language`, `blood guide concurrency`).

---

## 1. Non-goals

- No async runtime, no I/O inside queries. A query is a pure function of its key and of the queries it reads.
- No automatic file watching: the host pushes changes in through `Runtime.set`.
- No cross-process locking, no network protocol, no garbage collector for foreign values.
- No dynamic dispatch on values: keys and values cross the memo boundary as **encoded bytes**.

## 2. Core model

| Term | Meaning |
|---|---|
| **Query** | Declared once with a `Spec { name, version, kind, durability }`. Its `QueryId` is `(name, version)` — durable, not a runtime handle. |
| **Input** | A query with `kind: .Input`. The host writes it with `Runtime.set`; it never computes. |
| **Key** | Encoded bytes (`cicatrix.core.Key`); a slot is addressed by the BLAKE3 `Fingerprint` of those bytes. |
| **Slot** | `(QueryId, Fingerprint)`: the unique address of one memo entry. |
| **Value** | Encoded bytes (`cicatrix.core.Value`) plus its `value_fp = BLAKE3(value)`. |
| **Stamp** | `(epoch, seq)`, totally ordered: `epoch` isolates runs, `seq` increments at most once per input write. |
| **Revision** | The runtime's current `Stamp`. Every snapshot is pinned to the revision it was issued at. |
| **Memo entry** | `value`, `value_fp`, `changed_at`, `verified_at`, `deps`, `durability`, `executions`, `dirty`. |
| **Dep** | `(query, key, changed_at)`: one recorded dependency edge and the revision at which it last changed. |
| **Snapshot** | An immutable view at one revision. Query calls run against a snapshot, never against a moving runtime. |
| **Db** | The handle passed into `Query.compute`; every read through it records a dependency edge. |

Two stamps per entry carry the whole algorithm:

- `changed_at` — the revision at which the **value** last actually changed.
- `verified_at` — the revision at which the **dependency list** was last known to be valid.

An entry is **fresh** iff `verified_at == snapshot.revision`. It is **suspect** otherwise.

## 3. Invariants

| Id | Invariant |
|---|---|
| I1 | **Determinism.** Given the same declaration order, the same input writes and the same query implementations, a run produces the same values, the same stamps and the same event sequence. |
| I2 | **Revision monotonicity.** A `Stamp` never decreases inside a runtime; `seq` increases by exactly 1 on every `Runtime.set` that changes a value. |
| I3 | **No-op write is not a revision.** `Runtime.set` with a value whose `value_fp` equals the stored one returns the current stamp and bumps nothing. |
| I4 | **Fresh means answerable.** `verified_at == revision` ⇒ the memo value is the value the query would compute now. |
| I5 | **Validation ends in fresh or execute.** A returned value leaves its entry with `verified_at == snapshot.revision`. |
| I6 | **Early cutoff.** If a recomputed value's fingerprint equals the previous `value_fp`, `changed_at` is unchanged; the entry is marked verified at the new revision instead. |
| I7 | **Deps are exact.** `entry.deps` is the set of slots actually read by the last execution, in first-read order, at the `changed_at` each had when read. |
| I8 | **A cycle is an error, not a hang.** Re-entering a slot that is on the active stack returns `Error.Cycle { path }` naming the path that closes the cycle, and leaves the stack as it found it. |
| I9 | **Cancellation is prompt.** A cancelled snapshot returns `Error.Cancelled` at the next checkpoint and writes no partial memo value. |
| I10 | **Corrupt disk records are ignored.** A record that fails its checksum, magic, format or length is never turned into a value; it is counted (`corrupt`) unless its format is foreign (`skipped`). |
| I11 | **Restored entries are unverified.** Entries loaded from a store enter the table with `verified_at = Stamp.BASE`; they must be validated at the current revision before being reused. |
| I12 | **No library path traps.** Every failure is a variant of `cicatrix.core.Error`; no `unwrap`, no `?` out of a `fails`-less function, no `@overflow(wrap)` on sizes. |
| I13 | **Single flight.** For a given revision and slot, `compute` runs at most once across concurrent snapshots; the other callers wait and read the memo. |
| I14 | **Eviction never loses correctness.** Dropping any entry is invisible to the values returned; only executions and stats change. |

## 4. Package map

| Package | Directory | Owns | Depends on |
|---|---|---|---|
| `cicatrix` | `.` | facade constants (`VERSION`, `FORMAT`) | — |
| `cicatrix.core` | `core/` | `Fingerprint`, `Stamp`, `QueryId`, `Slot`, `Dep`, `Durability`, `Kind`, `Spec`, `Key`, `Value`, `Error`, codecs | — |
| `cicatrix.memo` | `memo/` | `Entry`, `Table` (peek / take / put / evict) | core |
| `cicatrix.graph` | `graph/` | `Active` cycle stack, `Decision`, validation predicates | core, memo |
| `cicatrix.engine` | `engine/` | `Runtime`, `Snapshot`, `Db`, `Query`, fetch / validate / execute, single flight, cancel | core, memo, graph, obs |
| `cicatrix.disk` | `disk/` | CIC1 record codec, `Store` (open / put / get / load_all / verify / gc) | core, memo |
| `cicatrix.obs` | `obs/` | `Event`, `Stats`, `Trace`, `render_*`, `dot` | core, memo |
| `cicatrix.cli` | `cli/` | `cicatrix` binary | core, memo, disk, obs |
| `cicatrix.bench` | `bench/` | workloads B1–B7, `Measurement`, SLO ledger | core, memo, engine, disk |
| `cicatrix.examples` | `examples/` | the worked compiler-like example | core, engine |
| `cicatrix.gates` | `gates/` | one file per gate (`g0.blood`..`g15.blood`) | everything |

Arrows only point down. `core` is a leaf. `engine` never depends on `disk` or `cli`; the durable store is
wired into `Runtime` through `disk` in R7 only if the dependency stays acyclic — the frozen route is:
**`Runtime` holds an optional `disk.Store` and `disk` therefore never imports `engine`.**

```mermaid
flowchart TD
  core --> memo --> graph --> engine
  core --> obs --> engine
  memo --> disk
  core --> disk
  engine --> bench
  disk --> bench
  obs --> cli
  disk --> cli
  engine --> examples
  engine --> gates
  disk --> gates
  bench --> gates
```

## 5. Frozen API v0.1

Spellings below are the contract. They are what the skeleton (`core/core.blood`, `memo/memo.blood`,
`graph/graph.blood`, `engine/engine.blood`, `disk/disk.blood`, `obs/obs.blood`) compiles today; a lane may
add items, never rename or remove one without an ADR.

### 5.1 `cicatrix.core`

```blood
pub struct Fingerprint { pub bytes: [u8; 32] }      // @derive(Copy, Eq, Ord, Hash, Show)
pub struct Stamp       { pub epoch: u64, pub seq: u64 }   // @derive(Copy, Eq, Ord, Hash, Show)
pub struct QueryId     { pub name: str, pub version: u32 } // @derive(Eq, Ord, Hash, Show)
pub struct Slot        { pub query: QueryId, pub key: Fingerprint } // @derive(Eq, Hash, Show)
pub struct Dep         { pub query: QueryId, pub key: Fingerprint, pub changed_at: Stamp }
pub enum Durability    { Low, Medium, High }
pub enum Kind          { Input, Derived }
pub struct Spec        { pub name: str, pub version: u32 = 1, pub kind: Kind = .Derived, pub durability: Durability = .Low }
pub struct Key         { pub bytes: Vec<u8> }
pub struct Value       { pub bytes: Vec<u8> }
pub const STAMP_BASE: Stamp = Stamp { epoch: 0, seq: 0 }

pub enum Error {
    Cycle { path: Vec<QueryId> }
    Cancelled
    MissingInput { query: QueryId, key: Fingerprint }
    UnknownQuery { query: QueryId }
    DuplicateQuery { query: QueryId }
    BadValue { query: QueryId, why: str }
    Corrupt { at: u64, why: str }
    Io { why: str }
    Full { cap: u64 }
    Format { found: u32, want: u32 }
    Unimplemented            // only until R1 lands; no shipped path returns it
}

fn cicatrix.core.fingerprint(bytes: [u8]) -> Fingerprint
fn cicatrix.core.fingerprint_str(s: str) -> Fingerprint
fn cicatrix.core.Key.fingerprint(k: Key) -> Fingerprint
fn cicatrix.core.Key.new(move bytes: Vec<u8>) -> Key
fn cicatrix.core.Key.from_str(s: str) -> Key
fn cicatrix.core.Key.from_u64(v: u64) -> Key
fn cicatrix.core.Key.from_bytes(b: [u8]) -> Key
fn cicatrix.core.Value.new(move bytes: Vec<u8>) -> Value
fn cicatrix.core.Value.from_str(s: str) -> Value
fn cicatrix.core.Value.from_u64(v: u64) -> Value
fn cicatrix.core.Value.as_u64(v: Value) -> Option<u64>
fn cicatrix.core.Value.as_str(v: Value) -> Option<str>
fn cicatrix.core.encode_u64(v: u64) -> Vec<u8>          // little-endian 8 bytes
fn cicatrix.core.decode_u64(bytes: [u8]) -> Option<u64> // None unless exactly 8 bytes
```

Keys are encoded by the host: `str` keys are their UTF-8 bytes, `u64` keys are `encode_u64`. The two
namespaces are separate because the key fingerprint is taken over the encoded bytes.

### 5.2 `cicatrix.memo`

```blood
pub struct Entry {
    pub query: QueryId, pub key: Fingerprint, pub value: Vec<u8>, pub value_fp: Fingerprint,
    pub changed_at: Stamp, pub verified_at: Stamp, pub deps: Vec<Dep>,
    pub durability: Durability, pub executions: u32, pub dirty: bool,
}
pub struct Table { /* Map<Slot, Entry> */ }

fn cicatrix.memo.Entry.new(move query: QueryId, key: Fingerprint, move value: Vec<u8>, at: Stamp) -> Entry
fn cicatrix.memo.Entry.slot(e: Entry) -> Slot
fn cicatrix.memo.Table.new() -> Table
fn cicatrix.memo.Table.len(t: Table) -> u64
fn cicatrix.memo.Table.contains(t: Table, slot: Slot) -> bool
fn cicatrix.memo.Table.peek(t: Table, slot: Slot) -> Option<Entry>          // clone (caller owns)
fn cicatrix.memo.Table.take(mut t: Table, slot: Slot) -> Option<Entry>      // remove + hand over
fn cicatrix.memo.Table.put(mut t: Table, move e: Entry)
fn cicatrix.memo.Table.drop(mut t: Table, slot: Slot) -> bool
fn cicatrix.memo.Table.clear(mut t: Table)
fn cicatrix.memo.Table.slots(t: Table) -> Vec<Slot>
fn cicatrix.memo.Table.oldest(t: Table, n: u64) -> Vec<Slot>                // eviction candidates
fn cicatrix.memo.Table.evict(mut t: Table, cap: u64) -> u64                 // drops down to cap
```

`Table` has no `get_mut`: the engine mutates an entry by `take` → edit → `put`. `Entry.dirty` is set on
every mutation and cleared by a successful `disk.Store.put` (R7 flush).
`oldest` orders by `(durability, changed_at, value.len())` ascending — `Low` first, oldest first.

### 5.3 `cicatrix.graph`

```blood
pub struct Active { /* Vec<Slot> */ }
pub enum Decision { Fresh, Validate, Recompute }

fn cicatrix.graph.Active.new() -> Active
fn cicatrix.graph.Active.depth(a: Active) -> u64
fn cicatrix.graph.Active.top(a: Active) -> Option<Slot>
fn cicatrix.graph.Active.contains(a: Active, slot: Slot) -> bool
fn cicatrix.graph.Active.path(a: Active) -> Vec<QueryId>            // root first
fn cicatrix.graph.Active.enter(mut a: Active, slot: Slot) -> Result<u64, Error> // Err(Cycle { path })
fn cicatrix.graph.Active.leave(mut a: Active)
fn cicatrix.graph.decide(entry: Entry, now: Stamp) -> Decision
fn cicatrix.graph.dep_changed(dep: Dep, since: Stamp) -> bool       // dep.changed_at > since
fn cicatrix.graph.first_changed(deps: Vec<Dep>, since: Stamp) -> Option<Dep>
fn cicatrix.graph.stale_deps(deps: Vec<Dep>, since: Stamp) -> Vec<Dep>
```

### 5.4 `cicatrix.engine`

```blood
pub struct Options {
    pub dir: str = "", pub epoch: u64 = 0, pub max_entries: u64 = 0,
    pub event_capacity: u64 = 0, pub durability: Durability = .Low,
}
pub trait Query {
    fn spec() -> Spec;
    fn compute(db: Db, key: Key) -> Value fails { cicatrix.core.Error };
}
pub struct Runtime { .. }
pub struct Snapshot { .. }
pub struct Db { .. }

fn Runtime.new(opts: Options) -> Runtime fails { Error }
fn Runtime.declare<Q: Query>(mut rt: Runtime) -> QueryId fails { Error }   // duplicate (name, version) -> DuplicateQuery
fn Runtime.input(mut rt: Runtime, spec: Spec) -> QueryId fails { Error }   // spec.kind must be .Input
fn Runtime.set(mut rt: Runtime, id: QueryId, key: Key, value: Value) -> Stamp fails { Error }
fn Runtime.snapshot(rt: Runtime) -> Snapshot fails { Error }
fn Runtime.revision(rt: Runtime) -> Stamp
fn Runtime.cancel(rt: Runtime)
fn Runtime.len(rt: Runtime) -> u64
fn Runtime.find(rt: Runtime, name: str) -> Option<QueryId>                 // highest declared version
fn Runtime.stats(rt: Runtime) -> Stats
fn Runtime.events(rt: Runtime) -> Vec<Event>
fn Runtime.explain(rt: Runtime, id: QueryId, key: Key) -> Trace fails { Error }
fn Runtime.dot(rt: Runtime) -> str
fn Runtime.flush(mut rt: Runtime) -> u64 fails { Error }                   // 0 when memory-only
fn Runtime.close(move rt: Runtime) -> u64 fails { Error }

fn Snapshot.get<Q: Query>(snap: Snapshot, key: Key) -> Value fails { Error }
fn Snapshot.get_by(snap: Snapshot, id: QueryId, key: Key) -> Value fails { Error }
fn Snapshot.revision(snap: Snapshot) -> Stamp
fn Snapshot.is_cancelled(snap: Snapshot) -> bool

fn Db.get<Q: Query>(db: Db, key: Key) -> Value fails { Error }
fn Db.get_by(db: Db, id: QueryId, key: Key) -> Value fails { Error }
fn Db.revision(db: Db) -> Stamp
```

`Snapshot.get<Q>` is the only way a host invokes a derived query; `Snapshot.get_by` covers inputs and
id-addressed queries (the CLI, `explain`). Inside `Query.compute`, reads go through `Db.get` / `Db.get_by`.
`Runtime.set` fails `UnknownQuery` for an undeclared id, `BadValue` for an id declared `.Derived`.

### 5.5 `cicatrix.disk`

```blood
pub struct Options  { pub dir: str, pub max_entries: u64 = 0 }
pub struct Loaded   { pub entries: Vec<Entry>, pub corrupt: u64, pub skipped: u64, pub epoch: u64 }
pub struct VerifyReport { pub ok: u64, pub corrupt: u64, pub skipped: u64 }
pub struct GcReport { pub removed: u64, pub bytes: u64, pub dry_run: bool }
pub struct Store { .. }

fn cicatrix.disk.encode_record(e: Entry) -> Vec<u8>
fn cicatrix.disk.decode_record(bytes: [u8]) -> Option<Entry>
fn Store.open(opts: Options) -> Store fails { Error }
fn Store.dir(s: Store) -> str
fn Store.epoch(s: Store) -> u64
fn Store.count(s: Store) -> u64
fn Store.put(mut s: Store, e: Entry) -> () fails { Error }
fn Store.get(s: Store, slot: Slot) -> Option<Entry> fails { Error }
fn Store.remove(mut s: Store, slot: Slot) -> bool fails { Error }
fn Store.load_all(s: Store) -> Loaded fails { Error }
fn Store.verify(s: Store) -> VerifyReport fails { Error }
fn Store.gc(mut s: Store, max_entries: u64, dry_run: bool) -> GcReport fails { Error }
fn Store.path_of(s: Store, slot: Slot) -> str
```

### 5.6 `cicatrix.obs`

```blood
pub enum Event {
    WillExecute { query, key }, DidValidate { query, key, valid, at },
    DidExecute { query, key, changed, nanos, at }, DidCutoff { query, key, at },
    DidCancel { query, key }, Cycle { query, key }, DidEvict { query, key },
    Restored { entries, corrupt, skipped },
}
pub struct Stats { hits, misses, validations, executions, cutoffs, cancels, evictions, restored,
                   invalidations, cycles }
pub enum Reason { Cached, Computed, Cutoff, Invalidated, Input, Missing }
pub struct TraceDep { pub query: QueryId, pub key: Fingerprint, pub changed_at: Stamp, pub changed_since: bool }
pub struct Trace { pub query, pub key, pub value_fp, pub changed_at, pub verified_at,
                   pub durability, pub executions, pub reason, pub deps: Vec<TraceDep> }

fn cicatrix.obs.Stats.new() -> Stats
fn cicatrix.obs.render_event(e: Event) -> str
fn cicatrix.obs.render_trace(t: Trace) -> str
fn cicatrix.obs.render_stats(s: Stats) -> str
fn cicatrix.obs.dot(entries: Vec<Entry>) -> str         // Graphviz DOT
```

Counter semantics: `hits` = answered fresh without executing; `misses` = slots with no entry;
`validations` = entries proven valid by the dependency walk; `executions` = `compute` calls;
`cutoffs` = recomputations whose value fingerprint equalled the previous one; `invalidations` = entries
whose `changed_at` was set to the current revision; `cancels`, `cycles`, `evictions`, `restored` as named.

### 5.7 Facade

```blood
pub const cicatrix.VERSION: str = "0.1.0"
pub const cicatrix.FORMAT: u32 = 1
```

## 6. How a query is answered

Every `Snapshot.get` and `Db.get` funnels into one function, `fetch(slot, now)`:

```
fetch(slot, now):
    if active.contains(slot): return Err(Cycle { path: active.path() + [slot.query] })
    if snapshot.is_cancelled(): return Err(Cancelled)
    entry = table.peek(slot)
    if entry is None:                          # miss
        stats.misses += 1
        return execute(slot, now)
    if entry.verified_at == now:               # fresh
        stats.hits += 1
        return Ok(entry.value)
    # suspect -> validate (Decision.Validate), or recompute if it has no deps (Decision.Recompute)
    since = entry.verified_at
    for dep in entry.deps:
        if dep.changed_at > since: return execute(slot, now)
        _ = fetch(slot(dep), now)              # refreshes the dependency (and may deep-validate)
        if dep.changed_at > since: return execute(slot, now)
    # every dependency unchanged after `since`
    entry.verified_at = now ; entry.dirty = true ; table.put(entry)
    stats.validations += 1 ; emit DidValidate { valid: true }
    return Ok(entry.value)
```

`execute(slot, now)`:

```
execute(slot, now):
    stats.executions += 1 ; emit WillExecute
    active.enter(slot)?                        # may Err(Cycle)
    frame = Deps.new()
    value = Q.compute(Db(frame), decode(key))? # every Db.get appends to frame
    active.leave()
    fp = fingerprint(value)
    old = table.take(slot)
    match old:
        Some(old) if old.value_fp == fp:       # early cutoff
            old.value = value ; old.deps = frame ; old.verified_at = now ; old.executions += 1
            old.dirty = true ; table.put(old)
            stats.cutoffs += 1 ; emit DidCutoff
        _:
            e = Entry.new(slot.query, slot.key, value, at: now)      # changed_at = verified_at = now
            e.deps = frame ; e.durability = spec.durability ; table.put(e)
            stats.invalidations += 1 ; emit DidExecute { changed: true }
    return Ok(value)
```

Worked example — the diamond that early cutoff is for:

```text
source("a") ──▶ tokens ──▶ names ──▶ types ──▶ diagnostics
                 └────────▶ doc ────┘
```

`Runtime.set(source, "a", "x // note")` bumps the revision. `diagnostics` is suspect; validating it walks
`types` → `names` → `tokens` (re-executed, value changed) and `doc` (re-executed, value **unchanged** →
cutoff). `types` recomputes from the new `names` and gets the same fingerprint → `types.changed_at` stays
behind → `diagnostics` validates without executing. Two executions, not four.

## 7. Writes, revisions, cancellation

```
set(id, key, value):
    if id is not declared: Err(UnknownQuery)
    if id.kind != .Input: Err(BadValue)
    fp = fingerprint(value)
    old = table.peek(slot(id, key))
    if old is Some and old.value_fp == fp: return Ok(revision)      # I3: no-op, no bump
    seq = revision.seq + 1
    at = Stamp { epoch, seq }
    e = Entry.new(id, key, value, at) ; e.verified_at = at ; e.durability = spec.durability
    table.put(e) ; revision = at
    return Ok(at)
```

- `Snapshot.revision` is the revision when the snapshot was issued; snapshots outlive later writes
  (a snapshot keeps reading its own revision; newer revisions only become visible to newer snapshots).
- `Runtime.cancel()` sets the runtime's `cancel_floor = revision`; every existing snapshot has
  `issued_at <= cancel_floor` and answers `is_cancelled() == true`. Checkpoints: function entry, after
  `active.enter`, after each `compute` return and after each nested `fetch`. Cancelled work writes no entry.
- `Runtime.set` on a new revision is what wakes a language server: old snapshots keep serving, new
  snapshots see the edit.

## 8. Concurrency model

v0.1 contract (R5):

- A `Snapshot` is shareable: `std.sync.Shared<cicatrix.engine.Core>` (or an equivalent handle) gives every
  fiber a view of the same memo table and event ring, pinned to its revision.
- **Single flight** (I13): the table carries an in-flight marker per slot (`WaitFlag`). The first fiber to
  miss marks the slot, computes, stores, and notifies; concurrent callers on the same revision wait and
  read the stored entry. A waiter that is cancelled returns `Error.Cancelled`.
- **Isolation**: a computation only ever sees its snapshot's revision; two snapshots at different revisions
  may compute the same slot — the later one overwrites only if its `changed_at` is newer.
- `blood test --engine vm` runs tasks on deterministic fibers: every gate that forks must pass under both
  the VM engine and the native `PoolTasks`.
- No query may take a lock across a nested query; the active stack is per-executing-fiber, not global.

## 9. Durability — the CIC1 store

Directory layout:

```text
<dir>/
  manifest                      text: "cicatrix-store 1\nepoch <u64>\n"
  entries/<xx>/<digest>.entry   one record per slot (xx = first byte of the digest, lower hex)
  tmp/                          staging for atomic replace
```

`<digest> = hex(BLAKE3(name || 0x00 || version_le32 || key_fp))[0..32]` — unique per slot, independent of
the epoch. Records are replaced atomically: write `tmp/<digest>`, then rename over the entry path.

CIC1 record, **little-endian**, no padding:

| Offset | Size | Field |
|---|---|---|
| 0 | 4 | magic `C I C 1` |
| 4 | 4 | format `u32` (= `cicatrix.FORMAT`) |
| 8 | 2 | `name_len` (`u16`) |
| 10 | `name_len` | query name, UTF-8 |
| — | 4 | `version` (`u32`) |
| — | 32 | `key` fingerprint |
| — | 32 | `value_fp` |
| — | 8+8 | `changed_at.epoch`, `changed_at.seq` |
| — | 8+8 | `verified_at.epoch`, `verified_at.seq` |
| — | 8 | `value_len` (`u64`) |
| — | `value_len` | value bytes |
| — | 1 | `durability` (`0` Low, `1` Medium, `2` High) |
| — | 4 | `executions` (`u32`) |
| — | 4 | `dep_count` (`u32`) |
| — | ×`dep_count` | 2 + name + 4 + 32 + 8+8: `name_len`, name, `version`, key, `changed_at` |
| — | 32 | `BLAKE3` over every preceding byte (trailer) |

Decoding rules (I10):

- trailer mismatch, wrong magic, truncated body, trailing bytes, unknown durability or absurd lengths →
  `decode_record` returns `.None`; the sweep counts `corrupt += 1`.
- format `< cicatrix.FORMAT` → `skipped += 1` (readable but foreign to this build; the sweep continues).
- format `> cicatrix.FORMAT` → `corrupt += 1` (written by a newer build, do not guess).

Epochs and restore (I11):

1. `Store.open` reads the manifest (creating it on first use) and returns its `epoch`.
2. `Runtime.new(Options { dir, epoch: 0 })` sets `epoch = store.epoch + 1`; an explicit `epoch > 0`
   is used as given. The store manifest is rewritten with the new epoch on the first `put`.
3. `Runtime.new` calls `Store.load_all`, inserts entries with `verified_at = Stamp.BASE` (keeping their
   `changed_at`, `deps`, `executions` with `dirty = false`), and records `Restored { entries, corrupt, skipped }`.
4. Because every restored `verified_at` is `STAMP_BASE`, the first query of each restored slot validates
   its dependencies and recomputes only what moved since the store was written.
5. `Runtime.flush` writes every `dirty` entry (`Store.put`), clears `dirty`, returns the count. When
   `Options.max_entries > 0`, `flush` first evicts down to the cap (`Table.evict`, emitting `DidEvict`).
6. Store GC (`cicatrix gc`) removes entries by priority: `High` kept longest; within a tier the smallest
   `changed_at` goes first. `dry_run` reports without unlinking.

## 10. Observability

- The event ring keeps the last `Options.event_capacity` events (`0` = off, memory stays flat whatever the
  workload). `Runtime.events()` returns them oldest-first.
- `Runtime.explain(id, key)` returns a `Trace` for a present slot: its stamps, value fingerprint,
  executions, a `Reason` (`.Cached` when `verified_at == revision`, `.Input` for inputs, `.Cutoff` when the
  last event was a cutoff, `.Computed` otherwise, `.Missing` when the slot is absent) and one `TraceDep`
  per dependency with `changed_since = dep.changed_at > entry.verified_at`.
- `render_event` prints one line: `kind query#version key8 nanos=.. at=epoch.seq` (a `key8` is the first 8
  hex chars of the fingerprint). `render_stats` prints `name count` per counter.
  `render_trace` prints the header, the reason, then `  dep query#version key8 at=.. changed=true|false`.
- `Runtime.dot()` renders every present slot and its dependency edges:

```dot
digraph cicatrix {
  "name#1:a1b2c3d4" [label="name#1\na1b2c3d4"];
  "name#1:a1b2c3d4" -> "tokens#1:ff001122";
}
```

## 11. CLI — `cicatrix`

Built from `cli/` (`blood build cli -o cicatrix`), exit codes `0` ok, `1` runtime error, `2` usage,
`3` corruption found.

| Command | Behaviour |
|---|---|
| `cicatrix version` | prints `cicatrix <VERSION> format <FORMAT>` |
| `cicatrix inspect <dir>` | count, bytes on disk, epoch, format; `empty` when no store exists |
| `cicatrix list <dir> [--query <name>] [--limit <n>]` | one line per entry: `query#version key8 changed_at value_len executions durability` |
| `cicatrix verify <dir>` | checksum sweep; prints `ok <n> corrupt <n> skipped <n>`; exits `3` if corrupt > 0 |
| `cicatrix gc <dir> [--max-entries <n>] [--dry-run]` | eviction sweep; prints `removed <n> bytes <n>` |
| `cicatrix explain <dir> <query> <key8-or-full-hex>` | the stored trace of one entry (reason, deps) |
| `cicatrix dot <dir>` | the dependency graph of the store as Graphviz DOT on stdout |

Every command reads only the store directory; none needs a `Runtime`. A missing directory is an `inspect`
of `empty` or an error for the others, never a trap.

## 12. Benchmarks and SLO targets

Measured on the 10-core arm64 development host (`bench/`, evidence in `evidence/G10.md` and
`evidence/G13.md`); each target is a gate threshold copied from `slo.toml`, not an aspiration. The
revisions in ADR-001..005 are the only accepted deviations:

| Id | Workload | Size | Target |
|---|---|---|---|
| B1 | warm hits: one 1000-entry table, 1000000 `Snapshot.get` calls at a fresh revision | 1000 slots, 1000000 calls | ≤ 400 ns/hit (≥ 2.5M hits/s) median of 5 runs (ADR-005), ≤ 1 alloc per hit (`@budget(max_heap_allocs: 1)`, ADR-001) |
| B2 | linear chain `q[i] = q[i-1] + 1` over one input, cold build | 10000 queries | ≤ 50 ms (≤ 5 µs/query) |
| B3 | 8 levels of the binary diamond with early cutoff: 1 input edit, re-query the root | 8 levels, 511 nodes | ≤ 8 executions, ≥ 1 cutoff |
| B4 | 1000 chains × 100 = 100000-query graph, 1 input edit, re-query every root | 1000 chains, 100000 nodes | ≤ 500 executions (≤ 0.5 % of cold), ≥ 99.5 % hits |
| B5 | 8 independent 5000-query chains across 8 fibers vs 1 fiber | 8 fibers, 5000 per chain | wall-clock speedup ≥ 2.5× on an ≥ 8-core host (ADR-004) |
| B6 | restore a 10000-entry store, query 1000 roots | 10000 entries, 1000 roots | restore ≤ 300 ms (ADR-003), executions ≤ 1 % of a cold run |
| B7 | cycle detection: re-enter a slot 100 frames deep | depth 100 | `Error.Cycle` returned in ≤ 300 µs (ADR-002) |

Bench harness rules: `cicatrix.bench.run(Workload)` measures one workload `iters` times,
`cicatrix.bench.report()` prints `<id> iters=<n> nanos=<n> per=<n>` for every workload, and the gate
recomputes the SLO from `slo.toml` (flat `key = value`). B1, B5 and B7 run one discarded warm-up pass
followed by the median of `TIMING_RUNS = 5` passes; their outcomes also expose min/max so the gates
assert the median rather than a single jittery sample (R17).

## 13. Error taxonomy

| Variant | Raised when | Recovered by |
|---|---|---|
| `Cycle { path }` | `Active.enter` sees a slot already on the stack | host breaks the recursive query |
| `Cancelled` | a checkpoint sees `Snapshot.is_cancelled()` | host drops the snapshot, retries at the new revision |
| `MissingInput { query, key }` | a read reaches an input slot that was never `set` | host seeds the input |
| `UnknownQuery { query }` | an id passed to `set` / `get_by` / `explain` is not declared | host bug |
| `DuplicateQuery { query }` | two declarations share `(name, version)` | host bug |
| `BadValue { query, why }` | `set` on a derived query, or bytes that fail the codec | host bug |
| `Corrupt { at, why }` | a record fails checksum/magic/length | sweep ignores it and counts it |
| `Io { why }` | filesystem I/O failure | host reports it |
| `Full { cap }` | store or table refused a write at its cap | raise `max_entries` or GC |
| `Format { found, want }` | a store or record format this build cannot read | upgrade cicatrix |
| `Unimplemented` | temporary skeleton state, never returned once a row is `done` | — |

## 14. Deferred (not in v0.1)

- Per-query budgets inside the engine (allocation accounting beyond the B1 `@budget` probe).
- A `pkg/verify` proof object for the validation decision (the model oracle in R12 is the evidence).

Shipped after the first draft: one-file graph serialization and restore (the `CICX` index, R20), a
cross-process store lock with stale reclaim (R22, ADR-006), and per-call cancellation tokens
(`Runtime.token`, `Snapshot.get_with_token`, R21).
