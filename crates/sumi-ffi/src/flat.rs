//! The flat binary format of the bindings: the JNI exports for Android
//! (`jni`) and the C exports for Apple platforms (`capi`).
//!
//! Every call that returns data returns one byte buffer:
//!
//! ```text
//! response := version:u8 status:u8 body
//! status 0 := ok, followed by the call's value
//! status 1 := SumiError, followed by its code:u8 (1 = AlreadyFinished)
//! status 2 := panic, followed by its message:str
//! ```
//!
//! Values are written field by field, in declaration order, with no padding:
//!
//! ```text
//! u8, u32, u64  little-endian
//! bool          u8, 0 or 1
//! str           byte length:u32, then UTF-8
//! option<T>     u8 0 (none) or 1 followed by T
//! list<T>       count:u32, then the items
//! enum          tag:u8 (see the `tag` constants), then the variant's fields
//! ```
//!
//! The decoders are `android/sumi-compose/.../ffi/FlatDecoder.kt` and
//! `apple/Sources/SumiFFI/FlatDecoder.swift`. Any change here must bump
//! [`FORMAT_VERSION`] and update both decoders and the golden files in
//! `tests/golden`, which all three sides test against.

use crate::{
    Alignment, Block, BlockKind, CodeToken, CodeTokenKind, Document, SpanStyle, StreamPatch,
    StyledText, SumiError, TextEdit, TextSpan, TocEntry, TokenEdit,
};

/// The format version, the first byte of every response. The Kotlin and
/// Swift sides refuse responses of any other version.
pub(crate) const FORMAT_VERSION: u8 = 1;

const STATUS_OK: u8 = 0;
const STATUS_ERROR: u8 = 1;
const STATUS_PANIC: u8 = 2;

/// Starts a successful response; the value follows.
pub(crate) fn ok(buf: &mut Vec<u8>) {
    buf.clear();
    buf.push(FORMAT_VERSION);
    buf.push(STATUS_OK);
}

/// Replaces the response with an error.
pub(crate) fn error(buf: &mut Vec<u8>, e: &SumiError) {
    buf.clear();
    buf.push(FORMAT_VERSION);
    buf.push(STATUS_ERROR);
    buf.push(match e {
        SumiError::AlreadyFinished => 1,
    });
}

/// Replaces the response with a panic message.
pub(crate) fn panic(buf: &mut Vec<u8>, message: &str) {
    buf.clear();
    buf.push(FORMAT_VERSION);
    buf.push(STATUS_PANIC);
    message.write(buf);
}

/// A value in the flat format.
pub(crate) trait Flat {
    fn write(&self, buf: &mut Vec<u8>);
}

impl Flat for u8 {
    fn write(&self, buf: &mut Vec<u8>) {
        buf.push(*self);
    }
}

impl Flat for u32 {
    fn write(&self, buf: &mut Vec<u8>) {
        buf.extend_from_slice(&self.to_le_bytes());
    }
}

impl Flat for u64 {
    fn write(&self, buf: &mut Vec<u8>) {
        buf.extend_from_slice(&self.to_le_bytes());
    }
}

impl Flat for bool {
    fn write(&self, buf: &mut Vec<u8>) {
        buf.push(u8::from(*self));
    }
}

impl Flat for str {
    fn write(&self, buf: &mut Vec<u8>) {
        len(self.len()).write(buf);
        buf.extend_from_slice(self.as_bytes());
    }
}

impl Flat for String {
    fn write(&self, buf: &mut Vec<u8>) {
        self.as_str().write(buf);
    }
}

impl<T: Flat> Flat for Option<T> {
    fn write(&self, buf: &mut Vec<u8>) {
        match self {
            None => buf.push(0),
            Some(v) => {
                buf.push(1);
                v.write(buf);
            }
        }
    }
}

impl<T: Flat> Flat for [T] {
    fn write(&self, buf: &mut Vec<u8>) {
        len(self.len()).write(buf);
        for item in self {
            item.write(buf);
        }
    }
}

impl<T: Flat> Flat for Vec<T> {
    fn write(&self, buf: &mut Vec<u8>) {
        self.as_slice().write(buf);
    }
}

/// A length or count as u32. Strings and lists over 4 GiB do not occur in
/// practice: they would come from a Markdown text of over 4 GiB. If one
/// did, the panic would be caught and reported as a panic response.
fn len(n: usize) -> u32 {
    u32::try_from(n).expect("length fits in u32")
}

/// Enum tags.
pub(crate) mod tag {
    pub const PARAGRAPH: u8 = 0;
    pub const HEADING: u8 = 1;
    pub const BLOCK_QUOTE: u8 = 2;
    pub const LIST_BLOCK: u8 = 3;
    pub const LIST_ITEM: u8 = 4;
    pub const CODE_BLOCK: u8 = 5;
    pub const HTML_BLOCK: u8 = 6;
    pub const THEMATIC_BREAK: u8 = 7;
    pub const TABLE: u8 = 8;

    pub const EMPHASIS: u8 = 0;
    pub const STRONG: u8 = 1;
    pub const STRIKETHROUGH: u8 = 2;
    pub const CODE: u8 = 3;
    pub const LINK: u8 = 4;
    pub const IMAGE: u8 = 5;
    pub const HTML: u8 = 6;
}

impl Flat for Document {
    fn write(&self, buf: &mut Vec<u8>) {
        self.blocks.write(buf);
        self.toc.write(buf);
    }
}

impl Flat for Block {
    fn write(&self, buf: &mut Vec<u8>) {
        self.id.write(buf);
        self.depth.write(buf);
        self.parent_id.write(buf);
        self.kind.write(buf);
        self.text.write(buf);
        self.code_tokens.write(buf);
    }
}

impl Flat for BlockKind {
    fn write(&self, buf: &mut Vec<u8>) {
        match self {
            BlockKind::Paragraph => buf.push(tag::PARAGRAPH),
            BlockKind::Heading { level } => {
                buf.push(tag::HEADING);
                level.write(buf);
            }
            BlockKind::BlockQuote => buf.push(tag::BLOCK_QUOTE),
            BlockKind::ListBlock {
                ordered,
                start,
                tight,
            } => {
                buf.push(tag::LIST_BLOCK);
                ordered.write(buf);
                start.write(buf);
                tight.write(buf);
            }
            BlockKind::ListItem { task } => {
                buf.push(tag::LIST_ITEM);
                task.write(buf);
            }
            BlockKind::CodeBlock { language, fenced } => {
                buf.push(tag::CODE_BLOCK);
                language.write(buf);
                fenced.write(buf);
            }
            BlockKind::HtmlBlock => buf.push(tag::HTML_BLOCK),
            BlockKind::ThematicBreak => buf.push(tag::THEMATIC_BREAK),
            BlockKind::Table {
                alignments,
                header,
                rows,
            } => {
                buf.push(tag::TABLE);
                alignments.write(buf);
                header.write(buf);
                len(rows.len()).write(buf);
                for row in rows {
                    row.cells.write(buf);
                }
            }
        }
    }
}

impl Flat for Alignment {
    fn write(&self, buf: &mut Vec<u8>) {
        buf.push(match self {
            Alignment::None => 0,
            Alignment::Left => 1,
            Alignment::Center => 2,
            Alignment::Right => 3,
        });
    }
}

impl Flat for StyledText {
    fn write(&self, buf: &mut Vec<u8>) {
        self.raw.write(buf);
        self.spans.write(buf);
    }
}

impl Flat for TextSpan {
    fn write(&self, buf: &mut Vec<u8>) {
        self.utf16_start.write(buf);
        self.utf16_end.write(buf);
        self.style.write(buf);
    }
}

impl Flat for SpanStyle {
    fn write(&self, buf: &mut Vec<u8>) {
        match self {
            SpanStyle::Emphasis => buf.push(tag::EMPHASIS),
            SpanStyle::Strong => buf.push(tag::STRONG),
            SpanStyle::Strikethrough => buf.push(tag::STRIKETHROUGH),
            SpanStyle::Code => buf.push(tag::CODE),
            SpanStyle::Link { url, title } => {
                buf.push(tag::LINK);
                url.write(buf);
                title.write(buf);
            }
            SpanStyle::Image { url, title } => {
                buf.push(tag::IMAGE);
                url.write(buf);
                title.write(buf);
            }
            SpanStyle::Html => buf.push(tag::HTML),
        }
    }
}

impl Flat for CodeToken {
    fn write(&self, buf: &mut Vec<u8>) {
        self.kind.write(buf);
        self.utf16_start.write(buf);
        self.utf16_end.write(buf);
    }
}

impl Flat for CodeTokenKind {
    fn write(&self, buf: &mut Vec<u8>) {
        buf.push(match self {
            CodeTokenKind::Keyword => 0,
            CodeTokenKind::Type => 1,
            CodeTokenKind::Constant => 2,
            CodeTokenKind::String => 3,
            CodeTokenKind::Number => 4,
            CodeTokenKind::Comment => 5,
            CodeTokenKind::Function => 6,
            CodeTokenKind::Attribute => 7,
            CodeTokenKind::Variable => 8,
            CodeTokenKind::Property => 9,
        });
    }
}

impl Flat for TocEntry {
    fn write(&self, buf: &mut Vec<u8>) {
        self.level.write(buf);
        self.text.write(buf);
        self.block_id.write(buf);
    }
}

impl Flat for StreamPatch {
    fn write(&self, buf: &mut Vec<u8>) {
        self.seq.write(buf);
        self.unchanged_prefix_len.write(buf);
        self.text_edit.write(buf);
        self.tail.write(buf);
        self.frozen_len.write(buf);
        self.revised.write(buf);
    }
}

impl Flat for TextEdit {
    fn write(&self, buf: &mut Vec<u8>) {
        self.block_id.write(buf);
        self.remove_utf16.write(buf);
        self.insert.write(buf);
        self.spans.write(buf);
        self.tokens.write(buf);
    }
}

impl Flat for TokenEdit {
    fn write(&self, buf: &mut Vec<u8>) {
        self.from_utf16.write(buf);
        self.tokens.write(buf);
    }
}

/// Runs `f` and returns its response, turning an error or a panic into an
/// error response, so that no panic unwinds into the caller.
pub(crate) fn respond(f: impl FnOnce() -> Result<Vec<u8>, SumiError>) -> Vec<u8> {
    match std::panic::catch_unwind(std::panic::AssertUnwindSafe(f)) {
        Ok(Ok(buf)) => buf,
        Ok(Err(e)) => {
            let mut buf = Vec::new();
            error(&mut buf, &e);
            buf
        }
        Err(payload) => {
            let message = payload
                .downcast_ref::<&str>()
                .copied()
                .or_else(|| payload.downcast_ref::<String>().map(String::as_str))
                .unwrap_or("panic in sumi-ffi");
            let mut buf = Vec::new();
            panic(&mut buf, message);
            buf
        }
    }
}

/// Encodes a successful response holding `value`.
pub(crate) fn encode<T: Flat + ?Sized>(value: &T) -> Vec<u8> {
    let mut buf = Vec::with_capacity(256);
    ok(&mut buf);
    value.write(&mut buf);
    buf
}

/// Golden files shared with the Kotlin decoder's tests.
///
/// Each `.bin` file holds encoded responses and each `.txt` file what the
/// Kotlin bindings' `toString()` prints for them. This test checks both
/// against the Rust values; `bindings-tests/kotlin/Golden.kt` decodes the
/// `.bin` files and checks the result against the `.txt` files, so a change
/// on either side that the other does not follow fails a test. To rewrite
/// the files after a deliberate format change, run the test with
/// `SUMI_BLESS=1` and bump [`FORMAT_VERSION`].
#[cfg(test)]
mod golden {
    use super::*;
    use crate::{ParseOptions, SoftBreak, StreamParser};
    use std::fmt::Write;
    use std::path::PathBuf;

    const DOCUMENT: &str = "# Title 👩‍💻\n\n\
        *em* **strong** ~~gone~~ `code` [link](https://example.com \"T\") \
        ![alt](img.png) <b>x</b> 名\nsoft break\n\n\
        > quoted\n\n\
        3. three\n\n4. four\n\n\
        - [x] done\n- [ ] todo\n- plain\n\n\
        ```rust\nfn main() { let s = \"👋\"; } // hi\n```\n\n\
        ```\nno language\n```\n\n    indented\n\n\
        <div>\nhtml\n</div>\n\n---\n\n\
        | a | *b* | c | d |\n|---|:--|:-:|--:|\n| 1 | 2 | `3` | 4 |\n";

    const STREAM: &str = "Intro **bold** and *more [ref][r]\n\n\
        ```kotlin\nval x = 1 // one\nval y = \"two\"\n```\n\n\
        - a\n\n- b\n\n[r]: /url\n";

    fn options() -> ParseOptions {
        ParseOptions {
            soft_break: SoftBreak::Newline,
            optimistic_inline: true,
            highlight_code: true,
        }
    }

    /// Kotlin's `toString()` of the bindings' data classes.
    trait Kt {
        fn kt(&self, out: &mut String);
    }

    macro_rules! kt_display {
        ($($t:ty),*) => {$(
            impl Kt for $t {
                fn kt(&self, out: &mut String) {
                    write!(out, "{self}").unwrap();
                }
            }
        )*};
    }
    kt_display!(u8, u32, u64, bool, String);

    impl<T: Kt> Kt for Option<T> {
        fn kt(&self, out: &mut String) {
            match self {
                None => out.push_str("null"),
                Some(v) => v.kt(out),
            }
        }
    }

    impl<T: Kt> Kt for Vec<T> {
        fn kt(&self, out: &mut String) {
            out.push('[');
            for (i, v) in self.iter().enumerate() {
                if i > 0 {
                    out.push_str(", ");
                }
                v.kt(out);
            }
            out.push(']');
        }
    }

    /// Writes `Name(field=value, ...)`.
    fn record(out: &mut String, name: &str, fields: &[(&str, &dyn Kt)]) {
        out.push_str(name);
        out.push('(');
        for (i, (field, value)) in fields.iter().enumerate() {
            if i > 0 {
                out.push_str(", ");
            }
            out.push_str(field);
            out.push('=');
            value.kt(out);
        }
        out.push(')');
    }

    impl Kt for Document {
        fn kt(&self, out: &mut String) {
            record(
                out,
                "Document",
                &[("blocks", &self.blocks), ("toc", &self.toc)],
            );
        }
    }

    impl Kt for Block {
        fn kt(&self, out: &mut String) {
            record(
                out,
                "Block",
                &[
                    ("id", &self.id),
                    ("depth", &self.depth),
                    ("parentId", &self.parent_id),
                    ("kind", &self.kind),
                    ("text", &self.text),
                    ("codeTokens", &self.code_tokens),
                ],
            );
        }
    }

    impl Kt for BlockKind {
        fn kt(&self, out: &mut String) {
            match self {
                BlockKind::Paragraph => out.push_str("Paragraph"),
                BlockKind::Heading { level } => record(out, "Heading", &[("level", level)]),
                BlockKind::BlockQuote => out.push_str("BlockQuote"),
                BlockKind::ListBlock {
                    ordered,
                    start,
                    tight,
                } => record(
                    out,
                    "ListBlock",
                    &[("ordered", ordered), ("start", start), ("tight", tight)],
                ),
                BlockKind::ListItem { task } => record(out, "ListItem", &[("task", task)]),
                BlockKind::CodeBlock { language, fenced } => record(
                    out,
                    "CodeBlock",
                    &[("language", language), ("fenced", fenced)],
                ),
                BlockKind::HtmlBlock => out.push_str("HtmlBlock"),
                BlockKind::ThematicBreak => out.push_str("ThematicBreak"),
                BlockKind::Table {
                    alignments,
                    header,
                    rows,
                } => record(
                    out,
                    "Table",
                    &[
                        ("alignments", alignments),
                        ("header", header),
                        ("rows", rows),
                    ],
                ),
            }
        }
    }

    impl Kt for Alignment {
        fn kt(&self, out: &mut String) {
            out.push_str(match self {
                Alignment::None => "NONE",
                Alignment::Left => "LEFT",
                Alignment::Center => "CENTER",
                Alignment::Right => "RIGHT",
            });
        }
    }

    impl Kt for crate::TableRow {
        fn kt(&self, out: &mut String) {
            record(out, "TableRow", &[("cells", &self.cells)]);
        }
    }

    impl Kt for StyledText {
        fn kt(&self, out: &mut String) {
            record(
                out,
                "StyledText",
                &[("raw", &self.raw), ("spans", &self.spans)],
            );
        }
    }

    impl Kt for TextSpan {
        fn kt(&self, out: &mut String) {
            record(
                out,
                "TextSpan",
                &[
                    ("utf16Start", &self.utf16_start),
                    ("utf16End", &self.utf16_end),
                    ("style", &self.style),
                ],
            );
        }
    }

    impl Kt for SpanStyle {
        fn kt(&self, out: &mut String) {
            match self {
                SpanStyle::Emphasis => out.push_str("Emphasis"),
                SpanStyle::Strong => out.push_str("Strong"),
                SpanStyle::Strikethrough => out.push_str("Strikethrough"),
                SpanStyle::Code => out.push_str("Code"),
                SpanStyle::Link { url, title } => {
                    record(out, "Link", &[("url", url), ("title", title)]);
                }
                SpanStyle::Image { url, title } => {
                    record(out, "Image", &[("url", url), ("title", title)]);
                }
                SpanStyle::Html => out.push_str("Html"),
            }
        }
    }

    impl Kt for CodeToken {
        fn kt(&self, out: &mut String) {
            record(
                out,
                "CodeToken",
                &[
                    ("kind", &self.kind),
                    ("utf16Start", &self.utf16_start),
                    ("utf16End", &self.utf16_end),
                ],
            );
        }
    }

    impl Kt for CodeTokenKind {
        fn kt(&self, out: &mut String) {
            out.push_str(&format!("{self:?}").to_uppercase());
        }
    }

    impl Kt for TocEntry {
        fn kt(&self, out: &mut String) {
            record(
                out,
                "TocEntry",
                &[
                    ("level", &self.level),
                    ("text", &self.text),
                    ("blockId", &self.block_id),
                ],
            );
        }
    }

    impl Kt for StreamPatch {
        fn kt(&self, out: &mut String) {
            record(
                out,
                "StreamPatch",
                &[
                    ("seq", &self.seq),
                    ("unchangedPrefixLen", &self.unchanged_prefix_len),
                    ("textEdit", &self.text_edit),
                    ("tail", &self.tail),
                    ("frozenLen", &self.frozen_len),
                    ("revised", &self.revised),
                ],
            );
        }
    }

    impl Kt for TextEdit {
        fn kt(&self, out: &mut String) {
            record(
                out,
                "TextEdit",
                &[
                    ("blockId", &self.block_id),
                    ("removeUtf16", &self.remove_utf16),
                    ("insert", &self.insert),
                    ("spans", &self.spans),
                    ("tokens", &self.tokens),
                ],
            );
        }
    }

    impl Kt for TokenEdit {
        fn kt(&self, out: &mut String) {
            record(
                out,
                "TokenEdit",
                &[("fromUtf16", &self.from_utf16), ("tokens", &self.tokens)],
            );
        }
    }

    /// Responses, each preceded by its byte length as u32, and their
    /// `toString()`s, one per line.
    #[derive(Default)]
    struct Golden {
        bin: Vec<u8>,
        txt: String,
    }

    impl Golden {
        fn push<T: Flat + Kt>(&mut self, value: &T) {
            let response = encode(value);
            len(response.len()).write(&mut self.bin);
            self.bin.extend_from_slice(&response);
            value.kt(&mut self.txt);
            self.txt.push('\n');
        }

        fn push_raw(&mut self, response: Vec<u8>, txt: &str) {
            len(response.len()).write(&mut self.bin);
            self.bin.extend_from_slice(&response);
            self.txt.push_str(txt);
            self.txt.push('\n');
        }

        fn check(&self, name: &str) {
            let dir = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("tests/golden");
            let bin = dir.join(format!("{name}.bin"));
            let txt = dir.join(format!("{name}.txt"));
            if std::env::var_os("SUMI_BLESS").is_some() {
                std::fs::create_dir_all(&dir).unwrap();
                std::fs::write(&bin, &self.bin).unwrap();
                std::fs::write(&txt, &self.txt).unwrap();
            }
            assert!(
                std::fs::read(&bin).unwrap() == self.bin,
                "{name}.bin differs from the encoder's output; if the format changed on \
                 purpose, bump FORMAT_VERSION and rerun with SUMI_BLESS=1"
            );
            assert_eq!(std::fs::read_to_string(&txt).unwrap(), self.txt);
        }
    }

    #[test]
    fn document() {
        let mut golden = Golden::default();
        let doc = crate::parse(DOCUMENT.into(), Some(options()));
        // Every block kind and span style is covered.
        let kinds: std::collections::HashSet<_> = doc
            .blocks
            .iter()
            .map(|b| std::mem::discriminant(&b.kind))
            .collect();
        assert_eq!(kinds.len(), 9);
        golden.push(&doc);
        golden.push(&crate::parse(String::new(), None));
        golden.check("document");
    }

    #[test]
    fn stream() {
        let mut golden = Golden::default();
        let parser = StreamParser::new(Some(options()));
        let chars: Vec<char> = STREAM.chars().collect();
        let (mut edits, mut token_edits, mut revised) = (0, 0, 0);
        for piece in chars.chunks(6) {
            let patch = parser.push_delta(piece.iter().collect()).unwrap();
            edits += usize::from(patch.text_edit.is_some());
            token_edits +=
                usize::from(patch.text_edit.as_ref().is_some_and(|e| e.tokens.is_some()));
            revised += usize::from(!patch.revised.is_empty());
            golden.push(&patch);
        }
        let last = parser.finish().unwrap();
        revised += usize::from(!last.revised.is_empty());
        golden.push(&last);
        assert!(
            edits > 0 && token_edits > 0 && revised > 0,
            "{edits} {token_edits} {revised}"
        );
        golden.check("stream");
    }

    #[test]
    fn other_responses() {
        let mut golden = Golden::default();
        let tokens = crate::highlight_code("let 名 = \"👋\";".into(), "rust".into());
        golden.push(&tokens);
        let languages = vec!["rust".to_string(), "kotlin".to_string()];
        golden.push(&languages);
        golden.push(&Some("- [x] 买菜".to_string()));
        golden.push(&None::<String>);

        let mut buf = Vec::new();
        error(&mut buf, &SumiError::AlreadyFinished);
        golden.push_raw(buf, "AlreadyFinished");
        let mut buf = Vec::new();
        panic(&mut buf, "boom 💥");
        golden.push_raw(buf, "InternalException: boom 💥");
        golden.check("other");
    }

    #[test]
    fn integers_are_little_endian() {
        let mut buf = Vec::new();
        0x0102_0304_u32.write(&mut buf);
        0x0506_0708_090a_0b0c_u64.write(&mut buf);
        "é".write(&mut buf);
        assert_eq!(
            buf,
            [4, 3, 2, 1, 12, 11, 10, 9, 8, 7, 6, 5, 2, 0, 0, 0, 0xc3, 0xa9]
        );
    }
}
