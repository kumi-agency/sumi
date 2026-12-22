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
//!
//! # Append mode
//!
//! When the document ends in a fenced code block that is still open, every
//! new line belongs to that block until a closing fence appears. The parser
//! then extends the block's text directly instead of re-parsing it, and
//! falls back to a full parse of the active part when a line could close
//! the fence.
//!
//! # Diagrams
//!
//! With [`ParseOptions::diagrams`], a diagram at the end of the document
//! whose fence is still open is reported as a code block, which append mode
//! extends. It becomes a diagram when the closing fence arrives.
//!
//! # Optimistic inline markers
//!
//! With [`ParseOptions::optimistic_inline`], the last unfrozen paragraph or
//! heading is rendered as if its open inline markers were closed. Frozen
//! blocks and the final patch are never affected.

use std::collections::HashSet;
use std::fmt;

use crate::convert::{parse_region, DefMap, LabelKey};
use crate::ir::{utf16_len, Block, BlockKind, Document, TextSpan};
use crate::optimistic;
use crate::options::ParseOptions;

/// An incremental update produced by [`StreamParser`].
///
/// To apply a patch to the previous list of blocks:
///
/// ```text
/// blocks.truncate(patch.unchanged_prefix_len);
/// if let Some(edit) = patch.text_edit { edit the last kept block's text }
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
    /// kept. Always at least the previous patch's `frozen_len`.
    pub unchanged_prefix_len: u32,
    /// A change to the text of the last kept block, which is otherwise
    /// unchanged. Instead of the whole block, only the end of its text that
    /// changed crosses the FFI boundary. It is set when text was appended to
    /// a block that is still being written, such as an open code block.
    pub text_edit: Option<TextEdit>,
    /// Replaces every block after the kept prefix.
    pub tail: Vec<Block>,
    /// The first `frozen_len` blocks of the new document are frozen and will
    /// never appear in a later `tail` or `text_edit`.
    pub frozen_len: u32,
    /// Already frozen blocks whose inline content changed because a link
    /// reference definition they use has appeared. Matched by `id`; a
    /// revision never changes a block's id, depth, parent or kind.
    pub revised: Vec<Block>,
}

/// A change at the end of a block's text: remove the last bytes of
/// [`StyledText::raw`] (counted both in bytes and in UTF-16 code units),
/// append [`insert`](Self::insert) and replace the spans.
///
/// The block's id, depth, parent and kind stay the same.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct TextEdit {
    /// The id of the edited block, the last block that the patch keeps.
    pub block_id: u64,
    /// Number of bytes of the old text that stay, from the start.
    pub keep_bytes: usize,
    /// Number of UTF-16 code units removed from the end of the old text,
    /// the same text as the bytes after `keep_bytes`.
    pub remove_utf16: u32,
    /// Text appended after the removal.
    pub insert: String,
    /// All spans of the new text. Empty for code blocks.
    pub spans: Vec<TextSpan>,
}

impl TextEdit {
    /// Applies the edit to `block`'s text.
    ///
    /// # Panics
    ///
    /// Panics if `keep_bytes` is not a char boundary of the text.
    pub fn apply(self, block: &mut Block) {
        debug_assert_eq!(block.id, self.block_id, "edit applied to another block");
        block.text.raw.truncate(self.keep_bytes);
        block.text.raw.push_str(&self.insert);
        block.text.spans = self.spans;
    }

    /// Computes the edit that turns `old` into `new`, two versions of the
    /// same block. Returns `None` if they share no text at the start.
    fn between(old: &Block, new: &Block) -> Option<Self> {
        let keep = common_prefix(&old.text.raw, &new.text.raw);
        if keep == 0 {
            return None;
        }
        Some(Self {
            block_id: new.id,
            keep_bytes: keep,
            remove_utf16: utf16_len(&old.text.raw[keep..]),
            insert: new.text.raw[keep..].to_owned(),
            spans: new.text.spans.clone(),
        })
    }
}

/// Length in bytes of the longest common prefix of `a` and `b` that ends at
/// a char boundary.
fn common_prefix(a: &str, b: &str) -> usize {
    let mut n = a
        .as_bytes()
        .iter()
        .zip(b.as_bytes())
        .take_while(|(x, y)| x == y)
        .count();
    while !a.is_char_boundary(n) {
        n -= 1;
    }
    n
}

impl StreamPatch {
    /// Applies this patch to a list of blocks.
    ///
    /// # Panics
    ///
    /// Panics if `unchanged_prefix_len` is larger than `blocks.len()`, or a
    /// text edit has no block to edit, which means patches were applied out
    /// of order.
    pub fn apply(self, blocks: &mut Vec<Block>) {
        let keep = self.unchanged_prefix_len as usize;
        assert!(keep <= blocks.len(), "patch applied out of order");
        blocks.truncate(keep);
        if let Some(edit) = self.text_edit {
            let block = blocks.last_mut().expect("patch applied out of order");
            assert_eq!(block.id, edit.block_id, "patch applied out of order");
            edit.apply(block);
        }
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
    /// Set while the last active block is an open fenced code block that
    /// can be extended in append mode.
    open_code: Option<OpenCode>,
    /// Whether append mode may be used. Only turned off by tests that
    /// compare append mode with full parsing.
    append_mode: bool,
}

/// An open top-level fenced code block at the end of the source.
#[derive(Debug)]
struct OpenCode {
    fence_char: u8,
    fence_len: usize,
    /// Offset of the first byte after the last scanned complete line.
    scanned_to: usize,
    /// Text of the complete content lines scanned so far, each ending with
    /// `\n`.
    lines: String,
}

impl OpenCode {
    /// Recognizes an open fenced code block that starts at column 0 of
    /// `start` and whose opening line is complete.
    fn detect(src: &str, block: &Block) -> Option<Self> {
        if !matches!(block.kind, BlockKind::CodeBlock { fenced: true, .. })
            || block.depth != 0
            || block.parent_id.is_some()
        {
            return None;
        }
        let start = usize::try_from(block.id >> 8).ok()?;
        let bytes = src.as_bytes();
        let fence_char = *bytes.get(start)?;
        if !matches!(fence_char, b'`' | b'~') || line_start(src, start) != start {
            return None;
        }
        let fence_len = bytes[start..]
            .iter()
            .take_while(|&&b| b == fence_char)
            .count();
        let newline = start + bytes[start..].iter().position(|&b| b == b'\n')?;
        let mut open = Self {
            fence_char,
            fence_len,
            scanned_to: newline + 1,
            lines: String::new(),
        };
        // Use append mode only if it reproduces what the parser produced.
        match open.scan(src) {
            Some((0, text)) if text == block.text.raw => Some(open),
            _ => None,
        }
    }

    /// Scans the source added since the last scan. Returns `(start, text)`,
    /// where `text` is the code text from byte `start` on; the text before
    /// `start` is the same as after the previous scan. Returns `None` if a
    /// line closes (or may close) the fence.
    fn scan(&mut self, src: &str) -> Option<(usize, String)> {
        let bytes = src.as_bytes();
        // The previous text holds every complete line scanned so far, but
        // its last line ending may have been dropped.
        let start = self.lines.len().saturating_sub(1);
        let mut pos = self.scanned_to;
        while let Some(i) = bytes[pos..].iter().position(|&b| b == b'\n') {
            let mut end = pos + i;
            if end > pos && bytes[end - 1] == b'\r' {
                end -= 1;
            }
            let line = &src[pos..end];
            if self.closes(line) {
                return None;
            }
            push_code_line(&mut self.lines, line);
            pos += i + 1;
        }
        self.scanned_to = pos;

        // The last line is still incomplete. A trailing `\r` may be the
        // start of a `\r\n`; the parser keeps it in the text for now, and
        // treats it as a line ending when checking for a closing fence.
        let partial = &src[pos..];
        if self.closes(partial.strip_suffix('\r').unwrap_or(partial)) {
            return None;
        }
        // The parser drops an incomplete last line of up to three spaces,
        // which could still become the indentation of a closing fence.
        let fence_indent = partial.len() <= 3 && partial.bytes().all(|b| b == b' ');
        let mut text = self.lines[start..].to_owned();
        if !fence_indent {
            push_code_line(&mut text, partial);
        }
        // Like the parser, drop one trailing line ending.
        text.pop();
        Some((start, text))
    }

    /// Whether `line` is a closing fence: up to three spaces, at least
    /// `fence_len` fence characters, then only spaces and tabs.
    fn closes(&self, line: &str) -> bool {
        let bytes = line.as_bytes();
        let indent = bytes.iter().take_while(|&&b| b == b' ').count();
        if indent > 3 {
            return false;
        }
        let run = bytes[indent..]
            .iter()
            .take_while(|&&b| b == self.fence_char)
            .count();
        run >= self.fence_len
            && bytes[indent + run..]
                .iter()
                .all(|&b| b == b' ' || b == b'\t')
    }
}

/// Appends one code line and a `\n`.
fn push_code_line(out: &mut String, line: &str) {
    out.push_str(line);
    out.push('\n');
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
            open_code: None,
            append_mode: true,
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

    /// The current version of the block `id`, if it is in the document.
    /// Fast for the last blocks, which are the ones that change.
    pub fn block(&self, id: u64) -> Option<&Block> {
        self.active
            .iter()
            .rev()
            .chain(self.frozen.iter().rev())
            .find(|b| b.id == id)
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
        if !last {
            if let Some(patch) = self.append_code() {
                return patch;
            }
        }
        self.open_code = None;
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
        if !last {
            if self.options.diagrams {
                self.hold_open_diagram();
            }
            if self.append_mode {
                self.open_code = self
                    .active
                    .last()
                    .and_then(|block| OpenCode::detect(&self.buf, block));
            }
            if self.options.optimistic_inline {
                self.close_inline_markers();
            }
        }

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
        let mut unchanged = prev_frozen_len + same;
        // When the first changed block is the same block with more text,
        // send only the end of its text.
        let mut text_edit = None;
        let first_new = self.frozen.iter().chain(self.active.iter()).nth(unchanged);
        if let (Some(old), Some(new)) = (prev_active.get(same), first_new) {
            let same_block = old.id == new.id
                && old.depth == new.depth
                && old.parent_id == new.parent_id
                && old.kind == new.kind;
            if same_block {
                text_edit = TextEdit::between(old, new);
                if text_edit.is_some() {
                    unchanged += 1;
                }
            }
        }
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
            text_edit,
            tail,
            frozen_len: to_u32(self.frozen.len()),
            revised,
        }
    }

    /// Extends an open code block at the end of the document without
    /// re-parsing it. Only the new end of the code is looked at and sent, so
    /// a push costs time in proportion to the chunk, not to the block.
    /// Returns `None` if append mode does not apply.
    fn append_code(&mut self) -> Option<StreamPatch> {
        let (start, text) = self.open_code.as_mut()?.scan(&self.buf)?;
        self.seq += 1;
        let unchanged = self.frozen.len() + self.active.len();
        let block = self.active.last_mut()?;
        let old = &block.text.raw;
        let keep = start + common_prefix(&old[start..], &text);
        let insert = &text[keep - start..];
        let text_edit = if keep == old.len() && insert.is_empty() {
            None
        } else {
            let edit = TextEdit {
                block_id: block.id,
                keep_bytes: keep,
                remove_utf16: utf16_len(&old[keep..]),
                insert: insert.to_owned(),
                spans: Vec::new(),
            };
            edit.clone().apply(block);
            Some(edit)
        };
        Some(StreamPatch {
            seq: self.seq,
            unchanged_prefix_len: to_u32(unchanged),
            text_edit,
            tail: Vec::new(),
            frozen_len: to_u32(self.frozen.len()),
            revised: Vec::new(),
        })
    }

    /// Reports a diagram at the end of the document as a code block while its
    /// fence is open.
    fn hold_open_diagram(&mut self) {
        let Some(block) = self.active.last_mut() else {
            return;
        };
        if block.kind != BlockKind::Diagram {
            return;
        }
        let source = usize::try_from(block.id >> 8)
            .ok()
            .and_then(|start| self.buf.get(start..));
        if source.is_some_and(|source| !fence_closed(source)) {
            block.kind = BlockKind::CodeBlock {
                language: Some("mermaid".to_owned()),
                fenced: true,
            };
        }
    }

    /// Re-renders the last active block with its open inline markers
    /// closed, if that leaves the block structure unchanged.
    fn close_inline_markers(&mut self) {
        let Some(last) = self.active.last() else {
            return;
        };
        if !matches!(last.kind, BlockKind::Paragraph | BlockKind::Heading { .. }) {
            return;
        }
        let Ok(start) = usize::try_from(last.id >> 8) else {
            return;
        };
        let insert = start + optimistic::insertion_point(&self.buf[start..]);
        // The block must still be open: no blank line inside it or after it.
        let line_endings = self.buf[insert..].matches('\n').count();
        if line_endings > 1 || has_blank_line(&self.buf[start..insert]) {
            return;
        }
        let closers = optimistic::closers(&self.buf[start..insert]);
        if closers.is_empty() {
            return;
        }
        let mut src = String::with_capacity(self.buf.len() + closers.len());
        src.push_str(&self.buf[..insert]);
        src.push_str(&closers);
        src.push_str(&self.buf[insert..]);
        let region = parse_region(
            &src,
            self.active_start,
            src.len(),
            &self.defs,
            &self.options,
        );

        let n = self.active.len();
        if region.blocks.len() != n || region.blocks[..n - 1] != self.active[..n - 1] {
            return;
        }
        let (old, new) = (&self.active[n - 1], &region.blocks[n - 1]);
        let same_shape = old.id == new.id
            && old.depth == new.depth
            && old.parent_id == new.parent_id
            && std::mem::discriminant(&old.kind) == std::mem::discriminant(&new.kind);
        if same_shape {
            self.active[n - 1] = region.blocks.into_iter().next_back().expect("n > 0");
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

/// Whether the fenced code block at the start of `src`, the last block of
/// the source, has its closing fence. The block may be inside lists and
/// block quotes, whose markers come before each line.
fn fence_closed(src: &str) -> bool {
    let bytes = src.trim_start_matches(' ').as_bytes();
    let Some(&fence) = bytes.first() else {
        return false;
    };
    let length = bytes.iter().take_while(|&&b| b == fence).count();
    src.lines().skip(1).any(|line| {
        let line = line.trim_start_matches(['>', ' ', '\t']).trim_end();
        line.len() >= length && line.bytes().all(|b| b == fence)
    })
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

/// Whether `text` contains a line with only spaces and tabs, other than an
/// incomplete last line.
fn has_blank_line(text: &str) -> bool {
    text.split('\n')
        .rev()
        .skip(1)
        .any(|line| line.bytes().all(|b| matches!(b, b' ' | b'\t' | b'\r')))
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

#[cfg(test)]
mod tests {
    use super::*;
    use proptest::prelude::*;

    /// Streams `chunks` with and without append mode and checks that every
    /// intermediate document is the same. Returns how many pushes used
    /// append mode.
    fn compare_append_mode(text: &str, chunks: &[&str]) -> usize {
        let mut fast = StreamParser::default();
        let mut full = StreamParser {
            append_mode: false,
            ..StreamParser::default()
        };
        let (mut a, mut b) = (Vec::new(), Vec::new());
        let mut appended = 0;
        for (i, chunk) in chunks.iter().enumerate() {
            let was_open = fast.open_code.is_some();
            let pa = fast.push_delta(chunk).unwrap();
            let pb = full.push_delta(chunk).unwrap();
            if was_open && fast.open_code.is_some() {
                appended += 1;
            }
            assert_eq!(pa.frozen_len, pb.frozen_len, "{text:?} chunk {i}");
            pa.apply(&mut a);
            pb.apply(&mut b);
            assert_eq!(a, b, "{text:?} after chunk {i}");
        }
        fast.finish().unwrap().apply(&mut a);
        full.finish().unwrap().apply(&mut b);
        assert_eq!(a, b, "{text:?} after finish");
        assert_eq!(a, crate::parse(text).blocks, "{text:?} vs parse");
        appended
    }

    fn chars(text: &str) -> Vec<&str> {
        text.char_indices()
            .map(|(i, c)| &text[i..i + c.len_utf8()])
            .collect()
    }

    #[test]
    fn append_mode_matches_full_parse_on_fixtures() {
        let dir = concat!(env!("CARGO_MANIFEST_DIR"), "/tests/fixtures");
        let mut appended = 0;
        for entry in std::fs::read_dir(dir).unwrap() {
            let text = std::fs::read_to_string(entry.unwrap().path()).unwrap();
            appended += compare_append_mode(&text, &chars(&text));
        }
        assert!(appended > 0, "append mode was never used");
    }

    #[test]
    fn append_mode_handles_fence_like_lines() {
        let cases = [
            "```rust\nfn main() {\n    let x = 1;\n}\n``\n````\n```",
            "```\na\r\nb\r\n```\r\nafter",
            "~~~\n```\n~~\n   ~~~ \nafter",
            "````\n```\n    ````\n````` \nnext",
            "```\ncode\n```js\nstill code\n```",
            "para\n```\nopen\n\ttabbed\n\0nul\n",
            "> ```\n> quoted\nlazy\n",
            "- ```\n  in list\n",
            "  ```\n  indented\n    more\n  ```\n",
            "```\n\n\n\nblank lines\n\n",
            "```\na\r\r\nb\r",
        ];
        for text in cases {
            compare_append_mode(text, &chars(text));
            compare_append_mode(text, &[text]);
        }
    }

    #[test]
    fn append_mode_is_used_for_open_code() {
        let mut parser = StreamParser::default();
        parser.push_delta("Intro\n\n```rust\n").unwrap();
        assert!(parser.open_code.is_some());
        let patch = parser.push_delta("let a = 1;\n").unwrap();
        assert!(parser.open_code.is_some());
        assert_eq!(patch.unchanged_prefix_len, 2);
        assert!(patch.tail.is_empty());
        let edit = patch.text_edit.unwrap();
        assert_eq!((edit.keep_bytes, edit.remove_utf16), (0, 0));
        assert_eq!(edit.insert, "let a = 1;");
        // Only the new end of the code is sent.
        let edit = parser
            .push_delta("let b = 2;\n")
            .unwrap()
            .text_edit
            .unwrap();
        assert_eq!((edit.keep_bytes, edit.remove_utf16), (10, 0));
        assert_eq!(edit.insert, "\nlet b = 2;");
        // A trailing `\r` is replaced once the next chunk shows the line end.
        let edit = parser.push_delta("x\r").unwrap().text_edit.unwrap();
        assert_eq!(edit.insert, "\nx\r");
        let edit = parser.push_delta("\n").unwrap().text_edit.unwrap();
        assert_eq!(
            (edit.keep_bytes, edit.remove_utf16, edit.insert.as_str()),
            (23, 1, "")
        );
        parser.push_delta("```").unwrap();
        assert!(parser.open_code.is_none());
    }

    proptest! {
        #![proptest_config(ProptestConfig::with_cases(
            std::env::var("SUMI_PROPTEST_CASES").ok().and_then(|v| v.parse().ok()).unwrap_or(500)
        ))]

        #[test]
        fn append_mode_matches_full_parse(
            lines in prop::collection::vec(prop::sample::select(vec![
                "```", "```rust", "~~~", "````", "``", "   ```", "    ```", "``` x",
                "```  ", "code", "  indented", "\tTab", "", "text", "> quote", "- item",
                "[a]: /url", "[a]", "**bold", "`x", "\0", "中文 👨‍👩‍👧",
            ]), 0..24),
            endings in prop::collection::vec(prop::sample::select(vec!["\n", "\r\n", "\r"]), 24),
            sizes in prop::collection::vec(1usize..12, 1..40),
        ) {
            let mut text = String::new();
            for (line, ending) in lines.iter().zip(&endings) {
                text.push_str(line);
                text.push_str(ending);
            }
            // Split at char boundaries with sizes cycling through `sizes`.
            let mut chunks = Vec::new();
            let mut start = 0;
            let mut k = 0;
            while start < text.len() {
                let mut end = (start + sizes[k % sizes.len()]).min(text.len());
                while !text.is_char_boundary(end) {
                    end += 1;
                }
                chunks.push(&text[start..end]);
                start = end;
                k += 1;
            }
            compare_append_mode(&text, &chunks);
        }
    }
}
