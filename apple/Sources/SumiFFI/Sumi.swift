// The public functions and the StreamParser of the Swift bindings, on top of
// the C functions declared in crates/sumi-ffi/include/sumi_ffi.h.
//
// Strings go in as their own UTF-8 storage, without a copy. Every response
// comes back as a SumiBuffer that this file decodes and then frees, so
// nothing the Rust library allocates outlives the call that returned it.
// The only other Rust allocation is a StreamParser's, which its deinit
// frees.

import Foundation
import SumiFFIC

/// Parses a Markdown document.
public func parse(markdown: String, options: ParseOptions? = nil) -> Document {
    let response = withUTF8(markdown) { sumi_parse($0, $1, flags(options)) }
    return takeValue(response) { try $0.document() }
}

/// Sets the checkbox of the GFM task list item `blockId` in `markdown`.
///
/// Returns the edited text, or `nil` if `blockId` is not a task list item
/// of `markdown`. Block ids do not change.
public func setTaskChecked(markdown: String, blockId: UInt64, checked: Bool) -> String? {
    let response = withUTF8(markdown) { sumi_set_task_checked($0, $1, blockId, checked) }
    return takeValue(response) { try $0.optional { try $0.string() } }
}

/// `markdown` as one self-contained HTML page titled `title`, read as
/// SumiApp reads it (with math and diagrams) and with highlighted code.
/// Headings get GitHub-style ids, and the built-in style sheet follows light
/// and dark mode; `css` replaces it when given. `forPrint` keeps its light
/// look alone, for paper and PDF.
public func renderHtml(markdown: String, title: String, css: String? = nil, forPrint: Bool = false) -> String {
    let response = withUTF8(markdown) { markdown, markdownLen in
        withUTF8(title) { title, titleLen in
            withUTF8(css ?? "") { sumi_render_html(markdown, markdownLen, title, titleLen, $0, $1, forPrint) }
        }
    }
    return takeValue(response) { try $0.string() }
}

/// Splits code into semantic tokens for syntax highlighting. `language` is
/// a code block's info string, such as `rust` or `ts`.
///
/// Returns no tokens for unknown languages, including languages left out of
/// the build (see the `highlight` feature of the sumi-ffi crate).
public func highlightCode(code: String, language: String) -> [CodeToken] {
    let response = withUTF8(code) { code, codeLen in
        withUTF8(language) { sumi_highlight_code(code, codeLen, $0, $1) }
    }
    return takeValue(response) { try $0.codeTokens() }
}

/// The language names and aliases that ``highlightCode(code:language:)``
/// knows.
public func highlightLanguages() -> [String] {
    takeValue(sumi_highlight_languages()) { try $0.strings() }
}

/// Lays out a LaTeX formula in the syntax of KaTeX: the `latex` of a
/// ``SpanStyle/math(latex:display:)`` span, or the text of a
/// ``BlockKind/math`` block with `display` set. Throws ``MathError`` when the
/// formula is invalid.
public func mathLayout(latex: String, display: Bool) throws -> MathLayout {
    let response = withUTF8(latex) { sumi_math_layout($0, $1, display) }
    return try takeValue(response) { try $0.mathResult() }.get()
}

/// Lays out a Mermaid diagram, the text of a ``BlockKind/diagram`` block, in
/// the colors of `palette`. Throws ``DiagramError`` when the source has a
/// mistake, or is of a kind that is not supported; show it as code then.
///
/// Most take a few milliseconds, but one with hundreds of nodes can take a
/// second.
public func diagramLayout(source: String, palette: DiagramPalette) throws -> DiagramLayout {
    let colors = SumiDiagramPalette(
        text: palette.text, secondary_text: palette.secondaryText, background: palette.background,
        accent: palette.accent, line: palette.line
    )
    let response = withUTF8(source) { sumi_diagram_layout($0, $1, colors) }
    return try takeValue(response) { try $0.diagramResult() }.get()
}

/// Incremental parser for streaming Markdown, such as LLM output.
///
/// The parser locks internally, so it can be shared across threads; calls on
/// one instance should still be made in order by a single producer.
public protocol StreamParserProtocol: AnyObject, Sendable {
    /// A snapshot of the current document.
    func document() -> Document

    /// Ends the stream, freezing every block, and returns the final patch.
    func finish() throws -> StreamPatch

    /// Appends a chunk of Markdown and returns the resulting patch.
    func pushDelta(chunk: String) throws -> StreamPatch
}

/// Incremental parser for streaming Markdown, such as LLM output.
///
/// The parser locks internally, so it can be shared across threads; calls on
/// one instance should still be made in order by a single producer.
///
/// The Rust parser is freed when this object is deinitialized. A method call
/// keeps the object alive until it returns, so the parser is never freed
/// while a call on another thread is using it.
open class StreamParser: StreamParserProtocol, @unchecked Sendable {
    // `@unchecked`: the Rust parser behind the pointer locks internally.
    private let parser: OpaquePointer

    /// Creates a streaming parser.
    public init(options: ParseOptions? = nil) {
        checkFormatVersion()
        guard let parser = sumi_parser_new(flags(options)) else {
            fatalError("sumi-ffi: could not create a StreamParser")
        }
        self.parser = parser
    }

    deinit {
        sumi_parser_free(parser)
    }

    /// A snapshot of the current document.
    open func document() -> Document {
        takeValue(sumi_parser_document(parser)) { try $0.document() }
    }

    /// Ends the stream, freezing every block, and returns the final patch.
    open func finish() throws -> StreamPatch {
        try takeResponse(sumi_parser_finish(parser)) { try $0.streamPatch() }
    }

    /// Appends a chunk of Markdown and returns the resulting patch.
    open func pushDelta(chunk: String) throws -> StreamPatch {
        let parser = self.parser
        let response = withUTF8(chunk) { sumi_parser_push(parser, $0, $1) }
        return try takeResponse(response) { try $0.streamPatch() }
    }
}

// MARK: Calling the C functions

/// Whether the library writes the format that this decoder reads, and that
/// the header declares; checked once, so that a stale
/// SumiFFIC.xcframework fails clearly.
let formatVersionMatches: Bool =
    sumi_format_version() == FlatDecoder.formatVersion
    && Int(SUMI_FORMAT_VERSION) == Int(FlatDecoder.formatVersion)

private func checkFormatVersion() {
    if !formatVersionMatches {
        fatalError(
            "sumi-ffi: libsumi_ffi writes format \(sumi_format_version()) but the Swift bindings read "
                + "format \(FlatDecoder.formatVersion); rebuild SumiFFIC.xcframework"
        )
    }
}

/// The option bits of the C functions.
private func flags(_ options: ParseOptions?) -> UInt32 {
    guard let options else { return 0 }
    var flags: UInt32 = 0
    if options.softBreak == .newline { flags |= UInt32(SUMI_SOFT_BREAK_NEWLINE) }
    if options.optimisticInline { flags |= UInt32(SUMI_OPTIMISTIC_INLINE) }
    if options.highlightCode { flags |= UInt32(SUMI_HIGHLIGHT_CODE) }
    if options.math { flags |= UInt32(SUMI_MATH) }
    if options.diagrams { flags |= UInt32(SUMI_DIAGRAMS) }
    return flags
}

/// Calls `body` with the UTF-8 bytes of `string` and their count. The
/// pointer is valid only during the call.
@inline(__always)
private func withUTF8<R>(_ string: String, _ body: (UnsafePointer<UInt8>?, Int) -> R) -> R {
    var string = string
    // Native Swift strings are already UTF-8, so this copies nothing; a
    // bridged NSString is converted first.
    return string.withUTF8 { body($0.baseAddress, $0.count) }
}

/// Decodes a response with `read` and frees it. Throws ``SumiError`` or
/// ``SumiInternalError``.
@inline(__always)
func takeResponse<T>(_ response: SumiBuffer, _ read: (inout FlatDecoder) throws -> T) throws -> T {
    defer { sumi_buffer_free(response) }
    checkFormatVersion()
    return try FlatDecoder.decode(UnsafeRawBufferPointer(start: response.data, count: response.len), read)
}

/// Decodes a response of a function that does not throw, and frees it. A
/// panic in the library, or a response that cannot be decoded, stops the
/// program, as it did with the UniFFI bindings.
@inline(__always)
func takeValue<T>(_ response: SumiBuffer, _ read: (inout FlatDecoder) throws -> T) -> T {
    do {
        return try takeResponse(response, read)
    } catch {
        fatalError("sumi-ffi: \(error)")
    }
}
