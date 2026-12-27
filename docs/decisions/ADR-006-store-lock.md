# ADR-006 — store lock (`<dir>/lock`)

## Problem

Two runtimes opening the same store directory can race on `entries/`, `manifest` and `index`.
R22 requires an exclusive owner lock taken by `Store.open`, released by `Store.close` (and the
`Runtime.close` path), with stale-lock recovery, while the CLI read-only commands (`inspect`, `list`,
`verify`, `dot`, `explain`) keep working against a locked store.

## Change

- `Store.open` atomically creates `<dir>/lock` (`OpenHow.ReadWriteCreateNew`) with a small text body:
  `cicatrix-lock 1\nepoch <u64>\nowner <u64>\nusers <u64>\n`.
  - `epoch` is the manifest epoch the owner opened at; when the owner writes a newer manifest epoch (`Store.put`
    with `manifest_dirty`), the owned lock's epoch is advanced to match so a live owner stays current.
  - `owner` is the process identity from `std.sys.Fs.temp_seed` (real pid on host filesystems, `0` on virtual
    filesystems). Same-process opens are reentrant and counted in `users`; a different owner is contention and
    fails with `cicatrix.core.Error.Io { why: "store is locked" }`.
  - A lock whose `epoch` is older than the store's manifest epoch is stale: it is removed and reclaimed.
- Additive disk entry points: `Store.close(move s)` releases the lock (decrementing `users`, removing the file
  on the last handle); `Store.open_read_only(options)` opens without taking the lock; `Store.open_owner` exposes
  the process identity used for tests.
- Frozen `Store.open`/`Store.put`/`Store.load_all`/`Store.verify`/`Store.gc` signatures are unchanged.
- `Runtime.close` calls `Store.close` after the final flush so the lock is released on the runtime close path.
- CLI read-only commands are switched to `Store.open_read_only`; `gc` keeps the exclusive `Store.open`.

## Consumer

`cicatrix.engine.Runtime.new`/`Runtime.close` and `cicatrix.cli` read-only subcommands. Gate G22 in
`gates/g22.blood` covers acquisition, contention, stale reclaim, release, reopen and the read-only CLI path.
