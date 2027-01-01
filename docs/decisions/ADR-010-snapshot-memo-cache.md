# ADR-010 — per-snapshot memo cache on the hit path

## Problem

A warm `Snapshot.get` / `Snapshot.get_u64` hit still takes the shard lock and the full top-cell
probe (~99 ns/hit quiet host, against salsa's ~6 ns). Safe Blood cannot read a shard payload
without the mutex, so the shard lock cannot be removed from the shared table. What the snapshot
already pins is stronger than a revision number: every answer for a query and key at that
snapshot's revision is immutable for the snapshot's lifetime. A snapshot can therefore memoize
the answers it has already validated and serve a repeat call without touching the shard.

## Change

- `Snapshot` and `SharedSnapshot` carry a private, fixed-size cache:
  `1024 sets × 2 ways = 2048 slots`, direct-mapped by the cell hash, replaced by insertion
  order (`seq`, no wall clock). Each slot stores the query tag/name/version, the key (canonical
  u64 or key bytes), and the owned value bytes. Values over 256 bytes and keys over 256 bytes
  are not cached. A cache is allocated empty per snapshot; there is no growth.
- On a call, the cache is consulted after the declared-query check and before `top_hit*`. A hit
  copies the cached value into the returned `Value` and increments the runtime's hit counter
  without taking any shard lock. A miss runs the normal path unchanged and stores the returned
  result once the normal path has produced it. The store adds one key/value copy on the slow
  path; nothing else on the slow path changes.
- Isolation: entries are only built from results the normal path returned at this snapshot's
  revision. A later input write, eviction or early cutoff cannot make a snapshot observe a
  later revision (the engine resolves its old revision through history), and the cached answer
  is that same revision-local answer. A write/eviction between snapshots leaves the old
  snapshot's cached answer unchanged; a new snapshot starts with an empty cache and recomputes.
- Cancellation: when the runtime cancel flag is set, the cache is bypassed and the normal path
  decides `Cancelled` vs. a fresh-revision answer. Token-carrying calls
  (`get_with_token` / `get_by_with_token`) bypass the cache so a cancelled token always fails.
- Stats and events: a snapshot-cache hit is a hit and increments `stats.hits` (via a
  runtime-level atomic counter that `Runtime.stats` adds in), so counters cannot lie. A normal
  warm hit emits no event; a snapshot-cache hit also emits no event, so event order and the
  trace are unchanged. Cache misses are not counted as misses; a miss falls through to the
  normal path, which counts exactly as before.

No public signature changes; the cache is private snapshot state and the additive API is
unchanged (ADR-001's one-Value floor still holds).

## Consumer

`cicatrix.engine` `Snapshot.get`, `get_u64`, `get_by`, and the matching `SharedSnapshot` entry
points; `cicatrix.bench` B1 (1M hits over 1000 entries on one snapshot) benefits whenever the
same query+key repeats within a snapshot. Gates G10 gain interop, write-between-snapshots,
eviction-between-snapshots, cache-boundary and cache-hit allocation cases.

## Consequences

- B1 with repeated keys serves most hits from the snapshot cache; distinct-key traffic and
  cross-snapshot traffic see the normal path plus one bounded store per miss.
- The cache costs ~150 KiB per snapshot object that is used, plus at most one key and value
  copy per cached miss; it is fixed-size and cannot grow with the workload.
- Every host that keeps a snapshot across repeated reads gets the same benefit; hosts that
  create a new snapshot per read see only the extra store cost.
