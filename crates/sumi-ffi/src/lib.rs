//! Bindings for `sumi-core`: C exports for the hand-written Swift bindings on
//! Apple platforms (the `capi` feature, see `capi` and
//! `include/sumi_ffi.h`) and JNI exports for the hand-written Kotlin bindings
//! on Android (the `jni` feature). Both return values in one flat binary
//! format, see `flat`.
//!
//! Only whole values cross the boundary: a [`Document`] from [`parse`] or a
//! [`StreamPatch`] from [`StreamParser`]. There are no per-node callbacks.
//! All entry points are safe to call from background threads.
//!
//! While streaming, a patch carries only what changed: text appended to the
//! block being written travels as a [`TextEdit`], and with
//! [`ParseOptions::highlight_code`] the syntax tokens of code blocks are
//! computed here, incrementally, so that the renderer neither sends the code
//! back for highlighting nor lexes it again.

// Only the `capi` and `jni` modules, which export functions to other
// languages, may use `unsafe`.
#![cfg_attr(not(any(feature = "capi", feature = "jni")), forbid(unsafe_code))]

use std::collections::HashMap;
use std::sync::Mutex;

#[cfg(feature = "capi")]
pub mod capi;
#[cfg(any(feature = "capi", feature = "jni", test))]
mod flat;
#[cfg(feature = "jni")]
mod jni;

/// A parsed Markdown document.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Document {
    /// All blocks in document order, containers before their children.
    pub blocks: Vec<Block>,
    /// The heading outline.
    pub toc: Vec<TocEntry>,
}

/// One block of a document.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Block {
    /// Stable id: `(start_offset << 8) | depth`.
    pub id: u64,
    /// Nesting depth; top-level blocks have depth 0.
    pub depth: u8,
    /// The enclosing container's id.
    pub parent_id: Option<u64>,
    /// What kind of block this is.
    pub kind: BlockKind,
    /// Inline content (empty for containers, breaks and tables).
    pub text: StyledText,
    /// The syntax tokens of a code block's text, when parsed with
    /// [`ParseOptions::highlight_code`]; empty for unknown languages. `None`
    /// for other blocks, or when highlighting is off.
    pub code_tokens: Option<Vec<CodeToken>>,
}

/// The kind of a block.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum BlockKind {
    /// A paragraph.
    Paragraph,
    /// A heading of level 1 to 6.
    Heading { level: u8 },
    /// A block quote container.
    BlockQuote,
    /// A list container. Named `ListBlock` rather than `List` so that the
    /// Kotlin type does not shadow `kotlin.collections.List`.
    ListBlock {
        ordered: bool,
        start: u64,
        tight: bool,
    },
    /// A list item container; `task` is set for task list items.
    ListItem { task: Option<bool> },
    /// A code block; `text.raw` holds the code.
    CodeBlock {
        language: Option<String>,
        fenced: bool,
    },
    /// A raw HTML block; `text.raw` holds the HTML.
    HtmlBlock,
    /// A thematic break.
    ThematicBreak,
    /// A formula on a line of its own; `text.raw` holds the LaTeX source.
    /// Lay it out with [`math_layout`] in display style.
    Math,
    /// A Mermaid diagram; `text.raw` holds its source. Lay it out with
    /// [`diagram_layout`].
    Diagram,
    /// A GFM table.
    Table {
        alignments: Vec<Alignment>,
        header: Vec<StyledText>,
        rows: Vec<TableRow>,
    },
}

/// Column alignment of a table.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Alignment {
    None,
    Left,
    Center,
    Right,
}

/// A table body row.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TableRow {
    pub cells: Vec<StyledText>,
}

/// Plain text with styled ranges in UTF-16 code units.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct StyledText {
    pub raw: String,
    pub spans: Vec<TextSpan>,
}

/// A styled range, in UTF-16 code units.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TextSpan {
    pub utf16_start: u32,
    pub utf16_end: u32,
    pub style: SpanStyle,
}

/// Semantic inline style.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum SpanStyle {
    Emphasis,
    Strong,
    Strikethrough,
    Code,
    Link {
        url: String,
        title: String,
    },
    Image {
        url: String,
        title: String,
    },
    Html,
    /// A formula within the text. The range covers one U+FFFC character
    /// that stands for it; lay it out with [`math_layout`].
    Math {
        latex: String,
        display: bool,
    },
}

/// One entry of the heading outline.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TocEntry {
    pub level: u8,
    pub text: String,
    pub block_id: u64,
}

/// How a soft line break appears in the plain text.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum SoftBreak {
    /// As a space, like a web browser.
    #[default]
    Space,
    /// As a newline.
    Newline,
}

/// Parsing options.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct ParseOptions {
    pub soft_break: SoftBreak,
    /// Streaming only: render unclosed inline markers in the block being
    /// written as if they were closed. Frozen blocks are not affected.
    pub optimistic_inline: bool,
    /// Fill in [`Block::code_tokens`] for code blocks. While streaming, the
    /// tokens of an open code block are updated incrementally and sent in
    /// [`TextEdit::tokens`].
    pub highlight_code: bool,
    /// Recognize LaTeX math: `$...$`, `$$...$$` and `math` code blocks.
    pub math: bool,
    /// Turn `mermaid` code blocks into [`BlockKind::Diagram`] blocks. While
    /// streaming, a block stays a code block until its fence is closed.
    pub diagrams: bool,
}

/// An incremental update from [`StreamParser`].
///
/// Apply with: keep the first `unchanged_prefix_len` blocks, apply
/// `text_edit` to the last kept block, append `tail`, then replace the
/// blocks listed in `revised` by id.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct StreamPatch {
    pub seq: u64,
    pub unchanged_prefix_len: u32,
    /// A change at the end of the last kept block's text. While a block is
    /// being written, such as an open code block, only its new text crosses
    /// the boundary instead of the whole block.
    pub text_edit: Option<TextEdit>,
    pub tail: Vec<Block>,
    pub frozen_len: u32,
    pub revised: Vec<Block>,
}

/// A change at the end of a block's text. The block's id, depth, parent and
/// kind stay the same.
///
/// To apply: remove the last `remove_utf16` UTF-16 code units of
/// `text.raw`, append `insert`, set `text.spans` to `spans`, and apply
/// `tokens` to `code_tokens`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TextEdit {
    /// The id of the edited block, the last block the patch keeps.
    pub block_id: u64,
    /// UTF-16 code units removed from the end of the text, usually 0.
    pub remove_utf16: u32,
    /// Text appended after the removal.
    pub insert: String,
    /// All spans of the new text. Empty for code blocks.
    pub spans: Vec<TextSpan>,
    /// New syntax tokens of a highlighted code block.
    pub tokens: Option<TokenEdit>,
}

/// New syntax tokens for the end of a code block: drop the tokens that start
/// at or after `from_utf16` and append `tokens`. No token spans
/// `from_utf16`, so the tokens before it stay valid.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TokenEdit {
    pub from_utf16: u32,
    pub tokens: Vec<CodeToken>,
}

/// Errors from [`StreamParser`].
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum SumiError {
    /// The stream was already finished.
    AlreadyFinished,
}

impl std::fmt::Display for SumiError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            SumiError::AlreadyFinished => f.write_str("the stream has already been finished"),
        }
    }
}

impl std::error::Error for SumiError {}

/// Parses a Markdown document.
pub fn parse(markdown: String, options: Option<ParseOptions>) -> Document {
    parse_str(&markdown, options)
}

/// [`parse`] without taking ownership of the text.
pub(crate) fn parse_str(markdown: &str, options: Option<ParseOptions>) -> Document {
    let highlight = options.as_ref().is_some_and(|o| o.highlight_code);
    let options = options.map(Into::into).unwrap_or_default();
    document(sumi_core::parse_with_options(markdown, &options), highlight)
}

/// Option bits of the C and JNI exports: [`SoftBreak::Newline`] instead of
/// [`SoftBreak::Space`].
pub(crate) const SOFT_BREAK_NEWLINE: u32 = 1;
/// Option bit: [`ParseOptions::optimistic_inline`].
pub(crate) const OPTIMISTIC_INLINE: u32 = 2;
/// Option bit: [`ParseOptions::highlight_code`].
pub(crate) const HIGHLIGHT_CODE: u32 = 4;
/// Option bit: [`ParseOptions::math`].
pub(crate) const MATH: u32 = 8;
/// Option bit: [`ParseOptions::diagrams`].
pub(crate) const DIAGRAMS: u32 = 16;

/// The options that the option bits of the C and JNI exports stand for.
/// Unknown bits are ignored.
#[cfg_attr(not(any(feature = "capi", feature = "jni")), allow(dead_code))]
pub(crate) fn options_from_flags(flags: u32) -> Option<ParseOptions> {
    Some(ParseOptions {
        soft_break: if flags & SOFT_BREAK_NEWLINE != 0 {
            SoftBreak::Newline
        } else {
            SoftBreak::Space
        },
        optimistic_inline: flags & OPTIMISTIC_INLINE != 0,
        highlight_code: flags & HIGHLIGHT_CODE != 0,
        math: flags & MATH != 0,
        diagrams: flags & DIAGRAMS != 0,
    })
}

fn document(d: sumi_core::Document, highlight: bool) -> Document {
    Document {
        blocks: d.blocks.into_iter().map(|b| block(b, highlight)).collect(),
        toc: d.toc.into_iter().map(Into::into).collect(),
    }
}

/// Converts a block, highlighting it from scratch if it is a code block and
/// `highlight` is set.
fn block(b: sumi_core::Block, highlight: bool) -> Block {
    let tokens = if highlight { code_language(&b) } else { None }
        .map(|language| highlight::tokens(&b.text.raw, language));
    let mut block = Block::from(b);
    block.code_tokens = tokens;
    block
}

/// The language of a code block, empty when it has none. `None` for other
/// blocks.
fn code_language(b: &sumi_core::Block) -> Option<&str> {
    match &b.kind {
        sumi_core::BlockKind::CodeBlock { language, .. } => Some(language.as_deref().unwrap_or("")),
        _ => None,
    }
}

pub use sumi_math::{MathError, MathFont, MathItem, MathLayout, PathCommand as MathPathCommand};

/// Lays out a LaTeX formula: the `latex` of a [`SpanStyle::Math`], or the
/// text of a [`BlockKind::Math`] block with `display` set. See
/// [`sumi_math::layout`].
pub fn math_layout(latex: String, display: bool) -> Result<MathLayout, MathError> {
    sumi_math::layout(&latex, display)
}

pub use sumi_diagram::{
    DiagramError, DiagramItem, DiagramLayout, DiagramText, Palette as DiagramPalette,
    PathCommand as DiagramPathCommand, Stroke as DiagramStroke, TextAnchor, TextRun,
};

/// Lays out a Mermaid diagram, the text of a [`BlockKind::Diagram`] block,
/// in the colors of `palette`. See [`sumi_diagram::layout`].
pub fn diagram_layout(
    source: String,
    palette: DiagramPalette,
) -> Result<DiagramLayout, DiagramError> {
    sumi_diagram::layout(&source, &palette)
}

/// `markdown` as one self-contained HTML page titled `title`, read as
/// SumiApp reads it (with math and diagrams) and with highlighted code: see
/// [`sumi_html::render_page`]. `css`, when not empty, replaces the built-in
/// style sheet; `print` keeps its light look alone, for paper and PDF.
pub fn render_html(markdown: String, title: String, css: String, print: bool) -> String {
    let mut options = sumi_html::HtmlOptions::new(title);
    options.print = print;
    if !css.is_empty() {
        options.css = Some(css);
    }
    sumi_html::render_page(&markdown, &options)
}

/// Sets the checkbox of the GFM task list item `block_id` in `markdown`.
///
/// Returns the edited text, or `None` if `block_id` is not a task list item
/// of `markdown`. Block ids do not change.
pub fn set_task_checked(markdown: String, block_id: u64, checked: bool) -> Option<String> {
    sumi_core::set_task_checked(&markdown, block_id, checked)
}

/// What a code token is. Code between tokens is plain text.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CodeTokenKind {
    /// A reserved word, such as `fn`, `if` or `return`.
    Keyword,
    /// A type name.
    Type,
    /// A built-in constant, such as `true` or `nil`.
    Constant,
    /// A string or character literal.
    String,
    /// A number literal.
    Number,
    /// A comment.
    Comment,
    /// The name of a called or declared function, or a macro.
    Function,
    /// An attribute, annotation, decorator or preprocessor directive.
    Attribute,
    /// A variable reference in shell code, such as `$HOME`.
    Variable,
    /// A key in a data format, such as a JSON object key.
    Property,
}

/// One token of highlighted code, with UTF-16 offsets into the code.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct CodeToken {
    pub kind: CodeTokenKind,
    pub utf16_start: u32,
    pub utf16_end: u32,
}

/// Splits code into semantic tokens for syntax highlighting. `language` is
/// a code block's info string, such as `rust` or `ts`.
///
/// Returns no tokens for unknown languages, including languages left out of
/// the build (see the `highlight` feature of this crate).
pub fn highlight_code(code: String, language: String) -> Vec<CodeToken> {
    highlight::tokens(&code, &language)
}

/// The language names and aliases that [`highlight_code`] knows.
pub fn highlight_languages() -> Vec<String> {
    highlight::languages()
}

mod highlight {
    use super::{CodeToken, CodeTokenKind};
    use sumi_highlight::TokenKind as K;

    pub fn tokens(code: &str, language: &str) -> Vec<CodeToken> {
        convert(&sumi_highlight::highlight(code, language))
    }

    pub fn convert(tokens: &[sumi_highlight::Token]) -> Vec<CodeToken> {
        tokens
            .iter()
            .map(|t| CodeToken {
                kind: match t.kind {
                    K::Keyword => CodeTokenKind::Keyword,
                    K::Type => CodeTokenKind::Type,
                    K::Constant => CodeTokenKind::Constant,
                    K::String => CodeTokenKind::String,
                    K::Number => CodeTokenKind::Number,
                    K::Comment => CodeTokenKind::Comment,
                    K::Function => CodeTokenKind::Function,
                    K::Attribute => CodeTokenKind::Attribute,
                    K::Variable => CodeTokenKind::Variable,
                    K::Property => CodeTokenKind::Property,
                },
                utf16_start: t.utf16_start,
                utf16_end: t.utf16_end,
            })
            .collect()
    }

    pub fn languages() -> Vec<String> {
        sumi_highlight::language_names()
            .into_iter()
            .map(String::from)
            .collect()
    }
}

/// Incremental parser for streaming Markdown, such as LLM output.
///
/// The parser locks internally, so it can be shared across threads; calls on
/// one instance should still be made in order by a single producer.
pub struct StreamParser {
    inner: Mutex<Stream>,
}

struct Stream {
    parser: sumi_core::StreamParser,
    highlight: bool,
    /// Highlighters of the code blocks the last patch sent or edited, by
    /// block id.
    code: HashMap<u64, sumi_highlight::IncrementalHighlighter>,
}

impl StreamParser {
    /// Creates a streaming parser.
    pub fn new(options: Option<ParseOptions>) -> Self {
        let highlight = options.as_ref().is_some_and(|o| o.highlight_code);
        let options = options.map(Into::into).unwrap_or_default();
        Self {
            inner: Mutex::new(Stream {
                parser: sumi_core::StreamParser::new(options),
                highlight,
                code: HashMap::new(),
            }),
        }
    }

    /// Appends a chunk of Markdown and returns the resulting patch.
    pub fn push_delta(&self, chunk: String) -> Result<StreamPatch, SumiError> {
        self.push_str(&chunk)
    }

    /// Ends the stream, freezing every block, and returns the final patch.
    pub fn finish(&self) -> Result<StreamPatch, SumiError> {
        let mut stream = self.lock();
        let patch = stream.parser.finish()?;
        Ok(stream.convert(patch))
    }

    /// A snapshot of the current document.
    pub fn document(&self) -> Document {
        let stream = self.lock();
        document(stream.parser.document(), stream.highlight)
    }
}

impl StreamParser {
    /// [`Self::push_delta`] without taking ownership of the chunk.
    #[cfg_attr(not(any(feature = "capi", test)), allow(dead_code))]
    pub(crate) fn push_str(&self, chunk: &str) -> Result<StreamPatch, SumiError> {
        let mut stream = self.lock();
        let patch = stream.parser.push_delta(chunk)?;
        Ok(stream.convert(patch))
    }

    fn lock(&self) -> std::sync::MutexGuard<'_, Stream> {
        // A panic while holding the lock leaves the parser in a consistent
        // state between calls, so a poisoned lock can be reused.
        self.inner.lock().unwrap_or_else(|e| e.into_inner())
    }
}

impl Stream {
    /// Converts a core patch, highlighting the code it sends or edits.
    fn convert(&mut self, p: sumi_core::StreamPatch) -> StreamPatch {
        if !self.highlight {
            return StreamPatch {
                seq: p.seq,
                unchanged_prefix_len: p.unchanged_prefix_len,
                text_edit: p.text_edit.map(|e| text_edit(e, None)),
                tail: p.tail.into_iter().map(Into::into).collect(),
                frozen_len: p.frozen_len,
                revised: p.revised.into_iter().map(Into::into).collect(),
            };
        }
        let mut code = std::mem::take(&mut self.code);
        let mut kept = HashMap::new();

        let text_edit = p.text_edit.map(|e| {
            let tokens = self
                .parser
                .block(e.block_id)
                .and_then(|b| code_language(b).map(|l| (b, l)))
                .map(|(b, language)| {
                    // A block the last patch did not touch is unchanged since
                    // its highlighter last saw it.
                    let (mut h, unchanged) = match code.remove(&b.id) {
                        Some(h) => (h, e.keep_bytes),
                        None => (sumi_highlight::IncrementalHighlighter::new(language), 0),
                    };
                    let (from, tokens) = h.update(&b.text.raw, unchanged);
                    let edit = TokenEdit {
                        from_utf16: from,
                        tokens: highlight::convert(tokens),
                    };
                    kept.insert(b.id, h);
                    edit
                });
            text_edit(e, tokens)
        });

        let tail = p
            .tail
            .into_iter()
            .map(|b| {
                let Some(language) = code_language(&b) else {
                    return Block::from(b);
                };
                let mut h = sumi_highlight::IncrementalHighlighter::new(language);
                let tokens = highlight::convert(h.update(&b.text.raw, 0).1);
                kept.insert(b.id, h);
                let mut block = Block::from(b);
                block.code_tokens = Some(tokens);
                block
            })
            .collect();

        self.code = kept;
        StreamPatch {
            seq: p.seq,
            unchanged_prefix_len: p.unchanged_prefix_len,
            text_edit,
            tail,
            frozen_len: p.frozen_len,
            revised: p.revised.into_iter().map(|b| block(b, true)).collect(),
        }
    }
}

fn text_edit(e: sumi_core::TextEdit, tokens: Option<TokenEdit>) -> TextEdit {
    TextEdit {
        block_id: e.block_id,
        remove_utf16: e.remove_utf16,
        insert: e.insert,
        spans: e.spans.into_iter().map(Into::into).collect(),
        tokens,
    }
}

// Conversions from the core types.

impl From<ParseOptions> for sumi_core::ParseOptions {
    fn from(o: ParseOptions) -> Self {
        sumi_core::ParseOptions {
            soft_break: match o.soft_break {
                SoftBreak::Space => sumi_core::SoftBreak::Space,
                SoftBreak::Newline => sumi_core::SoftBreak::Newline,
            },
            optimistic_inline: o.optimistic_inline,
            math: o.math,
            diagrams: o.diagrams,
        }
    }
}

impl From<sumi_core::StreamError> for SumiError {
    fn from(e: sumi_core::StreamError) -> Self {
        match e {
            sumi_core::StreamError::AlreadyFinished => SumiError::AlreadyFinished,
        }
    }
}

impl From<sumi_core::Block> for Block {
    fn from(b: sumi_core::Block) -> Self {
        Self {
            id: b.id,
            depth: b.depth,
            parent_id: b.parent_id,
            kind: b.kind.into(),
            text: b.text.into(),
            code_tokens: None,
        }
    }
}

impl From<sumi_core::BlockKind> for BlockKind {
    fn from(k: sumi_core::BlockKind) -> Self {
        use sumi_core::BlockKind as K;
        match k {
            K::Paragraph => Self::Paragraph,
            K::Heading { level } => Self::Heading { level },
            K::BlockQuote => Self::BlockQuote,
            K::List {
                ordered,
                start,
                tight,
            } => Self::ListBlock {
                ordered,
                start,
                tight,
            },
            K::ListItem { task } => Self::ListItem { task },
            K::CodeBlock { language, fenced } => Self::CodeBlock { language, fenced },
            K::HtmlBlock => Self::HtmlBlock,
            K::ThematicBreak => Self::ThematicBreak,
            K::Math => Self::Math,
            K::Diagram => Self::Diagram,
            K::Table {
                alignments,
                header,
                rows,
            } => Self::Table {
                alignments: alignments.into_iter().map(Into::into).collect(),
                header: header.into_iter().map(Into::into).collect(),
                rows: rows
                    .into_iter()
                    .map(|r| TableRow {
                        cells: r.cells.into_iter().map(Into::into).collect(),
                    })
                    .collect(),
            },
        }
    }
}

impl From<sumi_core::Alignment> for Alignment {
    fn from(a: sumi_core::Alignment) -> Self {
        match a {
            sumi_core::Alignment::None => Self::None,
            sumi_core::Alignment::Left => Self::Left,
            sumi_core::Alignment::Center => Self::Center,
            sumi_core::Alignment::Right => Self::Right,
        }
    }
}

impl From<sumi_core::StyledText> for StyledText {
    fn from(t: sumi_core::StyledText) -> Self {
        Self {
            raw: t.raw,
            spans: t.spans.into_iter().map(Into::into).collect(),
        }
    }
}

impl From<sumi_core::TextSpan> for TextSpan {
    fn from(s: sumi_core::TextSpan) -> Self {
        Self {
            utf16_start: s.utf16_start,
            utf16_end: s.utf16_end,
            style: s.style.into(),
        }
    }
}

impl From<sumi_core::SpanStyle> for SpanStyle {
    fn from(s: sumi_core::SpanStyle) -> Self {
        use sumi_core::SpanStyle as S;
        match s {
            S::Emphasis => Self::Emphasis,
            S::Strong => Self::Strong,
            S::Strikethrough => Self::Strikethrough,
            S::Code => Self::Code,
            S::Link { url, title } => Self::Link { url, title },
            S::Image { url, title } => Self::Image { url, title },
            S::Html => Self::Html,
            S::Math { latex, display } => Self::Math { latex, display },
        }
    }
}

impl From<sumi_core::TocEntry> for TocEntry {
    fn from(e: sumi_core::TocEntry) -> Self {
        Self {
            level: e.level,
            text: e.text,
            block_id: e.block_id,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn highlight_crosses_the_boundary() {
        let tokens = highlight_code("let 名 = \"👋\";".into(), "rust".into());
        assert_eq!(
            tokens,
            [
                CodeToken {
                    kind: CodeTokenKind::Keyword,
                    utf16_start: 0,
                    utf16_end: 3
                },
                CodeToken {
                    kind: CodeTokenKind::String,
                    utf16_start: 8,
                    utf16_end: 12
                },
            ]
        );
        assert!(highlight_languages().iter().any(|l| l == "swift"));
    }

    #[test]
    fn parse_crosses_the_boundary() {
        let doc = parse("# Hi\n\n**x**".into(), None);
        assert_eq!(doc.blocks.len(), 2);
        assert_eq!(doc.toc[0].text, "Hi");
        assert_eq!(doc.blocks[1].text.spans[0].style, SpanStyle::Strong);
    }

    /// Applies a patch the way the Swift and Kotlin stores do, on UTF-16
    /// offsets.
    fn apply(blocks: &mut Vec<Block>, p: StreamPatch) {
        blocks.truncate(p.unchanged_prefix_len as usize);
        if let Some(edit) = p.text_edit {
            let block = blocks.last_mut().unwrap();
            assert_eq!(block.id, edit.block_id);
            let mut units: Vec<u16> = block.text.raw.encode_utf16().collect();
            units.truncate(units.len() - edit.remove_utf16 as usize);
            units.extend(edit.insert.encode_utf16());
            block.text.raw = String::from_utf16(&units).unwrap();
            block.text.spans = edit.spans;
            if let Some(update) = edit.tokens {
                let tokens = block.code_tokens.get_or_insert_with(Vec::new);
                tokens.retain(|t| t.utf16_start < update.from_utf16);
                assert!(tokens.iter().all(|t| t.utf16_end <= update.from_utf16));
                tokens.extend(update.tokens);
            }
        }
        blocks.extend(p.tail);
        for r in p.revised {
            let slot = blocks.iter_mut().find(|b| b.id == r.id).unwrap();
            *slot = r;
        }
    }

    fn stream(src: &str, chunk: usize, options: Option<ParseOptions>) -> (Vec<Block>, usize) {
        let parser = StreamParser::new(options);
        let mut blocks: Vec<Block> = Vec::new();
        let mut edits = 0;
        let chars: Vec<char> = src.chars().collect();
        for piece in chars.chunks(chunk) {
            let patch = parser.push_delta(piece.iter().collect()).unwrap();
            edits += usize::from(patch.text_edit.is_some());
            apply(&mut blocks, patch);
        }
        apply(&mut blocks, parser.finish().unwrap());
        assert_eq!(
            parser.push_delta("x".into()),
            Err(SumiError::AlreadyFinished)
        );
        (blocks, edits)
    }

    #[test]
    fn stream_parser_matches_parse() {
        let src = "# Title\n\nSome *text* with [a][r].\n\n- one\n- two\n\n[r]: /x\n";
        let (blocks, _) = stream(src, 1, None);
        assert_eq!(blocks, parse(src.into(), None).blocks);
    }

    #[test]
    fn highlighted_stream_matches_parse() {
        let options = ParseOptions {
            optimistic_inline: true,
            highlight_code: true,
            ..ParseOptions::default()
        };
        let mut src = String::from("Intro *text* 👋\n\n```rust\n");
        for i in 0..60 {
            src.push_str(&format!("let v{i} = \"名{i}\"; /* c\r\n */ // ok\n"));
        }
        src.push_str("```\n\n```python\ndef f():\n    return '''multi\nline'''\n\n```txt\nplain\n");
        let expected = parse(src.clone(), Some(options.clone())).blocks;
        let code = expected.iter().find(|b| b.code_tokens.is_some()).unwrap();
        assert!(!code.code_tokens.as_ref().unwrap().is_empty());
        for chunk in [1, 3, 7, 40, 1000] {
            let (blocks, edits) = stream(&src, chunk, Some(options.clone()));
            assert_eq!(blocks, expected, "chunk {chunk}");
            if chunk < 100 {
                assert!(edits > 0, "chunk {chunk}");
            }
        }
        // Without highlighting there are no tokens.
        assert!(parse(src, None)
            .blocks
            .iter()
            .all(|b| b.code_tokens.is_none()));

        let dir = concat!(env!("CARGO_MANIFEST_DIR"), "/../sumi-core/tests/fixtures");
        for entry in std::fs::read_dir(dir).unwrap() {
            let src = std::fs::read_to_string(entry.unwrap().path()).unwrap();
            let expected = parse(src.clone(), Some(options.clone())).blocks;
            for chunk in [1, 5, 17] {
                assert_eq!(stream(&src, chunk, Some(options.clone())).0, expected);
            }
        }
    }

    #[test]
    fn open_code_sends_only_new_text() {
        let options = ParseOptions {
            highlight_code: true,
            ..ParseOptions::default()
        };
        let parser = StreamParser::new(Some(options));
        parser.push_delta("```rust\n".into()).unwrap();
        let line = "let value = compute(index, &mut state); // step\n";
        let mut code_len = 0;
        for _ in 0..100 {
            let patch = parser.push_delta(line.into()).unwrap();
            assert!(patch.tail.is_empty());
            let edit = patch.text_edit.unwrap();
            assert_eq!(edit.remove_utf16, 0);
            // The new line, with the line break before it.
            assert_eq!(edit.insert.trim_start_matches('\n'), line.trim_end());
            code_len += edit.insert.len();
            let tokens = edit.tokens.unwrap();
            // Lexing resumed near the end, not from the start.
            assert!(code_len - tokens.from_utf16 as usize <= 512);
        }
    }

    #[test]
    fn stream_parser_is_send_and_sync() {
        fn assert_send_sync<T: Send + Sync>() {}
        assert_send_sync::<StreamParser>();
    }
}
