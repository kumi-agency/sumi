// Decodes responses in the flat format of crates/sumi-ffi/src/flat.rs, which
// documents the layout. Keep the two in step; the Kotlin decoder
// (android/sumi-compose/.../ffi/FlatDecoder.kt) reads the same format, and
// apple/Tests/SumiFFITests decodes the golden files in
// crates/sumi-ffi/tests/golden.

import Foundation

/// A response that could not be decoded, or a panic in the Rust library.
/// Thrown by ``StreamParser/pushDelta(chunk:)`` and
/// ``StreamParser/finish()``; the functions that do not throw stop the
/// program instead, as the UniFFI bindings did.
struct SumiInternalError: LocalizedError, CustomStringConvertible {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var errorDescription: String? { message }
    var description: String { "SumiInternalError: \(message)" }
}

/// Reads one response. The bytes stay owned by the caller.
struct FlatDecoder {
    /// The format version this decoder reads, `flat::FORMAT_VERSION` in Rust.
    static let formatVersion: UInt8 = 3

    private static let statusOk: UInt8 = 0
    private static let statusError: UInt8 = 1
    private static let statusPanic: UInt8 = 2

    private let base: UnsafePointer<UInt8>?
    private let count: Int
    private var position = 0

    private init(_ bytes: UnsafeRawBufferPointer) {
        base = bytes.baseAddress.map { $0.assumingMemoryBound(to: UInt8.self) }
        count = bytes.count
    }

    /// Decodes a response with `read`, which reads the value of a
    /// successful response. Throws ``SumiError`` for an error response and
    /// ``SumiInternalError`` for a panic or a malformed response.
    static func decode<T>(_ bytes: UnsafeRawBufferPointer, _ read: (inout FlatDecoder) throws -> T) throws -> T {
        var decoder = FlatDecoder(bytes)
        let version = try decoder.u8()
        guard version == formatVersion else {
            throw SumiInternalError("libsumi_ffi returned format \(version), expected \(formatVersion)")
        }
        switch try decoder.u8() {
        case statusOk:
            break
        case statusError:
            let code = try decoder.u8()
            switch code {
            case 1: throw SumiError.AlreadyFinished
            default: throw SumiInternalError("unknown error code \(code)")
            }
        case statusPanic:
            throw SumiInternalError(try decoder.string())
        case let status:
            throw SumiInternalError("unknown status \(status)")
        }
        let value = try read(&decoder)
        guard decoder.position == decoder.count else {
            throw SumiInternalError("\(decoder.count - decoder.position) bytes left over in a response")
        }
        return value
    }

    // MARK: Primitives

    private var remaining: Int { count - position }

    private func truncated() -> SumiInternalError {
        SumiInternalError("response ends early, at byte \(position) of \(count)")
    }

    mutating func u8() throws -> UInt8 {
        guard let base, position < count else { throw truncated() }
        let value = base[position]
        position += 1
        return value
    }

    mutating func u32() throws -> UInt32 {
        guard let base, remaining >= 4 else { throw truncated() }
        let value = UnsafeRawPointer(base).loadUnaligned(fromByteOffset: position, as: UInt32.self)
        position += 4
        return UInt32(littleEndian: value)
    }

    mutating func u64() throws -> UInt64 {
        guard let base, remaining >= 8 else { throw truncated() }
        let value = UnsafeRawPointer(base).loadUnaligned(fromByteOffset: position, as: UInt64.self)
        position += 8
        return UInt64(littleEndian: value)
    }

    mutating func f32() throws -> Float {
        Float(bitPattern: try u32())
    }

    mutating func bool() throws -> Bool {
        switch try u8() {
        case 0: return false
        case 1: return true
        case let b: throw SumiInternalError("invalid bool \(b)")
        }
    }

    /// A string or list length. It can't exceed the bytes left, since every
    /// byte or item takes at least one.
    private mutating func length() throws -> Int {
        let n = Int(try u32())
        guard n <= remaining else { throw SumiInternalError("invalid length \(n)") }
        return n
    }

    mutating func string() throws -> String {
        let n = try length()
        guard n > 0, let base else { return "" }
        let s = String(decoding: UnsafeBufferPointer(start: base + position, count: n), as: UTF8.self)
        position += n
        return s
    }

    mutating func optional<T>(_ read: (inout FlatDecoder) throws -> T) throws -> T? {
        switch try u8() {
        case 0: return nil
        case 1: return try read(&self)
        case let tag: throw SumiInternalError("invalid option tag \(tag)")
        }
    }

    mutating func list<T>(_ read: (inout FlatDecoder) throws -> T) throws -> [T] {
        let n = try length()
        var items: [T] = []
        items.reserveCapacity(n)
        for _ in 0..<n {
            items.append(try read(&self))
        }
        return items
    }

    // MARK: Values, in the order of flat.rs

    mutating func document() throws -> Document {
        Document(blocks: try list { try $0.block() }, toc: try list { try $0.tocEntry() })
    }

    mutating func block() throws -> Block {
        Block(
            id: try u64(),
            depth: try u8(),
            parentId: try optional { try $0.u64() },
            kind: try blockKind(),
            text: try styledText(),
            codeTokens: try optional { try $0.codeTokens() }
        )
    }

    mutating func blockKind() throws -> BlockKind {
        switch try u8() {
        case 0: return .paragraph
        case 1: return .heading(level: try u8())
        case 2: return .blockQuote
        case 3: return .listBlock(ordered: try bool(), start: try u64(), tight: try bool())
        case 4: return .listItem(task: try optional { try $0.bool() })
        case 5: return .codeBlock(language: try optional { try $0.string() }, fenced: try bool())
        case 6: return .htmlBlock
        case 7: return .thematicBreak
        case 9: return .math
        case 10: return .diagram
        case 8:
            return .table(
                alignments: try list { try $0.alignment() },
                header: try list { try $0.styledText() },
                rows: try list { TableRow(cells: try $0.list { try $0.styledText() }) }
            )
        case let tag: throw SumiInternalError("invalid block kind \(tag)")
        }
    }

    mutating func alignment() throws -> Alignment {
        switch try u8() {
        case 0: return .none
        case 1: return .left
        case 2: return .center
        case 3: return .right
        case let tag: throw SumiInternalError("invalid alignment \(tag)")
        }
    }

    mutating func styledText() throws -> StyledText {
        StyledText(raw: try string(), spans: try list { try $0.textSpan() })
    }

    mutating func textSpan() throws -> TextSpan {
        TextSpan(utf16Start: try u32(), utf16End: try u32(), style: try spanStyle())
    }

    mutating func spanStyle() throws -> SpanStyle {
        switch try u8() {
        case 0: return .emphasis
        case 1: return .strong
        case 2: return .strikethrough
        case 3: return .code
        case 4: return .link(url: try string(), title: try string())
        case 5: return .image(url: try string(), title: try string())
        case 6: return .html
        case 7: return .math(latex: try string(), display: try bool())
        case let tag: throw SumiInternalError("invalid span style \(tag)")
        }
    }

    mutating func codeTokens() throws -> [CodeToken] {
        try list { try $0.codeToken() }
    }

    mutating func codeToken() throws -> CodeToken {
        CodeToken(kind: try codeTokenKind(), utf16Start: try u32(), utf16End: try u32())
    }

    mutating func codeTokenKind() throws -> CodeTokenKind {
        switch try u8() {
        case 0: return .keyword
        case 1: return .type
        case 2: return .constant
        case 3: return .string
        case 4: return .number
        case 5: return .comment
        case 6: return .function
        case 7: return .attribute
        case 8: return .variable
        case 9: return .property
        case let tag: throw SumiInternalError("invalid code token kind \(tag)")
        }
    }

    mutating func tocEntry() throws -> TocEntry {
        TocEntry(level: try u8(), text: try string(), blockId: try u64())
    }

    mutating func streamPatch() throws -> StreamPatch {
        StreamPatch(
            seq: try u64(),
            unchangedPrefixLen: try u32(),
            textEdit: try optional { try $0.textEdit() },
            tail: try list { try $0.block() },
            frozenLen: try u32(),
            revised: try list { try $0.block() }
        )
    }

    mutating func textEdit() throws -> TextEdit {
        TextEdit(
            blockId: try u64(),
            removeUtf16: try u32(),
            insert: try string(),
            spans: try list { try $0.textSpan() },
            tokens: try optional { try $0.tokenEdit() }
        )
    }

    mutating func tokenEdit() throws -> TokenEdit {
        TokenEdit(fromUtf16: try u32(), tokens: try codeTokens())
    }

    mutating func strings() throws -> [String] {
        try list { try $0.string() }
    }

    /// A math result: the layout, or the ``MathError`` it carries.
    mutating func mathResult() throws -> Result<MathLayout, MathError> {
        switch try u8() {
        case 0: return .success(try mathLayout())
        case 1: return .failure(MathError(message: try string()))
        case let tag: throw SumiInternalError("invalid math result \(tag)")
        }
    }

    mutating func mathLayout() throws -> MathLayout {
        MathLayout(width: try f32(), height: try f32(), depth: try f32(), items: try list { try $0.mathItem() })
    }

    /// A diagram result: the layout, or the ``DiagramError`` it carries.
    mutating func diagramResult() throws -> Result<DiagramLayout, DiagramError> {
        switch try u8() {
        case 0: return .success(try diagramLayout())
        case 1: return .failure(DiagramError(message: try string()))
        case let tag: throw SumiInternalError("invalid diagram result \(tag)")
        }
    }

    mutating func diagramLayout() throws -> DiagramLayout {
        DiagramLayout(
            kind: try string(), label: try string(), width: try f32(), height: try f32(), background: try u32(),
            items: try list { try $0.diagramItem() }
        )
    }

    mutating func diagramItem() throws -> DiagramItem {
        switch try u8() {
        case 0:
            return .path(
                commands: try list { try $0.mathPathCommand() },
                fill: try optional { try $0.u32() },
                stroke: try optional { try $0.diagramStroke() }
            )
        case 1:
            return .text(try diagramText())
        case let tag: throw SumiInternalError("invalid diagram item \(tag)")
        }
    }

    mutating func diagramStroke() throws -> DiagramStroke {
        DiagramStroke(color: try u32(), width: try f32(), dash: try list { try $0.f32() }, round: try bool())
    }

    mutating func diagramText() throws -> DiagramText {
        DiagramText(
            x: try f32(), y: try f32(), size: try f32(), anchor: try textAnchor(), angle: try f32(), color: try u32(),
            maxWidth: try optional { try $0.f32() },
            runs: try list { try $0.diagramTextRun() }
        )
    }

    mutating func textAnchor() throws -> TextAnchor {
        switch try u8() {
        case 0: return .start
        case 1: return .middle
        case 2: return .end
        case let tag: throw SumiInternalError("invalid text anchor \(tag)")
        }
    }

    mutating func diagramTextRun() throws -> DiagramTextRun {
        DiagramTextRun(text: try string(), bold: try bool(), italic: try bool(), underline: try bool())
    }

    mutating func mathItem() throws -> MathItem {
        switch try u8() {
        case 0:
            return .glyph(
                x: try f32(), y: try f32(), size: try f32(), font: try mathFont(), char: try u32(),
                color: try optional { try $0.u32() }
            )
        case 1:
            return .line(
                x: try f32(), y: try f32(), width: try f32(), thickness: try f32(), dashed: try bool(),
                color: try optional { try $0.u32() }
            )
        case 2:
            return .rect(
                x: try f32(), y: try f32(), width: try f32(), height: try f32(),
                color: try optional { try $0.u32() }
            )
        case 3:
            return .path(
                x: try f32(), y: try f32(), fill: try bool(), commands: try list { try $0.mathPathCommand() },
                color: try optional { try $0.u32() }
            )
        case let tag: throw SumiInternalError("invalid math item \(tag)")
        }
    }

    mutating func mathFont() throws -> MathFont {
        let code = try u8()
        guard let font = MathFont(rawValue: code) else { throw SumiInternalError("invalid math font \(code)") }
        return font
    }

    mutating func mathPathCommand() throws -> MathPathCommand {
        switch try u8() {
        case 0: return .moveTo(x: try f32(), y: try f32())
        case 1: return .lineTo(x: try f32(), y: try f32())
        case 2:
            return .cubicTo(x1: try f32(), y1: try f32(), x2: try f32(), y2: try f32(), x: try f32(), y: try f32())
        case 3: return .quadTo(x1: try f32(), y1: try f32(), x: try f32(), y: try f32())
        case 4: return .close
        case let tag: throw SumiInternalError("invalid path command \(tag)")
        }
    }
}
