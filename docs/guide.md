# cicatrix — host guide

This guide is the usage path through the shipped API: a host declares inputs and queries, drives them
through revision-pinned snapshots, persists memos with a durable runtime, inspects why an entry has its
value, and audits the store from the CLI. The frozen contract — types, invariants, SLOs — is
[ARCHITECTURE.md](../ARCHITECTURE.md); every symbol quoted here exists in the tree.

## 1. Depend on the engine

A host package adds the engine (and `cicatrix.disk` only if it opens the store directly). The engine reads
and writes the durable store through `std.sys.Fs`, so the dependency and the caller need that capability:

```blood
Dep { name: "cicatrix.engine", caps: [.Fs] }
```

Every host function that calls `Runtime.new`, `Runtime.flush` or `Runtime.close` declares
`needs { std.sys.Fs }`; tests can `provide { std.sys.MemFs }` when the runtime is memory-only.

## 2. Declare inputs and queries

- An **input** is declared with `Runtime.input(mut rt, Spec { name, version, kind: .Input, durability })`.
  Its `QueryId` is `(name, version)`; the host writes it with `Runtime.set`.
- A **derived query** is a type implementing `cicatrix.engine.Query`. `spec()` declares its identity and
  durability; `compute(db, key)` returns the encoded `Value` and reads dependencies through `db`.
  Register it with `Runtime.declare<Q>(mut rt)`.

The worked graph is `source` (input) → `source_len` → `double_len`:

```blood
namespace host

/// Derived query: reads the `source` input and memoizes its byte length.
struct SourceLen {}

impl cicatrix.engine.Query for SourceLen {
    fn spec() -> cicatrix.core.Spec {
        cicatrix.core.Spec { name: "source_len", version: 1u32, kind: .Derived, durability: .Low }
    }

    fn compute(db: cicatrix.engine.Db, key: cicatrix.core.Key) -> cicatrix.core.Value fails { cicatrix.core.Error } {
        let src: cicatrix.core.Value = cicatrix.engine.Db.get_by(
            db,
            cicatrix.core.QueryId { name: "source", version: 1u32 },
            key,
        )?
        match cicatrix.core.Value.as_str(src) {
            .Some(s) => cicatrix.core.Value.from_u64(s.len()),
            .None => cicatrix.core.Value.from_u64(0u64),
        }
    }
}

/// Derived query: reads another query by its Rust-visible type with `Db.get<Q>`.
struct DoubleLen {}

impl cicatrix.engine.Query for DoubleLen {
    fn spec() -> cicatrix.core.Spec {
        cicatrix.core.Spec { name: "double_len", version: 1u32, kind: .Derived, durability: .Low }
    }

    fn compute(db: cicatrix.engine.Db, key: cicatrix.core.Key) -> cicatrix.core.Value fails { cicatrix.core.Error } {
        let v: cicatrix.core.Value = cicatrix.engine.Db.get<SourceLen>(db, key)?
        let n: u64 = cicatrix.core.Value.as_u64(v) ?? 0u64
        cicatrix.core.Value.from_u64(n * 2u64)
    }
}

priv fn close_snap(move snap: cicatrix.engine.Snapshot) {
    cicatrix.engine.Snapshot.close(move snap)
}

priv fn close_rt(move rt: cicatrix.engine.Runtime) needs { std.sys.Fs } {
    let _ = try { cicatrix.engine.Runtime.close(move rt)? } catch { e => { let _ = e; 0u64 } }
}
```

Keys are encoded by the host: `Key.from_str` for text keys, `Key.from_u64` for integer keys, and
`Value.from_str` / `Value.from_u64` for values. `Db.get<Q>` records a dependency edge for every read; a
read of an input that was never `set` fails `Error.MissingInput`.

## 3. Write inputs and run the snapshot loop

`Runtime.set(mut rt, id, key, value)` records an input write and returns the new `Stamp`. A write whose
value fingerprint matches the stored one is a no-op and returns the current stamp (invariant I3). To answer
queries, pin a snapshot with `Runtime.snapshot(rt)`; every read through that snapshot sees exactly the
revision it was issued at, even after later writes.

```blood
pub fn run_once() -> u64 needs { std.sys.Fs } fails { cicatrix.core.Error } {
    let rt: cicatrix.engine.Runtime = cicatrix.engine.Runtime.new(cicatrix.engine.Options { event_capacity: 1024u64 })?
    defer close_rt(move rt)
    let source: cicatrix.core.QueryId = cicatrix.engine.Runtime.input(mut rt, cicatrix.core.Spec {
        name: "source", version: 1u32, kind: .Input, durability: .Low,
    })?
    let _ = cicatrix.engine.Runtime.declare<SourceLen>(mut rt)?
    let _ = cicatrix.engine.Runtime.declare<DoubleLen>(mut rt)?
    let key: cicatrix.core.Key = cicatrix.core.Key.from_str("a.bf")
    let _ = cicatrix.engine.Runtime.set(mut rt, source, key.clone(), cicatrix.core.Value.from_str("fn alpha() {}"))?

    let snap: cicatrix.engine.Snapshot = cicatrix.engine.Runtime.snapshot(rt)?
    defer close_snap(move snap)
    let out: cicatrix.core.Value = cicatrix.engine.Snapshot.get<DoubleLen>(snap, key)?
    cicatrix.core.Value.as_u64(out) ?? 0u64
}
```

The host edit loop keeps serving the old revision while the new one settles:

```blood
pub fn edit_loop() -> u64 needs { std.sys.Fs } fails { cicatrix.core.Error } {
    let rt: cicatrix.engine.Runtime = cicatrix.engine.Runtime.new(cicatrix.engine.Options { event_capacity: 1024u64 })?
    defer close_rt(move rt)
    let source: cicatrix.core.QueryId = cicatrix.engine.Runtime.input(mut rt, cicatrix.core.Spec {
        name: "source", version: 1u32, kind: .Input, durability: .Low,
    })?
    let _ = cicatrix.engine.Runtime.declare<SourceLen>(mut rt)?
    let key: cicatrix.core.Key = cicatrix.core.Key.from_str("a.bf")
    let _ = cicatrix.engine.Runtime.set(mut rt, source, key.clone(), cicatrix.core.Value.from_str("fn alpha() {}"))?

    let before: cicatrix.engine.Snapshot = cicatrix.engine.Runtime.snapshot(rt)?
    defer close_snap(move before)
    let old: cicatrix.core.Value = cicatrix.engine.Snapshot.get<SourceLen>(before, key.clone())?
    let old_n: u64 = cicatrix.core.Value.as_u64(old) ?? 0u64

    let _ = cicatrix.engine.Runtime.set(mut rt, source, key.clone(), cicatrix.core.Value.from_str("fn alpha(x: Int) {}"))?
    let after: cicatrix.engine.Snapshot = cicatrix.engine.Runtime.snapshot(rt)?
    defer close_snap(move after)
    let new: cicatrix.core.Value = cicatrix.engine.Snapshot.get<SourceLen>(after, key)?
    let new_n: u64 = cicatrix.core.Value.as_u64(new) ?? 0u64
    if new_n >= old_n { new_n } else { old_n }
}
```

Rules of thumb:

- `Snapshot.get<Q>(snap, key)` is the normal derived entry point; `Snapshot.get_by(snap, id, key)` covers
  inputs and id-addressed reads (the CLI, `explain`).
- Close every snapshot with `Snapshot.close(move snap)`; close the runtime with `Runtime.close(move rt)`.
- `Runtime.revision(rt)` and `Snapshot.revision(snap)` return the current/pinned `Stamp`;
  `Runtime.cancel(rt)` marks snapshots at or before the current revision cancelled, so their next
  checkpoint returns `Error.Cancelled` and writes no memo entry.
- For concurrent readers, `Runtime.shared_snapshot(rt)` returns a `SharedSnapshot` with `get`, `get_by`,
  `stats`, `len`, `revision`, `is_cancelled` and `close`; it can be shared across fibers, and single
  flight guarantees one `compute` per slot and revision.

## 4. Durable runtime

Give `Runtime.new` a directory and the runtime opens the CIC1 store, raises the store epoch, and restores
every valid record unverified so the first query validates it at the new revision:

```blood
pub fn durable_open(dir: str) -> u64 needs { std.sys.Fs } fails { cicatrix.core.Error } {
    let rt: cicatrix.engine.Runtime = cicatrix.engine.Runtime.new(cicatrix.engine.Options {
        dir: dir.clone(), max_entries: 0u64, event_capacity: 4096u64,
    })?
    defer close_rt(move rt)
    let source: cicatrix.core.QueryId = cicatrix.engine.Runtime.input(mut rt, cicatrix.core.Spec {
        name: "source", version: 1u32, kind: .Input, durability: .Low,
    })?
    let _ = cicatrix.engine.Runtime.declare<SourceLen>(mut rt)?
    let key: cicatrix.core.Key = cicatrix.core.Key.from_str("a.bf")
    let _ = cicatrix.engine.Runtime.set(mut rt, source, key.clone(), cicatrix.core.Value.from_str("fn a() {}"))?
    let snap: cicatrix.engine.Snapshot = cicatrix.engine.Runtime.snapshot(rt)?
    defer close_snap(move snap)
    let v: cicatrix.core.Value = cicatrix.engine.Snapshot.get<SourceLen>(snap, key)?
    let n: u64 = cicatrix.core.Value.as_u64(v) ?? 0u64

    let flushed: u64 = cicatrix.engine.Runtime.flush(mut rt)?
    let _ = flushed
    n
}
```

- `Runtime.flush(mut rt)` writes every dirty entry and returns the count (0 for a memory-only runtime).
- `Runtime.close(move rt)` flushes and releases the store; the store stays valid on disk.
- Reopening the same `dir` restores the entries, emits `Event.Restored { entries, corrupt, skipped }`, and
  re-executes only the queries whose dependencies actually moved since the store was written.
- `Options.max_entries > 0` bounds the runtime: `flush` evicts down to that cap
  (`Event.DidEvict`). `Options.epoch > 0` pins the stored epoch instead of incrementing it.
- Durable entries that fail checksum, magic, format or length are ignored and counted as `corrupt`; a
  record from an older format is counted as `skipped` (invariant I10). Never trust a partially decoded
  entry.

## 5. Explain, events and stats

After a snapshot has run, ask the runtime why a slot holds its value:

```blood
pub fn explain_once(rt: cicatrix.engine.Runtime) -> str fails { cicatrix.core.Error } {
    let id: cicatrix.core.QueryId = cicatrix.core.QueryId { name: "double_len", version: 1u32 }
    let key: cicatrix.core.Key = cicatrix.core.Key.from_str("a.bf")
    let trace: cicatrix.obs.Trace = cicatrix.engine.Runtime.explain(rt, id, key)?
    cicatrix.obs.render_trace(trace)
}
```

- `Runtime.explain(rt, id, key)` returns a `cicatrix.obs.Trace`: its stamps, `value_fp`, `executions`, a
  `cicatrix.obs.Reason` (`.Input`, `.Cached`, `.Cutoff`, `.Computed` or `.Missing`) and one
  `cicatrix.obs.TraceDep` per dependency with `changed_since`.
- `Runtime.stats(rt)` returns `cicatrix.obs.Stats`; `cicatrix.obs.render_stats(stats)` prints one
  `name count` line per counter (`hits`, `misses`, `validations`, `executions`, `cutoffs`, `cancels`,
  `evictions`, `restored`, `invalidations`, `cycles`).
- `Runtime.events(rt)` returns the ring oldest-first, bounded by `Options.event_capacity` (0 disables it).
  `cicatrix.obs.render_event(event)` prints one line per `Event` (`WillExecute`, `DidValidate`,
  `DidExecute`, `DidCutoff`, `DidCancel`, `Cycle`, `DidEvict`, `Restored`).
- `Runtime.dot(rt)` returns Graphviz DOT for every present slot and its dependency edges. Standalone
  rendering of a stored record set is `cicatrix.obs.dot(entries)`.
- A rebuilt trace can be rendered with `cicatrix.obs.render_trace(trace)`; the CLI's `explain` command
  produces the same line from a stored entry.

## 6. CLI tour

Build the binary, then point it at a store directory produced by a durable runtime:

```sh
blood build cli -o cicatrix
./cicatrix version
./cicatrix inspect /path/to/store
./cicatrix list /path/to/store
./cicatrix list /path/to/store --query source --limit 10
./cicatrix verify /path/to/store
./cicatrix gc /path/to/store --max-entries 1000 --dry-run
./cicatrix explain /path/to/store source 5f3a1c2b
./cicatrix dot /path/to/store
```

| Command | Output / behaviour |
|---|---|
| `version` | `cicatrix 0.1.0 format 1` |
| `inspect <dir>` | `count`, `bytes`, `epoch`, `format` lines; `empty` when no store exists |
| `list <dir> [--query <name>] [--limit <n>]` | one line per entry: `query#version key8 changed_at value_len executions durability` |
| `verify <dir>` | `ok <n> corrupt <n> skipped <n>`; exits `3` when `corrupt > 0` |
| `gc <dir> [--max-entries <n>] [--dry-run]` | `removed <n> bytes <n>` |
| `explain <dir> <query> <key8-or-full-hex>` | the stored trace (reason and deps); `key8` is the first 8 hex chars of the key fingerprint |
| `dot <dir>` | Graphviz DOT for the store on stdout |

Exit codes are `0` ok, `1` runtime error (missing store/entry, I/O), `2` usage error, `3` corruption found.
Every command reads only the store directory and needs no `Runtime`. The same dispatch is available in
process as `cicatrix.cli.run(args: [str]) -> Outcome needs { std.sys.Fs }`, with fields `output`,
`diagnostics` and `exit_code`.

## 7. Errors and capabilities

Library failures are variants of `cicatrix.core.Error`: `Cycle { path }`, `Cancelled`,
`MissingInput { query, key }`, `UnknownQuery { query }`, `DuplicateQuery { query }`,
`BadValue { query, why }`, `Corrupt { at, why }`, `Io { why }`, `Full { cap }`,
`Format { found, want }`. There is no trap and no `Error.Unimplemented` on a shipped path.

- A cycle returns `Error.Cycle` with the path that closes it (invariant I8); the active stack is restored.
- Reading an input that was never set returns `Error.MissingInput`; seed it with `Runtime.set`.
- `Runtime.set` returns `Error.UnknownQuery` for an undeclared id and `Error.BadValue` for a derived id.
- A cancelled snapshot returns `Error.Cancelled` at its next checkpoint and writes no partial memo.

For the exact algorithm, invariants and CIC1 byte layout, read [ARCHITECTURE.md](../ARCHITECTURE.md); for
the SLO budgets and their ADRs, see section 12 there and [docs/decisions/](decisions/).
