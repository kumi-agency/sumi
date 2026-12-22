//! Conversion of the pulldown-cmark event stream into the flat IR.

use std::cell::RefCell;
use std::collections::HashMap;
use std::ops::Range;

use pulldown_cmark::{
    BrokenLink, CodeBlockKind, CowStr, Event, HeadingLevel, Options, Parser, Tag, TagEnd,
};
use unicase::UniCase;

use crate::ir::{
    block_id, Alignment, Block, BlockKind, SpanStyle, StyledText, TableRow, TextSpan,
    MATH_PLACEHOLDER,
};
use crate::options::{ParseOptions, SoftBreak};

/// A normalized link reference label, compared with Unicode case folding.
pub(crate) type LabelKey = UniCase<String>;

/// A link reference definition known to the streaming parser.
#[derive(Clone, Debug)]
pub(crate) struct RefDef {
    /// The label as written (whitespace collapsed, escapes kept).
    pub label: String,
    pub dest: String,
    pub title: Option<String>,
    /// Absolute byte offset of the definition in the source.
    pub pos: usize,
}

/// Definitions available to a region parse from outside the region.
pub(crate) type DefMap = HashMap<LabelKey, RefDef>;

/// A top-level block of a parsed region.
#[derive(Clone, Debug)]
pub(crate) struct Segment {
    /// Absolute byte offset where the block starts.
    pub start: usize,
    /// Absolute byte offset where the block ends.
    pub end: usize,
    /// Index range of the segment's blocks in [`Region::blocks`].
    pub blocks: Range<usize>,
}

/// The result of parsing a region of the source.
#[derive(Debug, Default)]
pub(crate) struct Region {
    pub blocks: Vec<Block>,
    pub segments: Vec<Segment>,
    /// Definitions found in the region, sorted by position.
    pub defs: Vec<(LabelKey, RefDef)>,
    /// Reference labels that could not be resolved, with the absolute
    /// position of the reference.
    pub misses: Vec<(usize, LabelKey)>,
}

pub(crate) fn pulldown_options(options: &ParseOptions) -> Options {
    let mut flags =
        Options::ENABLE_TABLES | Options::ENABLE_STRIKETHROUGH | Options::ENABLE_TASKLISTS;
    if options.math {
        flags |= Options::ENABLE_MATH;
    }
    flags
}

pub(crate) fn label_key(label: &str) -> LabelKey {
    UniCase::new(label.to_owned())
}

/// Parses `src[start..end]` as a standalone Markdown text whose block ids are
/// computed as if it were located at `start` in `src`.
///
/// `start` must be at a top-level block boundary (the start of a line that
/// begins a new top-level block, or 0) and `end` must be the end of the
/// source or such a boundary as well.
///
/// References the region does not define are resolved from `defs`.
/// Definitions in `defs` located before `start` take precedence over
/// definitions in the region with the same label, as the CommonMark rule
/// "the first definition wins" requires.
pub(crate) fn parse_region(
    src: &str,
    start: usize,
    end: usize,
    defs: &DefMap,
    options: &ParseOptions,
) -> Region {
    let text = &src[start..end];
    let first = parse_with_prelude(text, "", start, defs, options);

    // Labels the region redefines although an earlier definition exists.
    let mut conflicts: Vec<&RefDef> = first
        .defs
        .iter()
        .filter_map(|(key, _)| defs.get(key).filter(|d| d.pos < start))
        .collect();
    if conflicts.is_empty() {
        return first;
    }
    conflicts.sort_by_key(|d| d.pos);
    let mut prelude = String::new();
    for def in conflicts {
        write_definition(&mut prelude, def);
    }
    prelude.push('\n');
    parse_with_prelude(text, &prelude, start, defs, options)
}

fn parse_with_prelude(
    text: &str,
    prelude: &str,
    start: usize,
    defs: &DefMap,
    options: &ParseOptions,
) -> Region {
    let owned;
    let input: &str = if prelude.is_empty() {
        text
    } else {
        owned = format!("{prelude}{text}");
        &owned
    };
    let skip = prelude.len();
    let to_abs = |rel: usize| rel - skip + start;

    let misses = RefCell::new(Vec::new());
    let callback = |link: BrokenLink<'_>| -> Option<(CowStr<'_>, CowStr<'_>)> {
        let key = label_key(&link.reference);
        match defs.get(&key) {
            Some(def) => Some((
                CowStr::from(def.dest.clone()),
                CowStr::from(def.title.clone().unwrap_or_default()),
            )),
            None => {
                if link.span.start >= skip {
                    misses.borrow_mut().push((to_abs(link.span.start), key));
                }
                None
            }
        }
    };

    let parser =
        Parser::new_with_broken_link_callback(input, pulldown_options(options), Some(callback));
    let mut iter = parser.into_offset_iter();
    let mut conv = Converter::new(options);
    for (event, range) in iter.by_ref() {
        let range = to_abs(range.start)..to_abs(range.end);
        conv.event(event, range);
    }
    let mut region_defs: Vec<(LabelKey, RefDef)> = iter
        .reference_definitions()
        .iter()
        .filter(|(_, d)| d.span.start >= skip)
        .map(|(label, d)| {
            (
                label_key(label),
                RefDef {
                    label: label.to_owned(),
                    dest: d.dest.to_string(),
                    title: d.title.as_ref().map(|t| t.to_string()),
                    pos: to_abs(d.span.start),
                },
            )
        })
        .collect();
    region_defs.sort_by_key(|(_, d)| d.pos);
    drop(iter);

    let (blocks, segments) = conv.finish();
    Region {
        blocks,
        segments,
        defs: region_defs,
        misses: misses.into_inner(),
    }
}

/// Writes a link reference definition that parses back to `def`.
fn write_definition(out: &mut String, def: &RefDef) {
    out.push('[');
    out.push_str(&def.label);
    out.push_str("]: <");
    push_escaped(out, &def.dest);
    out.push('>');
    if let Some(title) = &def.title {
        out.push_str(" \"");
        push_escaped(out, title);
        out.push('"');
    }
    out.push('\n');
}

/// Backslash-escapes every ASCII punctuation character, so that the text
/// survives a round trip through a link destination or title unchanged.
fn push_escaped(out: &mut String, s: &str) {
    for c in s.chars() {
        if c.is_ascii_punctuation() {
            out.push('\\');
        }
        out.push(c);
    }
}

/// Builds a [`StyledText`] incrementally.
#[derive(Debug, Default)]
struct InlineBuilder {
    raw: String,
    utf16: u32,
    spans: Vec<TextSpan>,
    open: Vec<usize>,
}

impl InlineBuilder {
    fn push(&mut self, s: &str) {
        self.raw.push_str(s);
        self.utf16 += crate::ir::utf16_len(s);
    }

    fn open(&mut self, style: SpanStyle) {
        self.open.push(self.spans.len());
        self.spans.push(TextSpan {
            utf16_start: self.utf16,
            utf16_end: self.utf16,
            style,
        });
    }

    fn close(&mut self) {
        if let Some(ix) = self.open.pop() {
            self.spans[ix].utf16_end = self.utf16;
        }
    }

    /// Appends a formula: one placeholder character with a math span.
    fn math(&mut self, latex: &str, display: bool) {
        self.styled(
            SpanStyle::Math {
                latex: math_source(latex),
                display,
            },
            MATH_PLACEHOLDER.encode_utf8(&mut [0; 4]),
        );
    }

    fn styled(&mut self, style: SpanStyle, s: &str) {
        self.open(style);
        self.push(s);
        self.close();
    }

    fn finish(mut self) -> StyledText {
        while !self.open.is_empty() {
            self.close();
        }
        StyledText {
            raw: self.raw,
            spans: self.spans,
        }
    }

    /// Removes one trailing line ending, used for code and HTML blocks.
    fn trim_trailing_newline(&mut self) {
        if self.raw.ends_with('\n') {
            self.raw.pop();
            self.utf16 -= 1;
        }
    }
}

#[derive(Debug, Default)]
struct TableBuilder {
    header: Vec<StyledText>,
    rows: Vec<TableRow>,
    row: Vec<StyledText>,
    cell: Option<InlineBuilder>,
}

#[derive(Debug)]
struct Leaf {
    /// Index of the leaf block in `blocks`.
    index: usize,
    inline: InlineBuilder,
    table: Option<TableBuilder>,
    /// An implicit paragraph opened for inline content of a tight list item.
    implicit: bool,
}

impl Leaf {
    fn target(&mut self) -> &mut InlineBuilder {
        match self.table.as_mut().and_then(|t| t.cell.as_mut()) {
            Some(cell) => cell,
            None => &mut self.inline,
        }
    }
}

#[derive(Debug)]
struct Open {
    index: usize,
    /// For lists: whether an item contains an explicit paragraph.
    loose: bool,
}

struct Converter<'o> {
    options: &'o ParseOptions,
    blocks: Vec<Block>,
    stack: Vec<Open>,
    leaf: Option<Leaf>,
    segments: Vec<Segment>,
}

impl<'o> Converter<'o> {
    fn new(options: &'o ParseOptions) -> Self {
        Self {
            options,
            blocks: Vec::new(),
            stack: Vec::new(),
            leaf: None,
            segments: Vec::new(),
        }
    }

    fn depth(&self) -> u8 {
        u8::try_from(self.stack.len()).unwrap_or(u8::MAX)
    }

    fn parent_id(&self) -> Option<u64> {
        self.stack.last().map(|o| self.blocks[o.index].id)
    }

    /// Appends a new block at the current nesting level.
    fn push_block(&mut self, kind: BlockKind, start: usize) -> usize {
        if self.stack.is_empty() && self.leaf.is_none() {
            let index = self.blocks.len();
            self.segments.push(Segment {
                start,
                end: start,
                blocks: index..index,
            });
        }
        let depth = self.depth();
        let block = Block {
            id: block_id(start, depth),
            depth,
            parent_id: self.parent_id(),
            kind,
            text: StyledText::default(),
        };
        self.blocks.push(block);
        self.blocks.len() - 1
    }

    fn end_segment_if_top_level(&mut self, end: usize) {
        if self.stack.is_empty() && self.leaf.is_none() {
            let len = self.blocks.len();
            if let Some(seg) = self.segments.last_mut() {
                seg.end = seg.end.max(end);
                seg.blocks.end = len;
            }
        }
    }

    fn open_leaf(&mut self, kind: BlockKind, start: usize, implicit: bool) {
        let table = matches!(kind, BlockKind::Table { .. }).then(TableBuilder::default);
        let index = self.push_block(kind, start);
        self.leaf = Some(Leaf {
            index,
            inline: InlineBuilder::default(),
            table,
            implicit,
        });
    }

    fn close_leaf(&mut self, end: usize) {
        let Some(mut leaf) = self.leaf.take() else {
            return;
        };
        let block = &mut self.blocks[leaf.index];
        match &mut block.kind {
            BlockKind::CodeBlock { .. }
            | BlockKind::HtmlBlock
            | BlockKind::Math
            | BlockKind::Diagram => {
                leaf.inline.trim_trailing_newline();
            }
            BlockKind::Paragraph => {
                // A paragraph that holds nothing but one `$$...$$` is a
                // formula on a line of its own.
                if let [TextSpan {
                    style:
                        SpanStyle::Math {
                            latex,
                            display: true,
                        },
                    ..
                }] = leaf.inline.spans.as_slice()
                {
                    if leaf.inline.raw.len() == MATH_PLACEHOLDER.len_utf8() {
                        let latex = latex.clone();
                        block.kind = BlockKind::Math;
                        block.text = StyledText {
                            raw: latex,
                            spans: Vec::new(),
                        };
                        self.end_segment_if_top_level(end);
                        return;
                    }
                }
            }
            BlockKind::Table { header, rows, .. } => {
                if let Some(table) = leaf.table.take() {
                    *header = table.header;
                    *rows = table.rows;
                }
            }
            _ => {}
        }
        block.text = leaf.inline.finish();
        self.end_segment_if_top_level(end);
    }

    fn close_implicit_leaf(&mut self, end: usize) {
        if self.leaf.as_ref().is_some_and(|l| l.implicit) {
            self.close_leaf(end);
        }
    }

    /// Returns the inline builder for inline content, opening an implicit
    /// paragraph when inline content appears directly in a container (tight
    /// list items).
    fn inline(&mut self, start: usize) -> &mut InlineBuilder {
        if self.leaf.is_none() {
            self.open_leaf(BlockKind::Paragraph, start, true);
        }
        self.leaf.as_mut().expect("leaf is open").target()
    }

    fn open_container(&mut self, kind: BlockKind, start: usize) {
        let index = self.push_block(kind, start);
        self.stack.push(Open {
            index,
            loose: false,
        });
    }

    fn close_container(&mut self, end: usize) {
        self.close_implicit_leaf(end);
        if let Some(open) = self.stack.pop() {
            if let BlockKind::List { tight, .. } = &mut self.blocks[open.index].kind {
                *tight = !open.loose;
            }
        }
        self.end_segment_if_top_level(end);
    }

    fn event(&mut self, event: Event<'_>, range: Range<usize>) {
        match event {
            Event::Start(tag) => self.start(tag, range),
            Event::End(tag) => self.end(tag, range),
            Event::Text(text) => self.inline(range.start).push(&text),
            Event::Code(text) => self.inline(range.start).styled(SpanStyle::Code, &text),
            Event::InlineHtml(html) => self.inline(range.start).styled(SpanStyle::Html, &html),
            Event::Html(html) => self.inline(range.start).push(&html),
            Event::InlineMath(text) => self.inline(range.start).math(&text, false),
            Event::DisplayMath(text) => self.inline(range.start).math(&text, true),
            Event::FootnoteReference(label) => {
                let inline = self.inline(range.start);
                inline.push("[^");
                inline.push(&label);
                inline.push("]");
            }
            Event::SoftBreak => {
                let s = match self.options.soft_break {
                    SoftBreak::Space => " ",
                    SoftBreak::Newline => "\n",
                };
                self.inline(range.start).push(s);
            }
            Event::HardBreak => self.inline(range.start).push("\n"),
            Event::Rule => {
                self.close_implicit_leaf(range.start);
                self.push_block(BlockKind::ThematicBreak, range.start);
                self.end_segment_if_top_level(range.end);
            }
            Event::TaskListMarker(checked) => {
                for open in self.stack.iter().rev() {
                    if let BlockKind::ListItem { task } = &mut self.blocks[open.index].kind {
                        *task = Some(checked);
                        break;
                    }
                }
            }
        }
    }

    fn start(&mut self, tag: Tag<'_>, range: Range<usize>) {
        let start = range.start;
        match tag {
            Tag::Paragraph => {
                self.close_implicit_leaf(start);
                if let Some(item) = self.stack.last() {
                    if matches!(self.blocks[item.index].kind, BlockKind::ListItem { .. }) {
                        let n = self.stack.len();
                        if n >= 2 {
                            self.stack[n - 2].loose = true;
                        }
                    }
                }
                self.open_leaf(BlockKind::Paragraph, start, false);
            }
            Tag::Heading { level, .. } => {
                self.close_implicit_leaf(start);
                self.open_leaf(
                    BlockKind::Heading {
                        level: heading_level(level),
                    },
                    start,
                    false,
                );
            }
            Tag::CodeBlock(kind) => {
                self.close_implicit_leaf(start);
                let (language, fenced) = match kind {
                    CodeBlockKind::Fenced(info) => (
                        info.split_whitespace()
                            .next()
                            .filter(|s| !s.is_empty())
                            .map(str::to_owned),
                        true,
                    ),
                    CodeBlockKind::Indented => (None, false),
                };
                let kind = match language {
                    Some(l) if self.options.math && fenced && l.eq_ignore_ascii_case("math") => {
                        BlockKind::Math
                    }
                    Some(l)
                        if self.options.diagrams && fenced && l.eq_ignore_ascii_case("mermaid") =>
                    {
                        BlockKind::Diagram
                    }
                    language => BlockKind::CodeBlock { language, fenced },
                };
                self.open_leaf(kind, start, false);
            }
            Tag::HtmlBlock => {
                self.close_implicit_leaf(start);
                self.open_leaf(BlockKind::HtmlBlock, start, false);
            }
            Tag::Table(alignments) => {
                self.close_implicit_leaf(start);
                let alignments = alignments.into_iter().map(alignment).collect();
                self.open_leaf(
                    BlockKind::Table {
                        alignments,
                        header: Vec::new(),
                        rows: Vec::new(),
                    },
                    start,
                    false,
                );
            }
            Tag::TableHead | Tag::TableRow => {
                if let Some(table) = self.leaf.as_mut().and_then(|l| l.table.as_mut()) {
                    table.row.clear();
                }
            }
            Tag::TableCell => {
                if let Some(table) = self.leaf.as_mut().and_then(|l| l.table.as_mut()) {
                    table.cell = Some(InlineBuilder::default());
                }
            }
            Tag::BlockQuote(_) => {
                self.close_implicit_leaf(start);
                self.open_container(BlockKind::BlockQuote, start);
            }
            Tag::List(first) => {
                self.close_implicit_leaf(start);
                self.open_container(
                    BlockKind::List {
                        ordered: first.is_some(),
                        start: first.unwrap_or(1),
                        tight: true,
                    },
                    start,
                );
            }
            Tag::Item => {
                self.close_implicit_leaf(start);
                self.open_container(BlockKind::ListItem { task: None }, start);
            }
            Tag::Emphasis => self.inline(start).open(SpanStyle::Emphasis),
            Tag::Strong => self.inline(start).open(SpanStyle::Strong),
            Tag::Strikethrough => self.inline(start).open(SpanStyle::Strikethrough),
            Tag::Link {
                dest_url, title, ..
            } => self.inline(start).open(SpanStyle::Link {
                url: dest_url.to_string(),
                title: title.to_string(),
            }),
            Tag::Image {
                dest_url, title, ..
            } => self.inline(start).open(SpanStyle::Image {
                url: dest_url.to_string(),
                title: title.to_string(),
            }),
            // Extensions that are not enabled.
            Tag::FootnoteDefinition(_)
            | Tag::DefinitionList
            | Tag::DefinitionListTitle
            | Tag::DefinitionListDefinition
            | Tag::Superscript
            | Tag::Subscript
            | Tag::MetadataBlock(_) => {}
        }
    }

    fn end(&mut self, tag: TagEnd, range: Range<usize>) {
        let end = range.end;
        match tag {
            TagEnd::Paragraph
            | TagEnd::Heading(_)
            | TagEnd::CodeBlock
            | TagEnd::HtmlBlock
            | TagEnd::Table => self.close_leaf(end),
            TagEnd::TableHead => {
                if let Some(table) = self.leaf.as_mut().and_then(|l| l.table.as_mut()) {
                    table.header = std::mem::take(&mut table.row);
                }
            }
            TagEnd::TableRow => {
                if let Some(table) = self.leaf.as_mut().and_then(|l| l.table.as_mut()) {
                    let cells = std::mem::take(&mut table.row);
                    table.rows.push(TableRow { cells });
                }
            }
            TagEnd::TableCell => {
                if let Some(table) = self.leaf.as_mut().and_then(|l| l.table.as_mut()) {
                    if let Some(cell) = table.cell.take() {
                        table.row.push(cell.finish());
                    }
                }
            }
            TagEnd::BlockQuote(_) | TagEnd::List(_) | TagEnd::Item => self.close_container(end),
            TagEnd::Emphasis
            | TagEnd::Strong
            | TagEnd::Strikethrough
            | TagEnd::Link
            | TagEnd::Image => {
                if let Some(leaf) = self.leaf.as_mut() {
                    leaf.target().close();
                }
            }
            TagEnd::FootnoteDefinition
            | TagEnd::DefinitionList
            | TagEnd::DefinitionListTitle
            | TagEnd::DefinitionListDefinition
            | TagEnd::Superscript
            | TagEnd::Subscript
            | TagEnd::MetadataBlock(_) => {}
        }
    }

    fn finish(mut self) -> (Vec<Block>, Vec<Segment>) {
        // pulldown-cmark always balances its events; this only guards
        // against an unexpected early end of the stream.
        let end = self.segments.last().map_or(0, |s| s.end);
        self.close_leaf(end);
        while !self.stack.is_empty() {
            self.close_container(end);
        }
        (self.blocks, self.segments)
    }
}

fn heading_level(level: HeadingLevel) -> u8 {
    match level {
        HeadingLevel::H1 => 1,
        HeadingLevel::H2 => 2,
        HeadingLevel::H3 => 3,
        HeadingLevel::H4 => 4,
        HeadingLevel::H5 => 5,
        HeadingLevel::H6 => 6,
    }
}

fn alignment(a: pulldown_cmark::Alignment) -> Alignment {
    match a {
        pulldown_cmark::Alignment::None => Alignment::None,
        pulldown_cmark::Alignment::Left => Alignment::Left,
        pulldown_cmark::Alignment::Center => Alignment::Center,
        pulldown_cmark::Alignment::Right => Alignment::Right,
    }
}

/// The LaTeX source of a formula: without the surrounding whitespace, and
/// without the backticks of GitLab's `` $`...`$ `` form.
fn math_source(latex: &str) -> String {
    let latex = latex.trim();
    let latex = match latex.strip_prefix('`').and_then(|l| l.strip_suffix('`')) {
        Some(inner) => inner.trim(),
        None => latex,
    };
    latex.to_owned()
}
