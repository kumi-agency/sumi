//! The flat, render-oriented intermediate representation.
//!
//! A [`Document`] is a flat list of [`Block`]s. Container structures such as
//! block quotes, lists and list items are themselves blocks; their children
//! follow them in document order and point back to them through
//! [`Block::parent_id`]. Every leaf block carries its inline content as a
//! [`StyledText`]: the plain text plus a list of styled ranges expressed in
//! UTF-16 code units, ready for `NSAttributedString` and `AnnotatedString`.

/// A parsed Markdown document.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Document {
    /// All blocks in document order, containers before their children.
    pub blocks: Vec<Block>,
    /// The heading outline of the document, in document order.
    pub toc: Vec<TocEntry>,
}

impl Document {
    /// Builds a document from a list of blocks, deriving the outline.
    pub fn from_blocks(blocks: Vec<Block>) -> Self {
        let toc = table_of_contents(&blocks);
        Self { blocks, toc }
    }
}

/// One block of a document.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Block {
    /// Stable identifier, derived from the block's start byte offset in the
    /// source and its nesting depth: `(start_offset << 8) | depth`.
    ///
    /// The same input always produces the same ids, whether it is parsed in
    /// one pass or streamed in chunks.
    pub id: u64,
    /// Nesting depth. Top-level blocks have depth 0.
    pub depth: u8,
    /// The id of the enclosing container block, if any.
    pub parent_id: Option<u64>,
    /// What kind of block this is.
    pub kind: BlockKind,
    /// Inline content. Empty for containers, thematic breaks and tables.
    /// For code blocks and HTML blocks this is the literal source text with
    /// no spans.
    pub text: StyledText,
}

/// The kind of a [`Block`].
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum BlockKind {
    /// A paragraph of inline content.
    Paragraph,
    /// An ATX or setext heading.
    Heading {
        /// Heading level, 1 to 6.
        level: u8,
    },
    /// A block quote container. Its content follows as child blocks.
    BlockQuote,
    /// A list container. Its items follow as child blocks.
    List {
        /// Whether this is an ordered list.
        ordered: bool,
        /// The start number of an ordered list (1 for unordered lists).
        start: u64,
        /// Whether the list is tight (no blank lines between items).
        tight: bool,
    },
    /// A list item container. Its content follows as child blocks.
    ListItem {
        /// `Some(checked)` for GFM task list items.
        task: Option<bool>,
    },
    /// A fenced or indented code block.
    CodeBlock {
        /// The first word of the fence's info string, if any.
        language: Option<String>,
        /// Whether the block was fenced (as opposed to indented).
        fenced: bool,
    },
    /// A raw HTML block, kept as literal text.
    HtmlBlock,
    /// A thematic break (`---`, `***`, `___`).
    ThematicBreak,
    /// A formula on a line of its own: a paragraph that holds nothing but
    /// one `$$...$$`, or a fenced code block with the language `math`. The
    /// block's text is the LaTeX source, with no spans. Only produced with
    /// [`ParseOptions::math`](crate::ParseOptions::math).
    Math,
    /// A Mermaid diagram: a fenced code block with the language `mermaid`.
    /// The block's text is the diagram's source, with no spans. Only
    /// produced with [`ParseOptions::diagrams`](crate::ParseOptions::diagrams).
    Diagram,
    /// A GFM table.
    Table {
        /// Column alignments, one per column.
        alignments: Vec<Alignment>,
        /// The header row cells.
        header: Vec<StyledText>,
        /// The body rows.
        rows: Vec<TableRow>,
    },
}

impl BlockKind {
    /// Returns `true` for blocks that only group other blocks.
    pub fn is_container(&self) -> bool {
        matches!(
            self,
            BlockKind::BlockQuote | BlockKind::List { .. } | BlockKind::ListItem { .. }
        )
    }
}

/// Horizontal alignment of a table column.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Alignment {
    /// No alignment specified.
    None,
    /// Left aligned.
    Left,
    /// Centered.
    Center,
    /// Right aligned.
    Right,
}

/// A table body row.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct TableRow {
    /// One styled text per cell.
    pub cells: Vec<StyledText>,
}

/// Plain text with styled ranges.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct StyledText {
    /// The rendered plain text (no Markdown syntax).
    pub raw: String,
    /// Styled ranges over `raw`, sorted by start; an enclosing span comes
    /// before the spans nested inside it.
    pub spans: Vec<TextSpan>,
}

impl StyledText {
    /// Length of `raw` in UTF-16 code units.
    pub fn utf16_len(&self) -> u32 {
        utf16_len(&self.raw)
    }

    /// The text with each formula written out as its LaTeX source between
    /// dollar signs, for places that show plain text, such as the outline.
    /// The same as `raw` when the text has no formula.
    pub fn plain_text(&self) -> String {
        let mut formulas = self.spans.iter().filter_map(|s| match &s.style {
            SpanStyle::Math { latex, display } => Some((s.utf16_start, latex, *display)),
            _ => None,
        });
        let Some(mut next) = formulas.next() else {
            return self.raw.clone();
        };
        let mut out = String::with_capacity(self.raw.len());
        let mut offset = 0u32;
        for c in self.raw.chars() {
            if c == MATH_PLACEHOLDER && offset == next.0 {
                let dollars = if next.2 { "$$" } else { "$" };
                out.push_str(dollars);
                out.push_str(next.1);
                out.push_str(dollars);
                if let Some(n) = formulas.next() {
                    next = n;
                } else {
                    next.0 = u32::MAX;
                }
            } else {
                out.push(c);
            }
            offset += c.len_utf16() as u32;
        }
        out
    }
}

/// A styled range of a [`StyledText`].
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TextSpan {
    /// Start offset in UTF-16 code units (inclusive).
    pub utf16_start: u32,
    /// End offset in UTF-16 code units (exclusive).
    pub utf16_end: u32,
    /// The semantic style of the range.
    pub style: SpanStyle,
}

/// Semantic inline style. Visual styling is left to the native theme.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum SpanStyle {
    /// `*emphasis*`
    Emphasis,
    /// `**strong**`
    Strong,
    /// `~~strikethrough~~`
    Strikethrough,
    /// `` `inline code` ``
    Code,
    /// A link. The range covers the link text.
    Link {
        /// Link destination.
        url: String,
        /// Link title (empty when absent).
        title: String,
    },
    /// An image. The range covers the alt text.
    Image {
        /// Image source.
        url: String,
        /// Image title (empty when absent).
        title: String,
    },
    /// Inline raw HTML, kept as literal text.
    Html,
    /// A formula, `$...$` or `$$...$$` within other text. The range covers
    /// one U+FFFC OBJECT REPLACEMENT CHARACTER ([`MATH_PLACEHOLDER`]) that
    /// stands for the formula. Only produced with
    /// [`ParseOptions::math`](crate::ParseOptions::math).
    Math {
        /// The LaTeX source, without the dollar signs.
        latex: String,
        /// Whether the formula was written as display math (`$$...$$`).
        display: bool,
    },
}

/// The character that stands for an inline formula in [`StyledText::raw`]:
/// U+FFFC OBJECT REPLACEMENT CHARACTER, one UTF-16 code unit, the character
/// that `NSTextAttachment` and Compose inline content use as well.
pub const MATH_PLACEHOLDER: char = '\u{FFFC}';

/// One entry of the heading outline.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TocEntry {
    /// Heading level, 1 to 6.
    pub level: u8,
    /// The heading's plain text.
    pub text: String,
    /// The id of the heading block.
    pub block_id: u64,
}

/// Extracts the heading outline from a list of blocks.
pub fn table_of_contents(blocks: &[Block]) -> Vec<TocEntry> {
    blocks
        .iter()
        .filter_map(|b| match b.kind {
            BlockKind::Heading { level } => Some(TocEntry {
                level,
                text: b.text.plain_text(),
                block_id: b.id,
            }),
            _ => None,
        })
        .collect()
}

/// Length of a string in UTF-16 code units.
pub fn utf16_len(s: &str) -> u32 {
    s.chars().map(|c| c.len_utf16() as u32).sum()
}

/// Computes a block id from its start offset and depth.
pub(crate) fn block_id(start_offset: usize, depth: u8) -> u64 {
    ((start_offset as u64) << 8) | u64::from(depth)
}
