//! Per-push cost of streaming across the UniFFI boundary: parsing, syntax
//! highlighting, and writing and reading the patch in UniFFI's wire format,
//! which is what Swift and Kotlin receive.
//!
//! ```sh
//! cargo run --release -p sumi-ffi --example stream_bench
//! ```

#![allow(clippy::print_stdout)]

use std::time::{Duration, Instant};

use sumi_ffi::{ParseOptions, StreamParser, StreamPatch, UniFfiTag};
use uniffi::{Lift, Lower};

fn sample(target: usize) -> String {
    let dir = concat!(env!("CARGO_MANIFEST_DIR"), "/../sumi-core/tests/fixtures");
    let mut parts: Vec<String> = std::fs::read_dir(dir)
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|e| e == "md"))
        .map(|p| std::fs::read_to_string(p).unwrap())
        .collect();
    parts.sort();
    let mut doc = String::new();
    while doc.len() < target {
        for p in &parts {
            doc.push_str(p);
            doc.push_str("\n\n");
        }
    }
    doc
}

fn chunks(doc: &str, size: usize) -> Vec<&str> {
    let mut v = Vec::new();
    let mut pos = 0;
    while pos < doc.len() {
        let mut end = (pos + size).min(doc.len());
        while !doc.is_char_boundary(end) {
            end += 1;
        }
        v.push(&doc[pos..end]);
        pos = end;
    }
    v
}

/// Streams `doc` and returns the mean time per push, the worst push and the
/// mean number of bytes that cross the boundary per push, best of 7 runs.
fn run(doc: &str, size: usize) -> (f64, f64, f64, usize) {
    let cs = chunks(doc, size);
    let options = ParseOptions {
        optimistic_inline: true,
        highlight_code: true,
        ..ParseOptions::default()
    };
    let mut best = (Duration::MAX, 0, Duration::ZERO);
    for _ in 0..7 {
        let parser = StreamParser::new(Some(options.clone()));
        let (mut bytes, mut worst) = (0, Duration::ZERO);
        let start = Instant::now();
        for c in &cs {
            let t = Instant::now();
            let patch = parser.push_delta((*c).to_owned()).unwrap();
            let buf = <StreamPatch as Lower<UniFfiTag>>::lower(patch);
            bytes += buf.len();
            std::hint::black_box(<StreamPatch as Lift<UniFfiTag>>::try_lift(buf).unwrap());
            worst = worst.max(t.elapsed());
        }
        let elapsed = start.elapsed();
        if elapsed < best.0 {
            best = (elapsed, bytes, worst);
        }
    }
    let n = cs.len() as f64;
    (
        best.0.as_secs_f64() * 1e6 / n,
        best.2.as_secs_f64() * 1e6,
        best.1 as f64 / n,
        cs.len(),
    )
}

fn main() {
    let doc = sample(100 * 1024);
    let mut code = String::from("```rust\n");
    while code.len() < 100 * 1024 {
        code.push_str("    let value = compute(index, &mut state); // step\n");
    }
    for (name, d) in [("mixed document", &doc), ("open rust code block", &code)] {
        for size in [4, 40] {
            let (mean, worst, bytes, n) = run(d, size);
            println!(
                "{name}, {size} B chunks: {n} pushes, mean {mean:.1} us/push, \
                 worst {worst:.0} us, {bytes:.0} B/push across the boundary"
            );
        }
    }
}
