# ADR-008 — `Entry.inputs_bloom`: transitive input bloom for O(1) unchanged validation

## Problem

B4 edits one input and re-queries 1000 roots over a 100 000-node graph (1000 independent 100-node
chains). 999 chains do not depend on the edited input, but red-green validation walks every one of
their 100 dependency edges (`fetch_cell` Suspect -> `dep_fetch` -> `validate_slot_deep`), validating
99 900 unchanged nodes before answering. The walk is the B4 edit-pass cost; it is correctness work
under the old bookkeeping because an entry only knows the stamps of its direct deps, never which
inputs can reach it.

## Change

- `cicatrix.memo.Entry` gains one additive public field:
  `pub inputs_bloom: [u64; 4] = [0u64; 4]`. It holds a 256-bit bloom filter over the slot hashes of
  the *transitive* input slots an entry was computed from. `Entry.new` and restored entries start
  with the all-ones value ("unknown"), which forces the existing deep walk; a bloom filter can only
  produce a false positive (a walk), never a false negative.
- `cicatrix.engine` accumulates the bloom while executing: each fetch carries the entry's bloom,
  `ExecCtx` unions it per active frame, and `finish_exec` stores the union on the entry (including
  the early-cutoff branch, where the deps and bloom are refreshed).
- `cicatrix.engine.Meta` keeps a bounded in-memory log of input writes (`changed_inputs`, cap 4096)
  with a floor stamp for trimmed entries. On a Suspect lookup, if the entry's bloom is known and no
  input written after `since` matches any bit of the bloom, validation marks the entry verified at
  the snapshot revision and returns its value without walking deps. Unknown blooms, trimmed logs and
  bit matches fall through to the existing deep validation.

## Consumer

`cicatrix.engine.fetch_cell` and `validate_slot_deep` (all Snapshot / SharedSnapshot / Db paths).
No public function signature changes; the frozen names in ARCHITECTURE §5 do not move.

## Consequences

- Unchanged chains resolve in O(1) after an input write elsewhere in the graph; chains over the
  edited input still take the exact deep path and re-execute only when a value changes.
- Restored entries carry the unknown bloom until they are re-executed, so I11 (restored entries are
  unverified) is preserved verbatim.
- The bloom is in-memory only and is not part of the CIC1 record; this is deliberate so the disk
  format stays frozen.
- **Observable trace change**: a chain resolved by the shortcut emits one `Validated` event for the
  entry the shortcut answers, instead of one per dependency the deep walk visited. Gate G11's
  "editing one file does not execute the other files' queries" records this: 0 executions and 1
  validation (it asserted 5 before the bloom). `explain` therefore shows the validated root, not the
  skipped interior nodes; the value contract is unchanged.
