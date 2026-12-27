# cicatrix.examples — a miniature compiler pipeline

A worked example of cicatrix as the incremental core of a compiler-like tool. The package wires six
queries over three source files (`a.bf`, `b.bf`, `c.bf`) and edits one file to show red-green validation
and early cutoff.

## Queries

| Query | Kind | Reads | Value |
|---|---|---|---|
| `source` | input | — | the file's source text |
| `doc_source` | input | — | the file's documentation text |
| `tokens` | derived | `source` | source minus `//` comments and whitespace |
| `names` | derived | `tokens` | the identifiers, comma-separated |
| `doc` | derived | `doc_source` | the documentation text (the second arm of the diamond) |
| `types` | derived | `names`, `doc` | the diamond join of the code arm and the doc arm |
| `diagnostics` | derived | `types` | the pipeline root |

The diamond is `names -> types <- doc`: the code arm flows `source -> tokens -> names -> types` and the
documentation arm flows `doc_source -> doc -> types` (ARCHITECTURE §6). Keys are file names
(`Key.from_str`), values are encoded text (`Value.from_str`).

The demo entry point is `cicatrix.examples.compiler_demo()`, which runs the three phases below and
returns the total executions it observed (20). `cicatrix.examples.run_demo()` returns the full
`DemoReport` (executions, cutoffs and validations per phase).

## The edit walkthrough

The three files are seeded once. `diagnostics` is queried for every file on a cold snapshot.

1. **Cold run** — every derived query executes once per file: 5 queries × 3 files = 15 executions,
   0 cutoffs, 0 validations.

2. **Comment edit** — append a `//` comment to `a.bf` and query `diagnostics("a.bf")` again.
   `source` bumps the revision. `tokens` re-executes and strips the comment, so its value
   fingerprint is unchanged: **cutoff**. `names` validates, `doc` validates, `types` validates and
   `diagnostics` validates without executing. Measured: 1 execution, 1 cutoff, 4 validations —
   1 execution is ≤ 2 and the chain stops at `names`.

3. **Token edit** — change the identifier `alpha` to `omega` in `a.bf` (the comment stays) and query
   `diagnostics("a.bf")` again. `tokens` changes, `names` changes, `types` recomputes and
   `diagnostics` recomputes: 4 executions, 0 cutoffs. `doc` only validates — no `doc` execution —
   because the documentation input did not change. Measured: 1 validation (`doc`).

The claimed numbers live as constants in `examples/examples.blood` (`COLD_EXECUTIONS`,
`COMMENT_EXECUTIONS`, `COMMENT_CUTOFFS`, `COMMENT_VALIDATIONS`, `TOKEN_EXECUTIONS`,
`TOKEN_CUTOFFS`, `TOKEN_VALIDATIONS`, `TOKEN_DOC_EXECUTIONS`) and gate G11 compares them with the
measured event counts.

## Running it

```blood
// A host with a filesystem (in tests, provide { std.sys.MemFs }):
let rt = cicatrix.engine.Runtime.new(cicatrix.engine.Options { event_capacity: 4096u64 })?
defer close(rt)
cicatrix.examples.declare_pipeline(mut rt)?
cicatrix.examples.seed_inputs(mut rt)?
let snap = cicatrix.engine.Runtime.snapshot(rt)?
let value = cicatrix.engine.Snapshot.get_by(snap, cicatrix.examples.query_id("diagnostics"), cicatrix.core.Key.from_str(cicatrix.examples.FILE_A))?
```

Or run the whole scenario:

```sh
blood test -k 'gate G11'
```
