//! Helpers shared by the integration tests.
#![allow(dead_code)]

use std::collections::HashMap;
use std::mem::discriminant;

use sumi_core::{parse_with_options, Block, ParseOptions, StreamParser, StreamPatch};

/// Every fixture document, by file name.
pub fn fixtures() -> Vec<(String, String)> {
    let dir = concat!(env!("CARGO_MANIFEST_DIR"), "/tests/fixtures");
    let mut out: Vec<(String, String)> = std::fs::read_dir(dir)
        .expect("fixtures directory")
        .map(|e| e.expect("dir entry").path())
        .filter(|p| p.extension().is_some_and(|e| e == "md"))
        .map(|p| {
            let name = p.file_name().unwrap().to_string_lossy().into_owned();
            let text = std::fs::read_to_string(&p).expect("fixture is UTF-8");
            (name, text)
        })
        .collect();
    out.sort();
    out
}

/// Splits `text` into chunks of the given sizes in bytes, moving each cut
/// forward to the next character boundary. Sizes are reused cyclically.
pub fn chunk_by_sizes<'a>(text: &'a str, sizes: &[usize]) -> Vec<&'a str> {
    let mut chunks = Vec::new();
    let mut pos = 0;
    let mut i = 0;
    while pos < text.len() {
        let mut end = (pos + sizes[i % sizes.len()].max(1)).min(text.len());
        while !text.is_char_boundary(end) {
            end += 1;
        }
        chunks.push(&text[pos..end]);
        pos = end;
        i += 1;
    }
    chunks
}

/// Splits `text` into one chunk per character.
pub fn chunk_by_char(text: &str) -> Vec<&str> {
    text.char_indices()
        .map(|(i, c)| &text[i..i + c.len_utf8()])
        .collect()
}

/// Splits `text` into words, keeping the whitespace with the following word.
pub fn chunk_by_word(text: &str) -> Vec<&str> {
    let mut chunks = Vec::new();
    let mut start = 0;
    let mut prev_ws = false;
    for (i, c) in text.char_indices() {
        let ws = c.is_whitespace();
        if ws && !prev_ws && i > start {
            chunks.push(&text[start..i]);
            start = i;
        }
        prev_ws = ws;
    }
    if start < text.len() {
        chunks.push(&text[start..]);
    }
    chunks
}

/// A small deterministic pseudo random generator (xorshift64*).
pub struct Rng(u64);

impl Rng {
    pub fn new(seed: u64) -> Self {
        Self(seed.wrapping_mul(0x9E37_79B9_7F4A_7C15) | 1)
    }

    pub fn next(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x >> 12;
        x ^= x << 25;
        x ^= x >> 27;
        self.0 = x;
        x.wrapping_mul(0x2545_F491_4F6C_DD1D)
    }

    pub fn below(&mut self, n: u64) -> u64 {
        self.next() % n
    }
}

/// Streams `chunks` through a [`StreamParser`], applies every patch and
/// checks the streaming invariants after each one. Returns the final blocks.
pub fn stream(chunks: &[&str], options: &ParseOptions) -> Vec<Block> {
    let mut parser = StreamParser::new(options.clone());
    let mut state = Applied::default();
    for chunk in chunks {
        let patch = parser.push_delta(chunk).expect("push_delta");
        state.apply(patch);
    }
    let patch = parser.finish().expect("finish");
    state.apply(patch);
    assert!(
        parser.push_delta("more").is_err(),
        "push after finish must fail"
    );
    assert_eq!(
        state.frozen_len,
        state.blocks.len(),
        "finish freezes everything"
    );
    assert_eq!(
        parser.document().blocks,
        state.blocks,
        "snapshot matches patches"
    );
    state.blocks
}

/// The host side of a stream: the applied blocks plus invariant checks.
#[derive(Default)]
pub struct Applied {
    pub blocks: Vec<Block>,
    pub frozen_len: usize,
    seq: u64,
}

impl Applied {
    pub fn apply(&mut self, patch: StreamPatch) {
        assert!(patch.seq > self.seq, "seq must increase");
        self.seq = patch.seq;
        let unchanged = patch.unchanged_prefix_len as usize;
        let frozen_len = patch.frozen_len as usize;
        assert!(unchanged >= self.frozen_len, "a freeze was retracted");
        assert!(
            unchanged <= self.blocks.len(),
            "prefix longer than document"
        );
        assert!(frozen_len >= self.frozen_len, "frozen_len decreased");

        // Revisions may only touch previously frozen blocks and keep their
        // identity.
        let mut expected_frozen: HashMap<u64, Block> = self.blocks[..self.frozen_len]
            .iter()
            .map(|b| (b.id, b.clone()))
            .collect();
        for r in &patch.revised {
            let old = expected_frozen
                .get(&r.id)
                .unwrap_or_else(|| panic!("revised block {} is not frozen", r.id));
            assert_eq!(old.depth, r.depth, "revision changed depth");
            assert_eq!(old.parent_id, r.parent_id, "revision changed parent");
            assert_eq!(
                discriminant(&old.kind),
                discriminant(&r.kind),
                "revision changed kind"
            );
            assert_ne!(old, r, "revision without a change");
            expected_frozen.insert(r.id, r.clone());
        }

        // A text edit changes the end of the last kept block, which was not
        // frozen.
        if let Some(edit) = &patch.text_edit {
            assert!(unchanged > self.frozen_len, "text edit of a frozen block");
            let old = &self.blocks[unchanged - 1];
            assert_eq!(old.id, edit.block_id, "text edit of another block");
            let removed = &old.text.raw[edit.keep_bytes..];
            assert_eq!(
                edit.remove_utf16,
                sumi_core::utf16_len(removed),
                "remove_utf16 does not match keep_bytes"
            );
            assert!(
                removed != edit.insert || old.text.spans != edit.spans,
                "text edit without a change"
            );
        }

        let old_frozen_ids: Vec<u64> = self.blocks[..self.frozen_len]
            .iter()
            .map(|b| b.id)
            .collect();
        patch.apply(&mut self.blocks);
        assert!(
            frozen_len <= self.blocks.len(),
            "frozen_len beyond document"
        );

        // Frozen blocks only change through `revised`.
        for (i, id) in old_frozen_ids.iter().enumerate() {
            assert_eq!(
                &self.blocks[i], &expected_frozen[id],
                "frozen block {i} changed"
            );
        }
        self.frozen_len = frozen_len;
    }
}

/// Asserts that streaming `text` in `chunks` matches a one-pass parse.
pub fn assert_stream_eq(name: &str, text: &str, chunks: &[&str], options: &ParseOptions) {
    let expected = parse_with_options(text, options).blocks;
    let actual = stream(chunks, options);
    if expected != actual {
        let first = expected
            .iter()
            .zip(&actual)
            .position(|(a, b)| a != b)
            .unwrap_or(expected.len().min(actual.len()));
        panic!(
            "{name}: streamed document differs from parse() at block {first}\n\
             chunks: {:?}\nexpected: {:#?}\nactual: {:#?}",
            chunks,
            expected.get(first),
            actual.get(first)
        );
    }
}
