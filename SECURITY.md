# Security

cicatrix is a library and a CLI that read a **local cache directory** — the only untrusted input it
accepts is the bytes of a store on disk. There is no network code, no dynamic loading, no `unsafe` and
no FFI anywhere in the tree.

## Reporting a vulnerability

Open a private report through GitHub's **Security → Report a vulnerability** on
https://github.com/elcoosp/cicatrix (do not file a public issue for a memory-safety or integrity
finding). Please include the store bytes or the sequence of commands that reproduce it. This is a
pre-1.0 project maintained by one person; expect an acknowledgement within a week.

## Supported versions

`main` is the only supported line until 1.0. Security fixes land on `main` and are recorded in
[CHANGELOG.md](CHANGELOG.md).

## What is in scope

- A crafted or corrupted **store directory** (`entries/<shard>/<digest>.entry`, `manifest`, `index`,
  `lock`) that makes a decoder panic, allocate unboundedly, read outside the store, or yield a
  partially-filled entry.
- A crafted CLI argument that escapes the store root or writes outside the configured `--dir`.
- Any path in the library that returns a placeholder error (`Error.Unimplemented`) instead of a
  named failure.

Out of scope: an attacker who can already write to the store directory and change the values of
cached entries (see [docs/threat-model.md](docs/threat-model.md) — the store guarantees integrity
against corruption, not authenticity against a writer), and misuse of `std.hash` primitives.

## Design rules that carry the security posture

1. **Fail closed.** Every decode returns `.None` / a named `cicatrix.core.Error`; no partially-filled
   entry is ever returned. Corruption is counted and skipped, never repaired in place.
2. **Checksum before parse.** A record's BLAKE3 trailer is verified before any field is read; the
   index is checksummed the same way.
3. **Bounded by construction.** Every length read from a record is compared against the remaining
   buffer before it is used, and one record is capped at 64 MiB (`cicatrix.disk.MAX_RECORD_BYTES`);
   a larger file is classified corrupt and never decoded.
4. **Paths come from hashes.** A record's path is derived from the fingerprint of its slot (hex), so
   no field read from a file can steer a write outside the store root.
5. **No execution of data.** Values are opaque bytes; cicatrix never parses a value, so a malicious
   value cannot trigger code.

The full asset/threat breakdown, with the audit findings, is in
[docs/threat-model.md](docs/threat-model.md). The adversarial corpus lives in `gates/g6.blood`,
`gates/g12.blood`, `gates/g16.blood` and `fuzz/`; the fuzz targets run through coag v0.1.0 (gate
G25).
