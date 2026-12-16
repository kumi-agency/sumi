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
}
