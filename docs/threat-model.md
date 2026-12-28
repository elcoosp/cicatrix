# Threat model

cicatrix is an in-process memoization engine with one durable artifact: a **store directory** on the
local filesystem (`<dir>/manifest`, `<dir>/lock`, `<dir>/index`, `<dir>/entries/<2 hex>/<digest>.entry`,
scratch under `<dir>/tmp`). This document states what is trusted, what is not, what an attacker who
controls the untrusted parts can do, and what the code does about it. It is the reference for
[SECURITY.md](../SECURITY.md).

## 1. Assets

| Asset | Why it matters |
|---|---|
| Process memory of the host (compiler, language server, build tool) | A decoder bug is a crash or memory blow-out in someone else's long-lived process |
| Correctness of computed values | A tampered cache entry served as a memo hit is a wrong compile result |
| Files outside the store root | The engine writes records, an index, a manifest, a lock and tmp files — it must never write elsewhere |
| Availability of the host | A hostile record must not cause an unbounded allocation or an infinite loop |

## 2. Trust boundaries

| Input | Trusted? | Notes |
|---|---|---|
| Query values computed in-process | Trusted | They come from the host's own `compute` |
| Program arguments to `cicatrix` CLI | Semi-trusted | Only a `--dir` path and subcommand names; parsed, not evaluated |
| A store directory on disk | **Untrusted** | May be truncated, partially written, produced by another version, synced from elsewhere, or crafted |
| The Blood runtime / stdlib | Trusted | Out of scope |

Threat actor: someone who can place bytes in the store directory (a shared build cache, a tarball
shipped with a repo, a partially-written cache from a crashed run) but who does not run code in the
process.

## 3. Attack surface — every parser, decoder and size limit

| Where | Parses | Bounds enforced | On failure |
|---|---|---|---|
| `disk/disk.blood:checked_format` | magic, format word, BLAKE3 trailer | `MIN_RECORD_LEN ≤ len ≤ MAX_RECORD_BYTES` (64 MiB) before any hash or field read | `.None` |
| `disk/disk.blood:parse_current` | query name, version, key/value fingerprints, stamps, value bytes, durability, execution count, dependency list | every `u16`/`u32`/`u64` length is compared with `end - pos` before slicing; the cursor must land exactly on `end` | `.None`, never a partial entry |
| `disk/disk.blood:classify_record` | the same bytes, for sweeps | same | `.Corrupt` / `.Skipped` (older format), counted |
| `disk/disk.blood:try_load_index` | packed `CICX` index | file-trailer checksum first; `record_count` bounded by `(end - header) / 8`; `corrupt + skipped ≤ total_files`; each record length bounded by the remaining bytes; each embedded record re-decoded through `decode_record` | `.None`, falls back to the sweep |
| `disk/disk.blood:read_manifest` | `cicatrix-store <n>` header + `epoch <n>` line | exact header match, `parse_u64` | named `Error.Corrupt` / `Error.Format` |
| `disk/disk.blood:lock body` | epoch, owner, reentrant user count | integers only, `parse_u64`; a malformed lock is stale-eligible | reclaimed by the next opener |
| `disk/disk.blood:Store.path_of`, `tmp_dir` | — | the leaf is the hex of a BLAKE3 fingerprint of a slot; no field read from disk ever reaches a path | n/a |
| `core/core.blood:decode_u64` | 8 bytes | exact length | `.None` |
| `cli/main.blood` | argv | subcommand whitelist, integer arguments parsed | non-zero exit, message on stderr |

Other size limits that are policy, not parsing: `Options.event_capacity` bounds the event ring
(0 disables it), `Options.max_entries` bounds retention on open and gc (0 = unbounded), and
`Store.gc` sweeps to `max_entries` by (durability, changed_at, path) order — deterministic.

## 4. What the engine guarantees, and what it does not

Guarantees, all covered by gates:

- **Corruption is detected, never served.** A record is checksummed before it is parsed, and an
  index that fails verification is ignored in favour of a full sweep (G6, G16, G20).
- **Fail closed.** No decoder returns a partially-filled entry; invariant I10 (G14) asserts it.
- **Deterministic sweeps.** Corruption counts and gc victim selection are stable (G16).
- **No partial writes.** Records are written to `tmp/` and renamed into place; an interrupted write
  leaves the old record intact (G16).
- **Single writer.** `<dir>/lock` is created with `CreateNew` and records the owning epoch, the
  process identity and a reentrancy count; a lock left behind by a dead process is reclaimed when its
  epoch is older than the manifest epoch (G22, ADR-006).

Not guaranteed (accepted, documented):

- **Authenticity.** The checksum detects corruption, not a deliberate rewrite: anyone with write
  access to the store directory can replace a record with a different, internally-consistent one.
  cicatrix assumes a store is per-user and same-trust. A multi-tenant cache would need a keyed MAC.
- **Lock is advisory.** It serialises cooperating cicatrix processes on the same store; it does not
  stop another program from writing the directory anyway (those writes are then caught by the
  checksums at load time).
- **Pre-read size bound.** `std.sys.Fs.read` has no `stat` sibling in Blood 0.25, so a file larger
  than the cap is read into memory and only then rejected by `checked_format`. The peak allocation is
  the size of the file. See "Upstream gaps" below.
- **Values are opaque.** cicatrix never decodes a value; a host that parses its own values owns that
  parser's safety.

## 5. Audit pass (this pass, 2026-12-28)

Scope: every decoder listed in §3, plus the size arithmetic around them. Method: read each parser top
to bottom against the bounds table above, then fuzz with the committed corpus.

Findings:

1. **Unbounded record length accepted (fixed).** `checked_format` had a lower bound
   (`MIN_RECORD_LEN`) but no upper bound: a 2 GiB file in `entries/` was checksummed and then parsed.
   Fixed by `cicatrix.disk.MAX_RECORD_BYTES` (64 MiB) enforced before hashing, so over-cap input is
   classified `.Corrupt` and never decoded (`disk/disk.blood`, gate G16).
2. **Index `record_count` (already correct).** Verified bounded by the byte length, and the whole
   index is checksum-verified before the count is trusted.
3. **Dependency list in `parse_current` (already correct).** `dep_count` is not bounded up front, but
   each iteration consumes at least two bytes before the next bounds check, so a lying count drains
   the buffer and returns `.None` after at most `len / 2` iterations — no pre-allocation from the
   declared count.
4. **Path derivation (already correct).** No disk-sourced string reaches a path; the leaf is hex.
5. **Lock parse (already correct).** Malformed lock bodies are treated as reclaimable, not trusted.

## 6. Fuzzing and the adversarial corpus

| Layer | Where | Wired |
|---|---|---|
| Record codec equivalence, truncation, bit flips | `fuzz/equivalence.blood`, `gates/g12.blood` | G12, G16 |
| Store invariants across random operation sequences | `fuzz/stress.blood`, `gates/stress.blood` | G19 |
| Invalidation-model equivalence | `fuzz/invalidation.blood`, `gates/model.blood` | G12, G19 |
| Cycle and deep-chain edges | `fuzz/edges.blood` | G14 |
| Corpus ledger (never shrinks) | `ledger/cicatrix.jsonl` | G25 |
| Records over the size cap | `gates/g16.blood` | G16 |

Commands:

```sh
blood test -k 'gate G12' && blood test -k 'gate G16' && blood test -k 'gate G19' && blood test -k 'gate G25'
```

## 7. Upstream gaps

- `std.sys.Fs` exposes `read` but no `stat`/size query, so the size cap cannot be checked before the
  read. Recorded here rather than worked around with FFI (forbidden by AGENTS §3).
- `std.sys.Fs.write` is atomic only by way of a tmp file + rename in the same directory; the engine
  does that itself (G16).
