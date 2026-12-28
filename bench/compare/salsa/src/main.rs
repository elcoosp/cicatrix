//! Head-to-head harness for the salsa side of the cicatrix-vs-salsa benchmark.
//!
//! Workloads replicate `bench/bench.blood`:
//! - B4-iso: 1000 independent chains of 100 nodes = 100 000 nodes; edit `input[0]` to 777 and
//!   re-query every root. Re-executions are counted from salsa's `WillExecute` event.
//! - B1-iso: 1000 derived entries, 1 000 000 calls of a derived query at one revision.
//! - B7-ish: a tracked query that cycles; salsa without a cycle recovery function panics.

use salsa::{Database, Event, EventKind, Setter, Storage};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Arc;
use std::time::Instant;

const CHAINS: u32 = 1000;
const CHAIN_LEN: u32 = 100;
const B1_ENTRIES: usize = 1000;
const B1_HITS: u64 = 1_000_000;
const TIMED_PASSES: usize = 5;

#[salsa::db]
#[derive(Clone, Default)]
struct Db {
    storage: Storage<Self>,
}

#[salsa::db]
impl Database for Db {}

#[salsa::input]
struct Input {
    #[returns(copy)]
    value: u64,
}

#[salsa::interned]
struct NodeKey {
    input: Input,
    #[returns(copy)]
    idx: u32,
}

#[salsa::tracked(returns(copy))]
fn node<'db>(db: &'db dyn Database, key: NodeKey<'db>) -> u64 {
    let idx = key.idx(db);
    let input = key.input(db);
    if idx == 0 {
        let x = input.value(db);
        3 * x + 1
    } else {
        node(db, NodeKey::new(db, input, idx - 1)) + u64::from(idx)
    }
}

#[salsa::tracked(returns(copy))]
fn b1_query(db: &dyn Database, input: Input) -> u64 {
    input.value(db) + 1
}

#[salsa::interned]
struct CycleKey {
    #[returns(copy)]
    depth: u32,
}

#[salsa::tracked(returns(copy))]
fn cycle_node<'db>(db: &'db dyn Database, key: CycleKey<'db>) -> u64 {
    let depth = key.depth(db);
    let next = if depth >= 100 { 0 } else { depth + 1 };
    cycle_node(db, CycleKey::new(db, next)) + 1
}

fn new_db(executions: Arc<AtomicU64>) -> Db {
    let storage = Storage::new(Some(Box::new(move |event: Event| {
        if matches!(event.kind, EventKind::WillExecute { .. }) {
            executions.fetch_add(1, Ordering::Relaxed);
        }
    })));
    Db { storage }
}

struct B4Pass {
    cold_ns: u128,
    cold_execs: u64,
    edit_ns: u128,
    edit_execs: u64,
    root_before: u64,
    root_after: u64,
}

fn b4_pass(executions: &Arc<AtomicU64>) -> B4Pass {
    let mut db = new_db(Arc::clone(executions));
    let inputs: Vec<Input> = (0..CHAINS)
        .map(|c| Input::new(&db, u64::from(c) + 1))
        .collect();

    executions.store(0, Ordering::Relaxed);
    let start = Instant::now();
    for c in 0..CHAINS {
        for i in 0..CHAIN_LEN {
            let key = NodeKey::new(&db, inputs[c as usize], i);
            let _ = node(&db, key);
        }
    }
    let cold_ns = start.elapsed().as_nanos();
    let cold_execs = executions.swap(0, Ordering::Relaxed);

    let root = NodeKey::new(&db, inputs[0], CHAIN_LEN - 1);
    let root_before = node(&db, root);

    inputs[0].set_value(&mut db).to(777);

    executions.store(0, Ordering::Relaxed);
    let start = Instant::now();
    let root_key = NodeKey::new(&db, inputs[0], CHAIN_LEN - 1);
    let root_after = node(&db, root_key);
    for c in 1..CHAINS {
        let key = NodeKey::new(&db, inputs[c as usize], CHAIN_LEN - 1);
        let _ = node(&db, key);
    }
    let edit_ns = start.elapsed().as_nanos();
    let edit_execs = executions.load(Ordering::Relaxed);

    B4Pass {
        cold_ns,
        cold_execs,
        edit_ns,
        edit_execs,
        root_before,
        root_after,
    }
}

fn b1_pass(db: &Db, inputs: &[Input]) -> u128 {
    let start = Instant::now();
    let mut sum = 0u64;
    for i in 0..B1_HITS {
        sum = sum.wrapping_add(b1_query(db, inputs[(i as usize) % B1_ENTRIES]));
    }
    let ns = start.elapsed().as_nanos();
    assert!(sum > 0);
    ns
}

fn median(mut samples: Vec<u128>) -> u128 {
    samples.sort();
    samples[samples.len() / 2]
}

fn main() {
    println!("salsa benchmark harness (salsa 0.29.0, rustc-built release)");
    println!(
        "B4-iso: {CHAINS} chains x {CHAIN_LEN} nodes = {} nodes; edit input[0]=777, re-query {CHAINS} roots",
        CHAINS * CHAIN_LEN
    );
    println!();

    // B4-iso: one discarded warm-up pass, then TIMED_PASSES timed passes.
    let executions = Arc::new(AtomicU64::new(0));
    let _warm = b4_pass(&executions);
    let mut passes = Vec::with_capacity(TIMED_PASSES);
    for _ in 0..TIMED_PASSES {
        passes.push(b4_pass(&executions));
    }

    println!("B4-iso passes (salsa):");
    println!(
        "{:>5} {:>16} {:>14} {:>10} {:>16} {:>14} {:>10}",
        "pass", "cold_ns", "cold_ms", "cold_exec", "edit_ns", "edit_ms", "edit_exec"
    );
    for (i, p) in passes.iter().enumerate() {
        println!(
            "{:>5} {:>16} {:>14.3} {:>10} {:>16} {:>14.3} {:>10}",
            i + 1,
            p.cold_ns,
            p.cold_ns as f64 / 1e6,
            p.cold_execs,
            p.edit_ns,
            p.edit_ns as f64 / 1e6,
            p.edit_execs
        );
    }
    let cold_med = median(passes.iter().map(|p| p.cold_ns).collect());
    let edit_med = median(passes.iter().map(|p| p.edit_ns).collect());
    let cold_min = passes.iter().map(|p| p.cold_ns).min().unwrap();
    let edit_min = passes.iter().map(|p| p.edit_ns).min().unwrap();
    let cold_execs = passes[0].cold_execs;
    let edit_execs = passes[0].edit_execs;
    assert!(passes.iter().all(|p| p.cold_execs == cold_execs));
    assert!(passes.iter().all(|p| p.edit_execs == edit_execs));
    assert!(passes
        .iter()
        .all(|p| p.root_before == 4954 && p.root_after == 7282));
    println!(
        "B4-iso median: cold={:.3} ms ({} execs, min {:.3} ms), edit={:.3} ms ({} execs, min {:.3} ms), root {} -> {}",
        cold_med as f64 / 1e6,
        cold_execs,
        cold_min as f64 / 1e6,
        edit_med as f64 / 1e6,
        edit_execs,
        edit_min as f64 / 1e6,
        passes[0].root_before,
        passes[0].root_after
    );
    println!();

    // B1-iso: 1000 derived entries, one warm-up + TIMED_PASSES timed passes of 1M calls.
    let b1_db = Db::default();
    let b1_inputs: Vec<Input> = (0..B1_ENTRIES)
        .map(|i| Input::new(&b1_db, i as u64))
        .collect();
    for inp in &b1_inputs {
        assert_eq!(b1_query(&b1_db, *inp), inp.value(&b1_db) + 1);
    }
    let _warm = b1_pass(&b1_db, &b1_inputs);
    let mut b1_passes = Vec::with_capacity(TIMED_PASSES);
    for _ in 0..TIMED_PASSES {
        b1_passes.push(b1_pass(&b1_db, &b1_inputs));
    }
    println!("B1-iso warm hits (salsa): {} entries, {} calls/pass", B1_ENTRIES, B1_HITS);
    for (i, ns) in b1_passes.iter().enumerate() {
        println!(
            "  pass {}: {} ns total, {:.1} ns/hit",
            i + 1,
            ns,
            *ns as f64 / B1_HITS as f64
        );
    }
    let b1_med = median(b1_passes.clone());
    let b1_min = *b1_passes.iter().min().unwrap();
    println!(
        "  median: {} ns total, {:.1} ns/hit (min {:.1} ns/hit)",
        b1_med,
        b1_med as f64 / B1_HITS as f64,
        b1_min as f64 / B1_HITS as f64
    );
    println!();

    // B7-ish: cycle of depth 100 with no cycle recovery function.
    let previous_hook = std::panic::take_hook();
    std::panic::set_hook(Box::new(|_| {}));
    let mut cycle_times = Vec::new();
    let mut cycle_panicked = false;
    let mut cycle_message = String::new();
    for _ in 0..TIMED_PASSES {
        let db = Db::default();
        let start = Instant::now();
        let result = catch_unwind(AssertUnwindSafe(|| {
            let key = CycleKey::new(&db, 0);
            let _ = cycle_node(&db, key);
        }));
        cycle_times.push(start.elapsed().as_nanos());
        match result {
            Ok(()) => cycle_panicked = false,
            Err(payload) => {
                cycle_panicked = true;
                cycle_message = if let Some(s) = payload.downcast_ref::<&str>() {
                    (*s).to_string()
                } else if let Some(s) = payload.downcast_ref::<String>() {
                    s.clone()
                } else {
                    "non-string panic".to_string()
                };
            }
        }
    }
    std::panic::set_hook(previous_hook);
    println!("B7-ish cycle (salsa, depth 100, no cycle recovery):");
    let cycle_median = median(cycle_times.clone());
    let cycle_head = cycle_message.lines().next().unwrap_or("");
    let stack_frames = cycle_message.matches("cycle_node(Id(").count();
    println!(
        "  panicked={} frames={} message={:?} times_ns={:?} median={} ns",
        cycle_panicked,
        stack_frames,
        cycle_head,
        cycle_times,
        cycle_median
    );
}
