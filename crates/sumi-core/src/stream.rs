//! Incremental streaming parser.
//!
//! [`StreamParser`] accepts Markdown in arbitrary chunks and emits a
//! [`StreamPatch`] after each chunk. Settled top-level blocks are frozen and
//! never re-parsed; only the text after the last freeze point is parsed
//! again on each push.
//!
//! # Freezing
//!
//! The source is split at top-level block boundaries. A prefix of top-level
//! blocks is frozen once a later top-level block has started on a complete
//! line that follows a blank line. At that point CommonMark guarantees that
//! no later input can change the frozen blocks' structure: an open paragraph
//! can no longer become a setext heading or a table header, an open list can
//! no longer gain items or change tightness, and fenced code blocks and other
//! containers are closed (an unclosed fence runs to the end of the input, so
//! no later top-level block exists).
//!
//! A line is complete once its line ending has been seen. A trailing `\r` is
//! not treated as a complete line ending, because the next chunk may start
//! with `\n`.
//!
//! # Reference definitions
//!
//! Frozen blocks are parsed with only the definitions that are themselves
//! frozen. References that cannot be resolved yet are remembered, and the
//! blocks are re-parsed and reported in [`StreamPatch::revised`] once a
//! matching definition is frozen (at the latest by
//! [`StreamParser::finish`]).

use std::collections::HashSet;
use std::fmt;

use crate::convert::{parse_region, DefMap, LabelKey};
use crate::ir::{Block, Document};
use crate::options::ParseOptions;

/// An incremental update produced by [`StreamParser`].
///
/// To apply a patch to the previous list of blocks:
///
/// ```text
/// blocks.truncate(patch.unchanged_prefix_len);
/// blocks.extend(patch.tail);
/// for block in patch.revised { replace the block with the same id }
/// ```
///
/// [`StreamPatch::apply`] does exactly this.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct StreamPatch {
    /// Sequence number, strictly increasing from 1. Patches must be applied
    /// in order.
    pub seq: u64,
    /// The first `unchanged_prefix_len` blocks of the previous document are
    /// unchanged. Always at least the previous patch's `frozen_len`.
    pub unchanged_prefix_len: u32,
    /// Replaces every block after the unchanged prefix.
    pub tail: Vec<Block>,
    /// The first `frozen_len` blocks of the new document are frozen and will
    /// never appear in a later `tail`.
    pub frozen_len: u32,
    /// Already frozen blocks whose inline content changed because a link
    /// reference definition they use has appeared. Matched by `id`; a
    /// revision never changes a block's id, depth, parent or kind.
    pub revised: Vec<Block>,
}

impl StreamPatch {
    /// Applies this patch to a list of blocks.
    ///
    /// # Panics
    ///
    /// Panics if `unchanged_prefix_len` is larger than `blocks.len()`, which
    /// means patches were applied out of order.
    pub fn apply(self, blocks: &mut Vec<Block>) {
        let keep = self.unchanged_prefix_len as usize;
        assert!(keep <= blocks.len(), "patch applied out of order");
        blocks.truncate(keep);
        blocks.extend(self.tail);
        if !self.revised.is_empty() {
            let frozen = self.frozen_len as usize;
            for revised in self.revised {
                if let Some(slot) = blocks[..frozen].iter_mut().find(|b| b.id == revised.id) {
                    *slot = revised;
                }
            }
        }
    }
}

/// Errors returned by [`StreamParser`].
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum StreamError {
    /// `push_delta` or `finish` was called after `finish`.
    AlreadyFinished,
}

impl fmt::Display for StreamError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            StreamError::AlreadyFinished => f.write_str("the stream has already been finished"),
        }
    }
}

impl std::error::Error for StreamError {}

/// A frozen top-level block and the source range it was parsed from.
#[derive(Debug)]
struct FrozenSegment {
    /// Source range, from one top-level boundary to the next.
    src_start: usize,
    src_end: usize,
    /// Index range in `StreamParser::frozen`.
    block_start: usize,
    block_end: usize,
    /// Reference labels that could not be resolved when the segment was
    /// last parsed.
    pending: HashSet<LabelKey>,
}

/// Incremental Markdown parser for streaming input.
///
/// Feeding a text through [`push_delta`](Self::push_delta) in any chunking
/// and then calling [`finish`](Self::finish), applying every patch in order,
/// yields exactly the blocks of [`parse`](crate::parse) on the whole text.
#[derive(Debug)]
pub struct StreamParser {
    options: ParseOptions,
    buf: String,
    seq: u64,
    finished: bool,
    /// Definitions located before `active_start`, first definition wins.
    defs: DefMap,
    frozen: Vec<Block>,
    segments: Vec<FrozenSegment>,
    /// Byte offset where the unfrozen part of the source starts. Always a
    /// top-level block boundary.
    active_start: usize,
    /// Blocks of the unfrozen part as last reported.
    active: Vec<Block>,
}

impl Default for StreamParser {
    fn default() -> Self {
        Self::new(ParseOptions::default())
    }
}

impl StreamParser {
    /// Creates a streaming parser.
    pub fn new(options: ParseOptions) -> Self {
        Self {
            options,
            buf: String::new(),
            seq: 0,
            finished: false,
            defs: DefMap::new(),
            frozen: Vec::new(),
            segments: Vec::new(),
            active_start: 0,
            active: Vec::new(),
        }
    }

    /// Appends a chunk of Markdown and returns the resulting patch.
    pub fn push_delta(&mut self, chunk: &str) -> Result<StreamPatch, StreamError> {
        if self.finished {
            return Err(StreamError::AlreadyFinished);
        }
        self.append(chunk);
        Ok(self.update(false))
    }

    /// Marks the end of the input, freezes every block and returns the final
    /// patch.
    pub fn finish(&mut self) -> Result<StreamPatch, StreamError> {
        if self.finished {
            return Err(StreamError::AlreadyFinished);
        }
        self.finished = true;
        if self.buf.ends_with('\r') {
            self.buf.pop();
            self.buf.push('\n');
        }
        Ok(self.update(true))
    }

    /// Whether [`finish`](Self::finish) has been called.
    pub fn is_finished(&self) -> bool {
        self.finished
    }

    /// The Markdown source received so far, with lone `\r` line endings
    /// rewritten to `\n`.
    pub fn source(&self) -> &str {
        &self.buf
    }

    /// Number of frozen blocks.
    pub fn frozen_len(&self) -> usize {
        self.frozen.len()
    }

    /// A snapshot of the current document.
    pub fn document(&self) -> Document {
        let mut blocks = self.frozen.clone();
        blocks.extend(self.active.iter().cloned());
        Document::from_blocks(blocks)
    }

    /// Appends a chunk, rewriting lone `\r` line endings to `\n` (see
    /// `normalize`). A trailing `\r` is kept until the next chunk shows
    /// whether it starts a `\r\n` pair.
    fn append(&mut self, chunk: &str) {
        if chunk.is_empty() {
            return;
        }
        let from = if self.buf.ends_with('\r') {
            self.buf.len() - 1
        } else {
            self.buf.len()
        };
        let mut tail = self.buf.split_off(from);
        tail.push_str(chunk);
        self.buf.push_str(&crate::normalize::lone_cr(&tail, false));
    }

    fn update(&mut self, last: bool) -> StreamPatch {
        self.seq += 1;
        let prev_frozen_len = self.frozen.len();
        let prev_active = std::mem::take(&mut self.active);
        let prev_segments = self.segments.len();
        let len = self.buf.len();

        // Decide how much of the unfrozen text can be frozen now.
        let (freeze_to, active) = if last {
            (len, Vec::new())
        } else {
            let region = parse_region(&self.buf, self.active_start, len, &self.defs, &self.options);
            match freeze_point(&self.buf, &region.segments) {
                Some(k) => {
                    let seg = &region.segments[k];
                    let boundary = line_start(&self.buf, seg.start);
                    let mut blocks = region.blocks;
                    let active = blocks.split_off(seg.blocks.start);
                    (boundary, active)
                }
                None => (self.active_start, region.blocks),
            }
        };

        let mut new_keys = Vec::new();
        if freeze_to > self.active_start || (last && self.active_start < len) {
            new_keys = self.freeze(freeze_to);
        }
        self.active = active;

        let revised = self.backfill(&new_keys, prev_segments);

        // Longest unchanged prefix after the previous frozen blocks.
        let new_unfrozen = self.frozen[prev_frozen_len..]
            .iter()
            .chain(self.active.iter());
        let same = prev_active
            .iter()
            .zip(new_unfrozen)
            .take_while(|(a, b)| a == b)
            .count();
        let unchanged = prev_frozen_len + same;
        let tail: Vec<Block> = self
            .frozen
            .iter()
            .chain(self.active.iter())
            .skip(unchanged)
            .cloned()
            .collect();

        StreamPatch {
            seq: self.seq,
            unchanged_prefix_len: to_u32(unchanged),
            tail,
            frozen_len: to_u32(self.frozen.len()),
            revised,
        }
    }

    /// Freezes the source from `active_start` to `boundary`. Returns the keys
    /// of the newly known definitions.
    fn freeze(&mut self, boundary: usize) -> Vec<LabelKey> {
        // Parse the frozen range on its own, so that it only sees frozen
        // definitions.
        let region = parse_region(
            &self.buf,
            self.active_start,
            boundary,
            &self.defs,
            &self.options,
        );
        let base = self.frozen.len();
        // Group top-level blocks into segments that can be re-parsed on
        // their own: a segment boundary needs the same blank line before it
        // as a freeze point (a definition or lazy continuation could
        // otherwise tie two blocks together).
        let mut groups: Vec<(usize, usize, usize)> = Vec::new(); // (src_start, first, last)
        for (i, seg) in region.segments.iter().enumerate() {
            let line = line_start(&self.buf, seg.start);
            if i == 0 {
                groups.push((self.active_start, i, i));
            } else if previous_line_blank(&self.buf, line) {
                groups.push((line, i, i));
            } else if let Some(g) = groups.last_mut() {
                g.2 = i;
            }
        }
        for (g, &(src_start, first, last)) in groups.iter().enumerate() {
            let src_end = groups.get(g + 1).map_or(boundary, |next| next.0);
            let pending = region
                .misses
                .iter()
                .filter(|(pos, _)| (src_start..src_end).contains(pos))
                .map(|(_, key)| key.clone())
                .collect();
            self.segments.push(FrozenSegment {
                src_start,
                src_end,
                block_start: base + region.segments[first].blocks.start,
                block_end: base + region.segments[last].blocks.end,
                pending,
            });
        }
        self.frozen.extend(region.blocks);

        let mut new_keys = Vec::new();
        for (key, def) in region.defs {
            if let std::collections::hash_map::Entry::Vacant(slot) = self.defs.entry(key) {
                new_keys.push(slot.key().clone());
                slot.insert(def);
            }
        }
        self.active_start = boundary;
        new_keys
    }

    /// Re-parses frozen segments that were waiting for one of `new_keys`.
    fn backfill(&mut self, new_keys: &[LabelKey], segment_count: usize) -> Vec<Block> {
        let mut revised = Vec::new();
        if new_keys.is_empty() {
            return revised;
        }
        for seg in &mut self.segments[..segment_count] {
            if !new_keys.iter().any(|k| seg.pending.contains(k)) {
                continue;
            }
            let region = parse_region(
                &self.buf,
                seg.src_start,
                seg.src_end,
                &self.defs,
                &self.options,
            );
            let old = &mut self.frozen[seg.block_start..seg.block_end];
            debug_assert_eq!(old.len(), region.blocks.len());
            for (slot, block) in old.iter_mut().zip(region.blocks) {
                debug_assert_eq!(slot.id, block.id);
                debug_assert_eq!(
                    std::mem::discriminant(&slot.kind),
                    std::mem::discriminant(&block.kind)
                );
                if *slot != block {
                    revised.push(block.clone());
                    *slot = block;
                }
            }
            seg.pending = region.misses.into_iter().map(|(_, k)| k).collect();
        }
        revised
    }
}

/// Returns the index of the first top-level segment that stays unfrozen, or
/// `None` if nothing can be frozen.
///
/// Segments before index `m` can be frozen when segment `m` starts on a
/// complete line and the line just before it is blank.
fn freeze_point(src: &str, segments: &[crate::convert::Segment]) -> Option<usize> {
    (1..segments.len()).rev().find(|&m| {
        let line = line_start(src, segments[m].start);
        first_line_complete(src, segments[m].start) && previous_line_blank(src, line)
    })
}

/// Whether the line containing `pos` has a complete line ending.
fn first_line_complete(src: &str, pos: usize) -> bool {
    let bytes = src.as_bytes();
    match bytes[pos..].iter().position(|&b| b == b'\n' || b == b'\r') {
        Some(i) => bytes[pos + i] == b'\n' || pos + i + 1 < bytes.len(),
        None => false,
    }
}

/// Whether the line that ends just before `line` (a line start) contains
/// only spaces and tabs.
///
/// Requiring the blank line right before the new block (rather than
/// anywhere after the previous one) also guarantees that a link reference
/// definition just before the cut is complete: a definition's title may
/// continue on the next line, but never across a blank line.
fn previous_line_blank(src: &str, line: usize) -> bool {
    let bytes = src.as_bytes();
    let mut end = line;
    if end == 0 {
        return false;
    }
    if bytes[end - 1] == b'\n' {
        end -= 1;
        if end > 0 && bytes[end - 1] == b'\r' {
            end -= 1;
        }
    } else if bytes[end - 1] == b'\r' {
        end -= 1;
    }
    let start = line_start(src, end);
    bytes[start..end].iter().all(|b| matches!(b, b' ' | b'\t'))
}

/// The offset of the start of the line containing `pos`.
pub(crate) fn line_start(src: &str, pos: usize) -> usize {
    let bytes = src.as_bytes();
    let mut i = pos;
    while i > 0 && bytes[i - 1] != b'\n' && bytes[i - 1] != b'\r' {
        i -= 1;
    }
    i
}

fn to_u32(n: usize) -> u32 {
    u32::try_from(n).unwrap_or(u32::MAX)
}
