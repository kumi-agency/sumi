//! Parsing options.

/// How a soft line break (a single newline inside a paragraph) appears in
/// [`StyledText::raw`](crate::StyledText::raw).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash)]
pub enum SoftBreak {
    /// Render a soft break as a space, like a web browser does.
    #[default]
    Space,
    /// Keep a soft break as a newline.
    Newline,
}

/// Options shared by [`parse_with_options`](crate::parse_with_options) and
/// [`StreamParser`](crate::StreamParser).
#[derive(Clone, Debug, Default, PartialEq, Eq, Hash)]
pub struct ParseOptions {
    /// How soft line breaks are rendered.
    pub soft_break: SoftBreak,
    /// Streaming only: render unclosed inline markers (`**`, `*`, `_`, `~~`,
    /// `` ` `` and `[`) in the block that is still being written as if they
    /// were closed, so raw syntax does not flash on screen.
    ///
    /// This only changes the last unfrozen block while more input may
    /// arrive. Frozen blocks and the result of
    /// [`StreamParser::finish`](crate::StreamParser::finish) are always
    /// identical to [`parse`](crate::parse). One-pass parsing ignores this
    /// option.
    pub optimistic_inline: bool,
    /// Recognize LaTeX math: `$inline$`, `$$display$$` and fenced code
    /// blocks with the language `math`.
    ///
    /// Inline math becomes one U+FFFC OBJECT REPLACEMENT CHARACTER in
    /// [`StyledText::raw`](crate::StyledText::raw) with a
    /// [`SpanStyle::Math`](crate::SpanStyle::Math) span over it that holds
    /// the LaTeX source. A paragraph that holds nothing but one `$$...$$`,
    /// and a `math` code block, become a [`BlockKind::Math`](crate::BlockKind::Math)
    /// block whose text is the LaTeX source.
    ///
    /// Off by default: with it off, dollar signs are plain text.
    pub math: bool,
    /// Turn fenced code blocks with the language `mermaid` into
    /// [`BlockKind::Diagram`](crate::BlockKind::Diagram) blocks.
    ///
    /// While streaming, a block whose closing fence has not arrived yet
    /// stays a code block, so that a diagram appears once, when it is
    /// complete, instead of being laid out again for every chunk.
    ///
    /// Off by default.
    pub diagrams: bool,
}
