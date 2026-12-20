//! # sumi-core
//!
//! The parsing core of Sumi, a native Markdown rendering library.
//!
//! `sumi-core` parses CommonMark and GitHub Flavored Markdown (tables,
//! strikethrough and task lists) with [`pulldown-cmark`](pulldown_cmark) and
//! turns the nested event stream into a flat, render-oriented IR:
//!
//! * a [`Document`] is a flat list of [`Block`]s with stable ids, a nesting
//!   depth and a parent id, which maps directly onto list virtualization in
//!   `UICollectionView`, `NSCollectionView` or `LazyColumn`;
//! * inline content is a [`StyledText`]: plain text plus styled ranges in
//!   UTF-16 code units, ready for `NSAttributedString` and `AnnotatedString`;
//! * [`StreamParser`] accepts text in arbitrary chunks (for example LLM
//!   output) and emits small [`StreamPatch`]es, freezing settled blocks.
//!
//! The core does no I/O and holds no visual styles.
//!
//! ```
//! let doc = sumi_core::parse("# Hello\n\nSome **bold** text.");
//! assert_eq!(doc.blocks.len(), 2);
//! assert_eq!(doc.toc[0].text, "Hello");
//!
//! let span = &doc.blocks[1].text.spans[0];
//! assert_eq!((span.utf16_start, span.utf16_end), (5, 9));
//! ```

#![forbid(unsafe_code)]
#![warn(missing_docs)]

mod convert;
mod edit;
mod ir;
mod normalize;
mod optimistic;
mod options;
mod stream;

pub use edit::set_task_checked;
pub use ir::{
    table_of_contents, utf16_len, Alignment, Block, BlockKind, Document, SpanStyle, StyledText,
    TableRow, TextSpan, TocEntry, MATH_PLACEHOLDER,
};
pub use options::{ParseOptions, SoftBreak};
pub use stream::{StreamError, StreamParser, StreamPatch, TextEdit};

/// Parses a Markdown document with default options.
pub fn parse(markdown: &str) -> Document {
    parse_with_options(markdown, &ParseOptions::default())
}

/// Parses a Markdown document.
pub fn parse_with_options(markdown: &str, options: &ParseOptions) -> Document {
    let text = normalize::lone_cr(markdown, true);
    let region = convert::parse_region(&text, 0, text.len(), &Default::default(), options);
    Document::from_blocks(region.blocks)
}
