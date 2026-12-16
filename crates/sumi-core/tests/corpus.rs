//! Streaming equivalence over an external corpus of Markdown files.
//!
//! Ignored by default. Point `SUMI_CORPUS_DIR` at a directory tree of `.md`
//! files and run:
//!
//! ```sh
//! SUMI_CORPUS_DIR=/path/to/markdown cargo test --release -p sumi-core --test corpus -- --ignored
//! ```

mod common;

use std::path::{Path, PathBuf};

use common::*;
use sumi_core::ParseOptions;

fn collect(dir: &Path, out: &mut Vec<PathBuf>) {
    let Ok(entries) = std::fs::read_dir(dir) else {
        return;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        if path.is_dir() {
            collect(&path, out);
        } else if path
            .extension()
            .is_some_and(|e| e.eq_ignore_ascii_case("md") || e.eq_ignore_ascii_case("markdown"))
        {
            out.push(path);
        }
    }
}

#[test]
#[ignore = "needs SUMI_CORPUS_DIR"]
fn corpus_streaming_equivalence() {
    let dir = std::env::var("SUMI_CORPUS_DIR").expect("set SUMI_CORPUS_DIR");
    let mut files = Vec::new();
    collect(Path::new(&dir), &mut files);
    files.sort();
    let mut checked = 0;
    for (n, path) in files.iter().enumerate() {
        let Ok(text) = std::fs::read_to_string(path) else {
            continue;
        };
        let name = path.display().to_string();
        let mut rng = Rng::new(n as u64);
        let sizes: Vec<usize> = (0..64).map(|_| 1 + rng.below(64) as usize).collect();
        // Random chunks with optimistic inline markers, single characters
        // without: both must end exactly like `parse()`.
        let optimistic = ParseOptions {
            optimistic_inline: true,
            ..ParseOptions::default()
        };
        assert_stream_eq(&name, &text, &chunk_by_sizes(&text, &sizes), &optimistic);
        if text.len() < 20_000 {
            assert_stream_eq(
                &name,
                &text,
                &chunk_by_char(&text),
                &ParseOptions::default(),
            );
        }
        checked += 1;
    }
    eprintln!("checked {checked} files");
    assert!(checked > 0, "no Markdown files found");
}
