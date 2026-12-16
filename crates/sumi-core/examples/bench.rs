//! Rough timing of full parsing and streaming.
//!
//! ```sh
//! cargo run --release -p sumi-core --example bench
//! ```

#![allow(clippy::print_stdout)]

use std::time::{Duration, Instant};

use sumi_core::{parse, StreamParser};

fn sample(target: usize) -> String {
    let dir = concat!(env!("CARGO_MANIFEST_DIR"), "/tests/fixtures");
    let mut parts = Vec::new();
    for entry in std::fs::read_dir(dir).unwrap() {
        let path = entry.unwrap().path();
        if path.extension().is_some_and(|e| e == "md") {
            parts.push(std::fs::read_to_string(path).unwrap());
        }
    }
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

/// Streams `doc` in chunks of about `size` bytes and prints timings.
fn stream(label: &str, doc: &str, size: usize) {
    let mut parser = StreamParser::default();
    let mut worst = Duration::ZERO;
    let mut total = Duration::ZERO;
    let mut pushes = 0u32;
    let mut pos = 0;
    while pos < doc.len() {
        let mut end = (pos + size).min(doc.len());
        while !doc.is_char_boundary(end) {
            end += 1;
        }
        let t = Instant::now();
        std::hint::black_box(parser.push_delta(&doc[pos..end]).unwrap());
        let e = t.elapsed();
        worst = worst.max(e);
        total += e;
        pushes += 1;
        pos = end;
    }
    let t = Instant::now();
    std::hint::black_box(parser.finish().unwrap());
    println!(
        "{label}: {} pushes, mean {:?}, worst {:?}; finish() {:?}",
        pushes,
        total / pushes,
        worst,
        t.elapsed()
    );
}

fn main() {
    let doc = sample(100 * 1024);
    println!(
        "document: {} bytes, {} blocks",
        doc.len(),
        parse(&doc).blocks.len()
    );

    let runs = 50;
    let start = Instant::now();
    for _ in 0..runs {
        std::hint::black_box(parse(std::hint::black_box(&doc)));
    }
    println!("parse(): {:?} per run", start.elapsed() / runs);

    // Stream in ~40-byte chunks, roughly one 30-50 ms LLM micro-batch.
    stream("push_delta(), mixed document", &doc, 40);

    // A single long code block that stays open while it is written.
    let mut code = String::from("```rust\n");
    while code.len() < 100 * 1024 {
        code.push_str("    let value = compute(index, &mut state); // step\n");
    }
    stream("push_delta(), open code block", &code, 40);
}
