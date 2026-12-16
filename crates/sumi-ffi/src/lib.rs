//! UniFFI bindings for `sumi-core`.
//!
//! Only whole values cross the boundary: a [`Document`] from [`parse`] or a
//! [`StreamPatch`] from [`StreamParser`]. There are no per-node callbacks.
//! All entry points are safe to call from background threads.

#![forbid(unsafe_code)]

use std::sync::Mutex;

uniffi::setup_scaffolding!();

/// A parsed Markdown document.
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
pub struct Document {
    /// All blocks in document order, containers before their children.
    pub blocks: Vec<Block>,
    /// The heading outline.
    pub toc: Vec<TocEntry>,
}

/// One block of a document.
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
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
}

/// The kind of a block.
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum BlockKind {
    /// A paragraph.
    Paragraph,
    /// A heading of level 1 to 6.
    Heading { level: u8 },
    /// A block quote container.
    BlockQuote,
    /// A list container. Named `ListBlock` rather than `List` so that the
    /// generated Kotlin code does not shadow `kotlin.collections.List`.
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
    /// A GFM table.
    Table {
        alignments: Vec<Alignment>,
        header: Vec<StyledText>,
        rows: Vec<TableRow>,
    },
}

/// Column alignment of a table.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum Alignment {
    None,
    Left,
    Center,
    Right,
}

/// A table body row.
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
pub struct TableRow {
    pub cells: Vec<StyledText>,
}

/// Plain text with styled ranges in UTF-16 code units.
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
pub struct StyledText {
    pub raw: String,
    pub spans: Vec<TextSpan>,
}

/// A styled range, in UTF-16 code units.
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
pub struct TextSpan {
    pub utf16_start: u32,
    pub utf16_end: u32,
    pub style: SpanStyle,
}

/// Semantic inline style.
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum SpanStyle {
    Emphasis,
    Strong,
    Strikethrough,
    Code,
    Link { url: String, title: String },
    Image { url: String, title: String },
    Html,
}

/// One entry of the heading outline.
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
pub struct TocEntry {
    pub level: u8,
    pub text: String,
    pub block_id: u64,
}

/// How a soft line break appears in the plain text.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, uniffi::Enum)]
pub enum SoftBreak {
    /// As a space, like a web browser.
    #[default]
    Space,
    /// As a newline.
    Newline,
}

/// Parsing options.
#[derive(Clone, Debug, Default, PartialEq, Eq, uniffi::Record)]
pub struct ParseOptions {
    pub soft_break: SoftBreak,
    /// Streaming only: render unclosed inline markers in the block being
    /// written as if they were closed. Frozen blocks are not affected.
    #[uniffi(default = false)]
    pub optimistic_inline: bool,
}

/// An incremental update from [`StreamParser`].
///
/// Apply with: keep the first `unchanged_prefix_len` blocks, append `tail`,
/// then replace the blocks listed in `revised` by id.
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
pub struct StreamPatch {
    pub seq: u64,
    pub unchanged_prefix_len: u32,
    pub tail: Vec<Block>,
    pub frozen_len: u32,
    pub revised: Vec<Block>,
}

/// Errors from [`StreamParser`].
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Error)]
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
#[uniffi::export(default(options = None))]
pub fn parse(markdown: String, options: Option<ParseOptions>) -> Document {
    let options = options.map(Into::into).unwrap_or_default();
    sumi_core::parse_with_options(&markdown, &options).into()
}

/// Sets the checkbox of the GFM task list item `block_id` in `markdown`.
///
/// Returns the edited text, or `None` if `block_id` is not a task list item
/// of `markdown`. Block ids do not change.
#[uniffi::export]
pub fn set_task_checked(markdown: String, block_id: u64, checked: bool) -> Option<String> {
    sumi_core::set_task_checked(&markdown, block_id, checked)
}

/// What a code token is. Code between tokens is plain text.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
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
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Record)]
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
#[uniffi::export]
pub fn highlight_code(code: String, language: String) -> Vec<CodeToken> {
    highlight::tokens(&code, &language)
}

/// The language names and aliases that [`highlight_code`] knows.
#[uniffi::export]
pub fn highlight_languages() -> Vec<String> {
    highlight::languages()
}

mod highlight {
    use super::{CodeToken, CodeTokenKind};
    use sumi_highlight::TokenKind as K;

    pub fn tokens(code: &str, language: &str) -> Vec<CodeToken> {
        sumi_highlight::highlight(code, language)
            .into_iter()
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
#[derive(uniffi::Object)]
pub struct StreamParser {
    inner: Mutex<sumi_core::StreamParser>,
}

#[uniffi::export]
impl StreamParser {
    /// Creates a streaming parser.
    #[uniffi::constructor(default(options = None))]
    pub fn new(options: Option<ParseOptions>) -> Self {
        let options = options.map(Into::into).unwrap_or_default();
        Self {
            inner: Mutex::new(sumi_core::StreamParser::new(options)),
        }
    }

    /// Appends a chunk of Markdown and returns the resulting patch.
    pub fn push_delta(&self, chunk: String) -> Result<StreamPatch, SumiError> {
        self.lock()
            .push_delta(&chunk)
            .map(Into::into)
            .map_err(Into::into)
    }

    /// Ends the stream, freezing every block, and returns the final patch.
    pub fn finish(&self) -> Result<StreamPatch, SumiError> {
        self.lock().finish().map(Into::into).map_err(Into::into)
    }

    /// A snapshot of the current document.
    pub fn document(&self) -> Document {
        self.lock().document().into()
    }
}

impl StreamParser {
    fn lock(&self) -> std::sync::MutexGuard<'_, sumi_core::StreamParser> {
        // A panic while holding the lock leaves the parser in a consistent
        // state between calls, so a poisoned lock can be reused.
        self.inner.lock().unwrap_or_else(|e| e.into_inner())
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

impl From<sumi_core::Document> for Document {
    fn from(d: sumi_core::Document) -> Self {
        Self {
            blocks: d.blocks.into_iter().map(Into::into).collect(),
            toc: d.toc.into_iter().map(Into::into).collect(),
        }
    }
}

impl From<sumi_core::StreamPatch> for StreamPatch {
    fn from(p: sumi_core::StreamPatch) -> Self {
        Self {
            seq: p.seq,
            unchanged_prefix_len: p.unchanged_prefix_len,
            tail: p.tail.into_iter().map(Into::into).collect(),
            frozen_len: p.frozen_len,
            revised: p.revised.into_iter().map(Into::into).collect(),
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
            spans: t
                .spans
                .into_iter()
                .map(|s| TextSpan {
                    utf16_start: s.utf16_start,
                    utf16_end: s.utf16_end,
                    style: s.style.into(),
                })
                .collect(),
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

    #[test]
    fn stream_parser_matches_parse() {
        let src = "# Title\n\nSome *text* with [a][r].\n\n- one\n- two\n\n[r]: /x\n";
        let parser = StreamParser::new(None);
        let mut blocks: Vec<Block> = Vec::new();
        let mut apply = |p: StreamPatch| {
            blocks.truncate(p.unchanged_prefix_len as usize);
            blocks.extend(p.tail);
            for r in p.revised {
                let slot = blocks.iter_mut().find(|b| b.id == r.id).unwrap();
                *slot = r;
            }
        };
        for c in src.chars() {
            apply(parser.push_delta(c.to_string()).unwrap());
        }
        apply(parser.finish().unwrap());
        assert_eq!(blocks, parse(src.into(), None).blocks);
        assert_eq!(
            parser.push_delta("x".into()),
            Err(SumiError::AlreadyFinished)
        );
    }

    #[test]
    fn stream_parser_is_send_and_sync() {
        fn assert_send_sync<T: Send + Sync>() {}
        assert_send_sync::<StreamParser>();
    }
}
