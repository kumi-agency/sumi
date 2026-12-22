//! C exports for the hand-written Swift bindings in `apple/Sources/SumiFFI`,
//! declared in `include/sumi_ffi.h`. The two must stay in step.
//!
//! Strings go in as a pointer to UTF-8 bytes and a byte length; Swift passes
//! its own UTF-8 storage without copying it. The bytes are only read during
//! the call. Invalid UTF-8, which Swift strings never hold, is replaced.
//!
//! Values come back as one [`SumiBuffer`] in the format of [`crate::flat`],
//! which also carries errors and panics. The caller owns the buffer and
//! frees it with [`sumi_buffer_free`] once it has decoded it.
//!
//! A stream parser is an opaque pointer from [`sumi_parser_new`], freed with
//! [`sumi_parser_free`]. It locks internally, so calls on one parser may come
//! from any thread, as long as none is still running when it is freed.
//!
//! Every function catches panics, so that none unwinds into the caller.

#![allow(unsafe_code)]

use std::borrow::Cow;
use std::mem::ManuallyDrop;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::ptr;

use crate::{flat, StreamParser};

/// A response in the flat format, owned by the caller until it passes it to
/// [`sumi_buffer_free`].
#[repr(C)]
#[derive(Debug)]
pub struct SumiBuffer {
    /// The bytes; never null for a buffer returned by this library.
    pub data: *mut u8,
    /// The number of bytes.
    pub len: usize,
    /// The allocation's capacity, needed to free it. Do not change it.
    pub capacity: usize,
}

impl SumiBuffer {
    fn new(bytes: Vec<u8>) -> Self {
        let mut bytes = ManuallyDrop::new(bytes);
        Self {
            data: bytes.as_mut_ptr(),
            len: bytes.len(),
            capacity: bytes.capacity(),
        }
    }

    /// The bytes, for tests and benchmarks written in Rust.
    ///
    /// # Safety
    ///
    /// The buffer must come from this library and must not have been freed.
    pub unsafe fn as_slice(&self) -> &[u8] {
        if self.data.is_null() {
            return &[];
        }
        // SAFETY: `data` points to `len` initialized bytes of a live `Vec`.
        unsafe { std::slice::from_raw_parts(self.data, self.len) }
    }
}

/// Runs `f` and returns its response, turning an error or a panic into an
/// error response.
fn respond(f: impl FnOnce() -> Result<Vec<u8>, crate::SumiError>) -> SumiBuffer {
    SumiBuffer::new(flat::respond(f))
}

/// Reads a string argument.
///
/// # Safety
///
/// Unless `len` is 0, `data` must point to `len` readable bytes that stay
/// unchanged for the lifetime `'a`, which must not outlive the call.
unsafe fn text<'a>(data: *const u8, len: usize) -> Cow<'a, str> {
    if len == 0 {
        return Cow::Borrowed("");
    }
    assert!(
        !data.is_null(),
        "null string pointer with a non-zero length"
    );
    // SAFETY: see above.
    let bytes = unsafe { std::slice::from_raw_parts(data, len) };
    String::from_utf8_lossy(bytes)
}

/// The parser behind a pointer from [`sumi_parser_new`].
///
/// # Safety
///
/// `parser` must come from [`sumi_parser_new`] and must not have been
/// freed. The Swift `StreamParser` frees it in `deinit`, which cannot run
/// while one of its methods is running.
unsafe fn parser<'a>(parser: *const StreamParser) -> &'a StreamParser {
    assert!(!parser.is_null(), "null StreamParser");
    // SAFETY: see above; `StreamParser` is `Sync`, so a shared reference
    // may be used from any thread.
    unsafe { &*parser }
}

/// The version of the flat format, the first byte of every response.
#[no_mangle]
pub extern "C" fn sumi_format_version() -> u8 {
    flat::FORMAT_VERSION
}

/// Frees a buffer returned by this library. A buffer with a null `data` is
/// ignored.
///
/// # Safety
///
/// `buffer` must come from this library, unchanged, and must be freed once.
#[no_mangle]
pub unsafe extern "C" fn sumi_buffer_free(buffer: SumiBuffer) {
    if buffer.data.is_null() {
        return;
    }
    // SAFETY: the fields come from `SumiBuffer::new`, so they describe a
    // `Vec<u8>` that has not been freed. Freeing memory does not panic.
    drop(unsafe { Vec::from_raw_parts(buffer.data, buffer.len, buffer.capacity) });
}

/// Parses a Markdown document. Returns a `Document`.
///
/// # Safety
///
/// `markdown` must point to `markdown_len` readable bytes, or be null if
/// `markdown_len` is 0.
#[no_mangle]
pub unsafe extern "C" fn sumi_parse(
    markdown: *const u8,
    markdown_len: usize,
    flags: u32,
) -> SumiBuffer {
    respond(|| {
        // SAFETY: see above.
        let markdown = unsafe { text(markdown, markdown_len) };
        let document = crate::parse_str(&markdown, crate::options_from_flags(flags));
        Ok(flat::encode(&document))
    })
}

/// Sets the checkbox of a GFM task list item. Returns an optional string:
/// the edited text, or none if `block_id` is not a task list item.
///
/// # Safety
///
/// As for [`sumi_parse`].
#[no_mangle]
pub unsafe extern "C" fn sumi_set_task_checked(
    markdown: *const u8,
    markdown_len: usize,
    block_id: u64,
    checked: bool,
) -> SumiBuffer {
    respond(|| {
        // SAFETY: see above.
        let markdown = unsafe { text(markdown, markdown_len) };
        let edited = sumi_core::set_task_checked(&markdown, block_id, checked);
        Ok(flat::encode(&edited))
    })
}

/// Splits code into syntax tokens. Returns a list of `CodeToken`s.
///
/// # Safety
///
/// As for [`sumi_parse`], for both strings.
#[no_mangle]
pub unsafe extern "C" fn sumi_highlight_code(
    code: *const u8,
    code_len: usize,
    language: *const u8,
    language_len: usize,
) -> SumiBuffer {
    respond(|| {
        // SAFETY: see above.
        let (code, language) = unsafe { (text(code, code_len), text(language, language_len)) };
        Ok(flat::encode(&crate::highlight::tokens(&code, &language)))
    })
}

/// Lays out a LaTeX formula, in display style if `display` is set. Returns
/// a math result: a `MathLayout`, or the error message if the formula is
/// invalid.
///
/// # Safety
///
/// As for [`sumi_parse`].
#[no_mangle]
pub unsafe extern "C" fn sumi_math_layout(
    latex: *const u8,
    latex_len: usize,
    display: bool,
) -> SumiBuffer {
    respond(|| {
        // SAFETY: see above.
        let latex = unsafe { text(latex, latex_len) };
        Ok(flat::encode(&sumi_math::layout(&latex, display)))
    })
}

/// The colors of a diagram, as `0xRRGGBBAA`; see [`sumi_diagram::Palette`].
#[repr(C)]
#[derive(Clone, Copy, Debug)]
pub struct SumiDiagramPalette {
    /// The color of text.
    pub text: u32,
    /// The color of less important text.
    pub secondary_text: u32,
    /// The color behind the diagram.
    pub background: u32,
    /// The color of borders and highlights.
    pub accent: u32,
    /// The color of thin lines.
    pub line: u32,
}

/// Lays out a Mermaid diagram in the colors of `palette`. Returns a diagram
/// result: a `DiagramLayout`, or the error message if it cannot be laid out.
///
/// # Safety
///
/// As for [`sumi_parse`].
#[no_mangle]
pub unsafe extern "C" fn sumi_diagram_layout(
    source: *const u8,
    source_len: usize,
    palette: SumiDiagramPalette,
) -> SumiBuffer {
    respond(|| {
        // SAFETY: see above.
        let source = unsafe { text(source, source_len) };
        let palette = sumi_diagram::Palette {
            text: palette.text,
            secondary_text: palette.secondary_text,
            background: palette.background,
            accent: palette.accent,
            line: palette.line,
        };
        Ok(flat::encode(&sumi_diagram::layout(&source, &palette)))
    })
}

/// `markdown` as one self-contained HTML page titled `title`, with `css` in
/// place of the built-in style sheet when it is not empty, and with the
/// light look alone when `print` is set. Returns a string.
///
/// # Safety
///
/// As for [`sumi_parse`], for the three strings.
#[no_mangle]
pub unsafe extern "C" fn sumi_render_html(
    markdown: *const u8,
    markdown_len: usize,
    title: *const u8,
    title_len: usize,
    css: *const u8,
    css_len: usize,
    print: bool,
) -> SumiBuffer {
    respond(|| {
        // SAFETY: see above.
        let (markdown, title, css) = unsafe {
            (
                text(markdown, markdown_len),
                text(title, title_len),
                text(css, css_len),
            )
        };
        let html = crate::render_html(
            markdown.into_owned(),
            title.into_owned(),
            css.into_owned(),
            print,
        );
        Ok(flat::encode(&html))
    })
}

/// The language names and aliases that [`sumi_highlight_code`] knows.
/// Returns a list of strings.
#[no_mangle]
pub extern "C" fn sumi_highlight_languages() -> SumiBuffer {
    respond(|| Ok(flat::encode(&crate::highlight_languages())))
}

/// Creates a stream parser with the given option bits. Returns null if
/// creating it panicked.
#[no_mangle]
pub extern "C" fn sumi_parser_new(flags: u32) -> *mut StreamParser {
    catch_unwind(|| {
        Box::into_raw(Box::new(StreamParser::new(crate::options_from_flags(
            flags,
        ))))
    })
    .unwrap_or(ptr::null_mut())
}

/// Frees a stream parser. Null is ignored.
///
/// # Safety
///
/// `parser` must come from [`sumi_parser_new`], must be freed once, and no
/// call on it may be running or start afterwards.
#[no_mangle]
pub unsafe extern "C" fn sumi_parser_free(parser: *mut StreamParser) {
    if parser.is_null() {
        return;
    }
    // SAFETY: see above.
    let parser = unsafe { Box::from_raw(parser) };
    // Dropping the parser frees memory only; a panic there is ignored.
    let _ = catch_unwind(AssertUnwindSafe(move || drop(parser)));
}

/// Appends a chunk of Markdown. Returns a `StreamPatch`, or the error
/// `AlreadyFinished`.
///
/// # Safety
///
/// `parser` as for [`sumi_parser_free`], except that it stays alive; `chunk`
/// as for [`sumi_parse`].
#[no_mangle]
pub unsafe extern "C" fn sumi_parser_push(
    parser: *const StreamParser,
    chunk: *const u8,
    chunk_len: usize,
) -> SumiBuffer {
    respond(|| {
        // SAFETY: see above.
        let (parser, chunk) = unsafe { (self::parser(parser), text(chunk, chunk_len)) };
        Ok(flat::encode(&parser.push_str(&chunk)?))
    })
}

/// Ends the stream. Returns the final `StreamPatch`, or the error
/// `AlreadyFinished`.
///
/// # Safety
///
/// As for [`sumi_parser_push`].
#[no_mangle]
pub unsafe extern "C" fn sumi_parser_finish(parser: *const StreamParser) -> SumiBuffer {
    respond(|| {
        // SAFETY: see above.
        let parser = unsafe { self::parser(parser) };
        Ok(flat::encode(&parser.finish()?))
    })
}

/// A snapshot of the parser's document. Returns a `Document`.
///
/// # Safety
///
/// As for [`sumi_parser_push`].
#[no_mangle]
pub unsafe extern "C" fn sumi_parser_document(parser: *const StreamParser) -> SumiBuffer {
    respond(|| {
        // SAFETY: see above.
        let parser = unsafe { self::parser(parser) };
        Ok(flat::encode(&parser.document()))
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{ParseOptions, SoftBreak, SumiError};

    /// Copies a response and frees it.
    fn take(buffer: SumiBuffer) -> Vec<u8> {
        // SAFETY: `buffer` comes from this library and is freed once.
        unsafe {
            let bytes = buffer.as_slice().to_vec();
            sumi_buffer_free(buffer);
            bytes
        }
    }

    fn error_response(e: &SumiError) -> Vec<u8> {
        let mut buf = Vec::new();
        flat::error(&mut buf, e);
        buf
    }

    /// The panic status, after the version byte.
    fn is_panic(response: &[u8]) -> bool {
        response[..2] == [flat::FORMAT_VERSION, 2]
    }

    fn parse_c(markdown: &str, flags: u32) -> Vec<u8> {
        // SAFETY: a valid string.
        take(unsafe { sumi_parse(markdown.as_ptr(), markdown.len(), flags) })
    }

    #[test]
    fn functions_match_the_rust_api() {
        let src = "# Hi\n\n- [ ] 买菜 👋\n\n```rust\nlet x = 1;\n```\n";
        let options = ParseOptions {
            soft_break: SoftBreak::Newline,
            optimistic_inline: true,
            highlight_code: true,
            math: false,
            diagrams: false,
        };
        assert_eq!(
            parse_c(src, 7),
            flat::encode(&crate::parse(src.into(), Some(options)))
        );
        assert_eq!(
            parse_c(src, 0),
            flat::encode(&crate::parse(src.into(), None))
        );
        // Unknown bits are ignored.
        assert_eq!(parse_c(src, 0xe0), parse_c(src, 0));

        let item = crate::parse(src.into(), None).blocks[2].id;
        for (id, checked) in [(item, true), (item, false), (0, true)] {
            // SAFETY: a valid string.
            let response =
                take(unsafe { sumi_set_task_checked(src.as_ptr(), src.len(), id, checked) });
            let expected = crate::set_task_checked(src.into(), id, checked);
            assert_eq!(response, flat::encode(&expected));
        }

        let (code, language) = ("let 名 = \"👋\";", "rust");
        // SAFETY: valid strings.
        let response = take(unsafe {
            sumi_highlight_code(code.as_ptr(), code.len(), language.as_ptr(), language.len())
        });
        let expected = crate::highlight_code(code.into(), language.into());
        assert!(!expected.is_empty());
        assert_eq!(response, flat::encode(&expected));

        assert_eq!(
            take(sumi_highlight_languages()),
            flat::encode(&crate::highlight_languages())
        );

        let (title, css) = ("Notes 👋", "body { margin: 0; }");
        for (css, print) in [("", false), ("", true), (css, false)] {
            // SAFETY: valid strings.
            let response = take(unsafe {
                sumi_render_html(
                    src.as_ptr(),
                    src.len(),
                    title.as_ptr(),
                    title.len(),
                    css.as_ptr(),
                    css.len(),
                    print,
                )
            });
            let expected = crate::render_html(src.into(), title.into(), css.into(), print);
            assert!(expected.contains("<title>Notes 👋</title>"));
            assert_eq!(response, flat::encode(&expected));
        }
        assert_eq!(sumi_format_version(), flat::FORMAT_VERSION);
    }

    #[test]
    fn stream_matches_the_rust_api() {
        let src = "Intro **bold** and *more\n\n```kotlin\nval x = 1 // one\n```\n\n- a\n";
        let expected = StreamParser::new(crate::options_from_flags(6));
        let parser = sumi_parser_new(6);
        assert!(!parser.is_null());
        let chars: Vec<char> = src.chars().collect();
        for piece in chars.chunks(3) {
            let piece: String = piece.iter().collect();
            // SAFETY: a live parser and a valid string.
            let response = take(unsafe { sumi_parser_push(parser, piece.as_ptr(), piece.len()) });
            assert_eq!(response, flat::encode(&expected.push_delta(piece).unwrap()));
        }
        // SAFETY: a live parser.
        unsafe {
            assert_eq!(
                take(sumi_parser_document(parser)),
                flat::encode(&expected.document())
            );
            assert_eq!(
                take(sumi_parser_finish(parser)),
                flat::encode(&expected.finish().unwrap())
            );
            let finished = error_response(&SumiError::AlreadyFinished);
            assert_eq!(take(sumi_parser_finish(parser)), finished);
            assert_eq!(take(sumi_parser_push(parser, "x".as_ptr(), 1)), finished);
            // The document is still there after the end.
            assert_eq!(
                take(sumi_parser_document(parser)),
                flat::encode(&expected.document())
            );
            sumi_parser_free(parser);
        }
    }

    #[test]
    fn empty_and_invalid_arguments() {
        // SAFETY: a null pointer with length 0 is allowed.
        let empty = take(unsafe { sumi_parse(ptr::null(), 0, 0) });
        assert_eq!(empty, flat::encode(&crate::parse(String::new(), None)));

        // Invalid UTF-8 is replaced rather than rejected.
        let bytes = b"a\xffb";
        // SAFETY: three readable bytes.
        let response = take(unsafe { sumi_parse(bytes.as_ptr(), bytes.len(), 0) });
        assert_eq!(response, parse_c("a\u{fffd}b", 0));

        // Misuse is reported as a panic response, not undefined behavior.
        // SAFETY: the null pointers are checked.
        unsafe {
            assert!(is_panic(&take(sumi_parse(ptr::null(), 3, 0))));
            assert!(is_panic(&take(sumi_parser_push(
                ptr::null(),
                ptr::null(),
                0
            ))));
            assert!(is_panic(&take(sumi_parser_finish(ptr::null()))));
            assert!(is_panic(&take(sumi_parser_document(ptr::null()))));
            sumi_parser_free(ptr::null_mut());
            sumi_buffer_free(SumiBuffer {
                data: ptr::null_mut(),
                len: 0,
                capacity: 0,
            });
        }
    }

    #[test]
    fn panics_become_responses() {
        let response = respond(|| panic!("boom 💥"));
        let bytes = take(response);
        let mut expected = Vec::new();
        flat::panic(&mut expected, "boom 💥");
        assert_eq!(bytes, expected);
    }

    #[test]
    fn one_parser_shared_across_threads() {
        struct Shared(*mut StreamParser);
        // SAFETY: `StreamParser` is `Sync`, and the pointer outlives the
        // threads, which are joined before it is freed.
        unsafe impl Send for Shared {}
        unsafe impl Sync for Shared {}

        let shared = Shared(sumi_parser_new(4));
        std::thread::scope(|scope| {
            for t in 0..8 {
                let shared = &shared;
                scope.spawn(move || {
                    for i in 0..200 {
                        let chunk = format!("t{t} {i} `x` ");
                        // SAFETY: the parser is alive until all threads end.
                        let response = take(unsafe {
                            sumi_parser_push(shared.0, chunk.as_ptr(), chunk.len())
                        });
                        assert_eq!(response[..2], [flat::FORMAT_VERSION, 0]);
                    }
                });
            }
        });
        // SAFETY: every call has returned.
        unsafe {
            let document = take(sumi_parser_document(shared.0));
            assert_eq!(document[..2], [flat::FORMAT_VERSION, 0]);
            sumi_parser_free(shared.0);
        }
    }
}
