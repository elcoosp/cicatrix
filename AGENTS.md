# cicatrix — agent rules

`cicatrix` is Blood's incremental computation engine: memoized queries, dependency scars, red-green
validation, early cutoff, durable memos, and an explainable execution trace.

Read, in order: this file → [ARCHITECTURE.md](ARCHITECTURE.md) → your row in [ROADMAP.md](ROADMAP.md).
Your row names your lane, your directory, your gate and its numeric threshold. Do not modify files owned
by another lane (table in ROADMAP.md → Lanes).

---

## 1. Build on Blood, never beside it

Before writing any helper, look for the upstream owner with `blood guide` / `blood show --sig <symbol>`:

| If you are about to write… | Stop and use |
|---|---|
| a content hash | `std.hash.blake3` |
| byte buffers | `std.bytes.Bytes` (push_u64_le, push_bytes, into_vec) |
| a map or set | `Map<K, V>`, `Set<T>`, `std.OrderedMap` (prelude) |
| a clock for benches | `std.perf.now_ns()` |
| fibers, cancellation, parallel maps | `std.tasks` (`scope`, `fork`, `par_map`), `std.sync.CancelSource` |
| a mutex / wait flag / shared handle | `std.sync.Mutex`, `std.sync.WaitFlag`, `std.sync.Shared` |
| deterministic time in tests | `std.tasks.SimClock`, `blood test --engine vm` |
| a temp directory in tests | `std.r#test.TempDir.with_prefix`, `provide { std.sys.MemFs }` |

If the helper is missing upstream, record the gap in your evidence file under `## Upstream gaps` and work
around it only if the row can still meet its gate.

## 2. Toolchain and loop

```sh
export PATH="$HOME/.blood/bin:$PATH"
blood --version            # must be >= v0.0.28
blood guide                # language overview
blood guide language       # types, generics, traits, ownership
blood guide concurrency    # Tasks, Mutex, Channel, cancellation
blood guide std            # stdlib signature card
blood load .               # once per store
blood test -k 'gate G<n>'  # your gate
blood check && blood lint  # finish gate, once at the end
```

- Inner loop: edit, `blood test`. Finish gate: `blood check` + `blood lint` (plus `blood build` if you touched
  a binary).
- `blood test` exits `2` on zero matches — that is not a pass.
- Reference a symbol with `blood show --sig <sym>`; do not copy signature inventories into markdown.

## 3. Language rules (Blood, and only Blood)

- Write Blood for code and tests. No `.sh`, no `.py`, no heavy YAML. Config is `package.blood` /
  `blood-lint.json`.
- `pub` on every exported item and exported field, `priv` on every hidden helper and field.
- Methods are free functions (`pub fn Slot.fingerprint(s: Slot) -> Fingerprint`), traits are `pub trait X { .. }`,
  impls are only for traits (`impl std.Show for X { .. }`). No inherent `impl` blocks.
- No `unsafe`, no FFI, no swallowed failures. Every library failure is a named variant of
  `cicatrix.core.Error`; library paths never panic, never `unwrap`, never return `Error.Unimplemented`.
- Match upstream style: path is the first word (`cicatrix.core.fingerprint`), no stutter, verb predicts
  ownership (`lookup`/`peek` borrow, `take`/`into_*` moves), `Options` for configuration, `@derive(...)`
  instead of hand-written impls, `///` only for contracts the signature cannot state. Test titles are
  sentences. One `assert` per fact.
- No `@deprecated`, no legacy wrappers, no compat shims — pre-1.0, delete the old path.
- Recall Blood 0.0.28 idioms: `let` is mutable (no `let mut`), `.len()` not `.len`, `str` has no
  `.as_bytes()` (`std.bytes.of_str(s)`), `Vec.pop()` fails `NotFound`, a `for` element borrows the `Vec`
  (use `.clone()` to keep it), parameters are read borrows unless `move`.

## 4. Determinism and cost (non-negotiable)

1. **Iteration order is part of the contract.** Never depend on `Map` order where output is compared
   (events, dot, traces, stats): sort by the documented key, or keep insertion order with an
   `std.OrderedMap`.
2. **No wall clock inside queries or memo logic.** `std.perf.now_ns()` is allowed only for `DidExecute.nanos`
   and bench measurements.
3. **Hot paths allocate nothing.** A memo hit (B1) must satisfy `@budget(max_heap_allocs: 0)` on its
   wrapper; do not clone the value twice.
4. **Sizes are checked.** Length arithmetic on record bytes is `u64`, with explicit bounds checks before
   any slice.
5. **Fail closed.** A decode path returns `.None` / a named error; never a partially-filled entry.

## 5. Boundaries

- Derive or call what you own; never patch another lane's package. If a signature must change, write
  `docs/decisions/ADR-NNN-<slug>.md` first (the problem, the change, the consumer), then edit the skeleton
  file and your lane in the same branch.
- New public items are additive; the frozen names in ARCHITECTURE §5 do not move.
- `Unimplemented` is a skeleton placeholder: when your row is done, no `fail .Unimplemented` may remain in
  your directory (meta-gate M6).

## 6. Gate and evidence

- A gate is a `test "gate G<n>: …"` block in `gates/g<n>.blood` (your file, your lane) **and** a matching
  `evidence/G<n>.md` with: exact commands, output tail, each numeric threshold with its measured value, and
  `## Upstream gaps`.
- Set your row's status to `gated` in ROADMAP.md in the same commit as the gate + evidence; the reviewer
  flips it to `done` after merge.

## 7. Swarm protocol (one lane per subagent)

1. Clone `https://github.com/elcoosp/cicatrix` (main), branch `lane/<name>`.
2. Implement only your lane's directories; run `blood load .` then `blood test -k 'gate G<n>'`,
   `blood check`, `blood lint`.
3. Commit, push the branch, open a pull request against `main` with: the rows closed, the commands run, the
   numbers, and any ADR.
4. Do not merge your own PR. Do not touch `main`. If you are blocked on a stub from another lane, write the
   gate and evidence anyway, mark the row `blocked: <what>` and say exactly what is missing.
