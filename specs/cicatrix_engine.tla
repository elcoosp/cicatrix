--------------------------- MODULE cicatrix_engine ---------------------------
(*
  TLA+ model of cicatrix's incremental memo fetch / validate / execute loop.

  Modelled from:
    memo/memo.blood       Entry { value, changed_at, verified_at }, Table.peek/take/put
    engine/engine.blood   Snapshot.get / fetch_probe / fetch_cell
                          assert_validate_entry (validates deps, stamps verified_at)
                          finish_exec (early cutoff: same value_fp keeps changed_at)
                          Runtime.set (input write bumps seq, stamps the input entry)
                          Runtime.flush / drop_slot (eviction removes the entry)
                          begin_flight / finish_flight (single flight per slot)
    graph/graph.blood     decide (Fresh if verified_at == now), dep_changed

  Shape: two inputs (A, B) and a two-query chain
      Q1 = f(A)        (value of A)
      Q2 = g(Q1, B)    (Q1 AND B, so changing B while Q1 = 0 is an early cutoff)
  A snapshot reads at the current revision rev (0..MaxSeq).  An entry is fresh
  iff verified_at == rev, suspect otherwise.  A suspect entry is validated by
  making its deps fresh and comparing each dep.changed_at to the entry's
  verified_at; if no dep moved the stored value is reused with verified_at = rev
  (early cutoff keeps changed_at); if a dep moved the query executes again.
  Every read records the returned value and the true value at that revision in
  lastRead, so stale returns are caught as state invariants.

  Guards (TRUE in the main config; each mutant config switches one off):
    ValidateGuard  TRUE: a suspect entry must be validated before reuse.
    CutoffCheck    TRUE: on execute, keep changed_at only when the value is equal.
    FlightGuard    TRUE: a slot in flight is not executed a second time.

  Scope / bounds: MaxSeq = 2 (at most two input writes), values in 0..1,
  slots A, B (inputs) and Q1, Q2 (derived).
*)
EXTENDS Naturals, FiniteSets

CONSTANTS
  MaxSeq,          \* bound on revisions / input writes explored
  ValidateGuard,   \* TRUE: validate a suspect entry before reusing it
  CutoffCheck,     \* TRUE: keep changed_at only on an equal value (early cutoff)
  FlightGuard      \* TRUE: single flight per slot

Slots == {"A", "B", "Q1", "Q2"}
InputSlots == {"A", "B"}
DerivedSlots == {"Q1", "Q2"}

Entry ==
  [present : BOOLEAN,
   value : 0..1,
   changed_at : 0..MaxSeq,
   verified_at : 0..MaxSeq]

Absent ==
  [present |-> FALSE, value |-> 0, changed_at |-> 0, verified_at |-> 0]

MkEntry(v, c, ver) ==
  [present |-> TRUE, value |-> v, changed_at |-> c, verified_at |-> ver]

VARIABLES
  rev,             \* current runtime revision (Stamp.seq)
  inAHist,         \* [rev -> 0..1] the true value of input A per revision
  inBHist,         \* [rev -> 0..1] the true value of input B per revision
  memo,            \* [Slots -> Entry] the memo table
  flight,          \* [Slots -> 0..2] in-flight execution count per slot
  dupExec,         \* TRUE once a second concurrent execution of a slot started
  lastRead         \* last returned value and the true value at its revision

vars == <<rev, inAHist, inBHist, memo, flight, dupExec, lastRead>>

InputValAt(x, r) ==
  IF x = "A" THEN inAHist[r] ELSE inBHist[r]

TrueValAt(q, r) ==
  CASE q = "A"  -> inAHist[r]
    [] q = "B"  -> inBHist[r]
    [] q = "Q1" -> inAHist[r]
    [] q = "Q2" -> (inAHist[r] * inBHist[r])
    [] OTHER    -> 0

DepsOf(q) ==
  CASE q = "Q1" -> {"A"}
    [] q = "Q2" -> {"Q1", "B"}
    [] OTHER    -> {}

TypeOK ==
  /\ rev \in 0..MaxSeq
  /\ inAHist \in [0..MaxSeq -> 0..1]
  /\ inBHist \in [0..MaxSeq -> 0..1]
  /\ memo \in [Slots -> Entry]
  /\ flight \in [Slots -> 0..2]
  /\ dupExec \in BOOLEAN
  /\ lastRead \in [valid : BOOLEAN, slot : Slots, rev : 0..MaxSeq,
                   value : 0..1, expected : 0..1]

\* I4: fresh means answerable -- a fresh entry holds the true value at rev.
FreshAnswerable ==
  \A q \in Slots :
    (memo[q].present /\ memo[q].verified_at = rev) =>
      memo[q].value = TrueValAt(q, rev)

\* The value returned by the last read equals the query's true value at the
\* snapshot revision (no stale hit after a change).
ReadCorrect ==
  lastRead.valid => lastRead.value = lastRead.expected

\* Input entries are always fresh at the current revision once written.
InputsCurrent ==
  \A x \in InputSlots :
    /\ memo[x].present
    /\ memo[x].value = TrueValAt(x, rev)

\* I5: a returned value leaves its entry verified at the snapshot revision
\* (an input entry is fresh whenever changed_at <= rev, so `is_input` skips the
\* verified_at check, matching lookup_entry_sh).  A later eviction may drop the
\* entry; a later recompute only raises verified_at.
ReturnFresh ==
  lastRead.valid =>
    (memo[lastRead.slot].present =>
      (lastRead.slot \in InputSlots
       \/ memo[lastRead.slot].verified_at >= lastRead.rev))

\* I6: changed_at is the revision at which the value last actually changed;
\* a fresh entry's value is the true value at its changed_at revision.
StampMeaning ==
  \A q \in Slots :
    memo[q].present =>
      memo[q].value = TrueValAt(q, memo[q].changed_at)

\* Stamps only move forward and never past the current revision.
StampsSane ==
  \A q \in Slots :
    memo[q].present =>
      (memo[q].changed_at <= memo[q].verified_at /\ memo[q].verified_at <= rev)

\* I13: single flight -- no slot is executed concurrently by two callers.
SingleFlight ==
  dupExec = FALSE

Safety ==
  /\ TypeOK
  /\ InputsCurrent
  /\ FreshAnswerable
  /\ ReadCorrect
  /\ ReturnFresh
  /\ StampMeaning
  /\ StampsSane
  /\ SingleFlight

Init ==
  /\ rev = 0
  /\ inAHist = [r \in 0..MaxSeq |-> 0]
  /\ inBHist = [r \in 0..MaxSeq |-> 0]
  /\ memo = [q \in Slots |->
        IF q \in InputSlots THEN MkEntry(0, 0, 0) ELSE Absent]
  /\ flight = [q \in Slots |-> 0]
  /\ dupExec = FALSE
  /\ lastRead = [valid |-> FALSE, slot |-> "A", rev |-> 0,
                 value |-> 0, expected |-> 0]

\* Dependencies of q are present and fresh at rev.
DepsFresh(q) ==
  \A d \in DepsOf(q) :
    /\ memo[d].present
    /\ (d \in DerivedSlots => memo[d].verified_at = rev)

\* At least one dependency changed strictly after q was last verified.
DepMoved(q) ==
  \E d \in DepsOf(q) : memo[d].changed_at > memo[q].verified_at

\* Runtime.set: an input value that differs from the stored one bumps seq by 1
\* and stores the input entry at the new revision (I2, I3).
WriteInput(x, v) ==
  /\ x \in InputSlots
  /\ v \in 0..1
  /\ InputValAt(x, rev) # v
  /\ rev < MaxSeq
  /\ rev' = rev + 1
  /\ inAHist' = [r \in 0..MaxSeq |->
        IF r = rev + 1 THEN (IF x = "A" THEN v ELSE inAHist[rev])
        ELSE inAHist[r]]
  /\ inBHist' = [r \in 0..MaxSeq |->
        IF r = rev + 1 THEN (IF x = "B" THEN v ELSE inBHist[rev])
        ELSE inBHist[r]]
  /\ memo' = [memo EXCEPT ![x] = MkEntry(v, rev + 1, rev + 1)]
  /\ UNCHANGED <<flight, dupExec, lastRead>>

\* Read of an input entry: inputs are always fresh once written.
ReadInput(x) ==
  /\ x \in InputSlots
  /\ memo[x].present
  /\ lastRead' = [valid |-> TRUE, slot |-> x, rev |-> rev,
                  value |-> memo[x].value,
                  expected |-> TrueValAt(x, rev)]
  /\ UNCHANGED <<rev, inAHist, inBHist, memo, flight, dupExec>>

\* Fresh hit: verified_at == rev, answer without validating (graph.decide Fresh).
FreshHit(q) ==
  /\ q \in DerivedSlots
  /\ memo[q].present
  /\ memo[q].verified_at = rev
  /\ lastRead' = [valid |-> TRUE, slot |-> q, rev |-> rev,
                  value |-> memo[q].value,
                  expected |-> TrueValAt(q, rev)]
  /\ UNCHANGED <<rev, inAHist, inBHist, memo, flight, dupExec>>

\* Mutant (ValidateGuard = FALSE): reuse a suspect entry without validating.
SkipValidateHit(q) ==
  /\ ~ValidateGuard
  /\ q \in DerivedSlots
  /\ memo[q].present
  /\ memo[q].verified_at < rev
  /\ memo' = [memo EXCEPT ![q].verified_at = rev]
  /\ lastRead' = [valid |-> TRUE, slot |-> q, rev |-> rev,
                  value |-> memo[q].value,
                  expected |-> TrueValAt(q, rev)]
  /\ UNCHANGED <<rev, inAHist, inBHist, flight, dupExec>>

\* Validation resolved: deps fresh, none moved since verified_at.  Reuse the
\* stored value and stamp verified_at = rev (graph.dep_changed, validate_entry).
ValidateReuse(q) ==
  /\ ValidateGuard
  /\ q \in DerivedSlots
  /\ memo[q].present
  /\ memo[q].verified_at < rev
  /\ DepsFresh(q)
  /\ ~DepMoved(q)
  /\ memo' = [memo EXCEPT ![q].verified_at = rev]
  /\ lastRead' = [valid |-> TRUE, slot |-> q, rev |-> rev,
                  value |-> memo[q].value,
                  expected |-> TrueValAt(q, rev)]
  /\ UNCHANGED <<rev, inAHist, inBHist, flight, dupExec>>

\* The slot is absent, or was validated and a dep moved: it must execute.
NeedsExec(q) ==
  /\ q \in DerivedSlots
  /\ DepsFresh(q)
  /\ \/ ~memo[q].present
     \/ (memo[q].present /\ memo[q].verified_at < rev
         /\ (~ValidateGuard \/ DepMoved(q)))

\* begin_flight: first caller becomes the owner; a second concurrent caller
\* waits (FlightGuard) instead of starting a second execution.
BeginExec(q) ==
  /\ NeedsExec(q)
  /\ \/ (FlightGuard /\ flight[q] = 0)
     \/ (~FlightGuard /\ flight[q] < 2)
  /\ flight' = [flight EXCEPT ![q] = flight[q] + 1]
  /\ dupExec' = (dupExec \/ (flight[q] > 0))
  /\ UNCHANGED <<rev, inAHist, inBHist, memo, lastRead>>

\* finish_exec: store the computed value.  If the previous value fingerprint is
\* equal, keep the old changed_at (early cutoff) and mark verified at rev;
\* otherwise changed_at = verified_at = rev.
FinishExec(q) ==
  /\ q \in DerivedSlots
  /\ flight[q] > 0
  /\ LET newv == TrueValAt(q, rev)
         prev == memo[q]
         keepOld == prev.present /\ ((prev.value = newv) \/ ~CutoffCheck)
         newChanged == IF keepOld THEN prev.changed_at ELSE rev
     IN
     /\ memo' = [memo EXCEPT ![q] =
           [present |-> TRUE,
            value |-> newv,
            changed_at |-> newChanged,
            verified_at |-> rev]]
     /\ flight' = [flight EXCEPT ![q] = flight[q] - 1]
     /\ lastRead' = [valid |-> TRUE, slot |-> q, rev |-> rev,
                     value |-> newv, expected |-> TrueValAt(q, rev)]
     /\ UNCHANGED <<rev, inAHist, inBHist, dupExec>>

\* Runtime.flush / drop_slot: drop a derived entry.  A later read recomputes it.
Evict(q) ==
  /\ q \in DerivedSlots
  /\ memo[q].present
  /\ flight[q] = 0
  /\ memo' = [memo EXCEPT ![q] = Absent]
  /\ UNCHANGED <<rev, inAHist, inBHist, flight, dupExec, lastRead>>

Next ==
  \/ \E x \in InputSlots, v \in 0..1 : WriteInput(x, v)
  \/ \E x \in InputSlots : ReadInput(x)
  \/ \E q \in DerivedSlots : FreshHit(q)
  \/ \E q \in DerivedSlots : SkipValidateHit(q)
  \/ \E q \in DerivedSlots : ValidateReuse(q)
  \/ \E q \in DerivedSlots : BeginExec(q)
  \/ \E q \in DerivedSlots : FinishExec(q)
  \/ \E q \in DerivedSlots : Evict(q)
  \/ UNCHANGED vars

Spec == Init /\ [][Next]_vars
=============================================================================
