import Foundation
import XCTest

@testable import SumiFFI

/// Tests of the hand-written Swift bindings over the C interface.
final class SumiFFITests: XCTestCase {
    private let highlighted = ParseOptions(softBreak: .space, optimisticInline: true, highlightCode: true)

    func testFormatVersionsMatch() {
        XCTAssertTrue(formatVersionMatches)
    }

    func testPublicDefaults() {
        let options = ParseOptions(softBreak: .newline)
        XCTAssertFalse(options.optimisticInline)
        XCTAssertFalse(options.highlightCode)
        let block = Block(id: 1, depth: 0, parentId: nil, kind: .paragraph, text: StyledText(raw: "", spans: []))
        XCTAssertNil(block.codeTokens)
        XCTAssertEqual(parse(markdown: "*a*"), parse(markdown: "*a*", options: nil))
        XCTAssertEqual(SumiError.AlreadyFinished.errorDescription, String(reflecting: SumiError.AlreadyFinished))
    }

    func testParse() throws {
        let markdown = "# Title 👩‍💻\n\n名 **bold** [link](https://example.com \"T\")\nnext\n\n- [ ] task\n"
        let document = parse(markdown: markdown, options: ParseOptions(softBreak: .newline))
        XCTAssertEqual(document.toc, [TocEntry(level: 1, text: "Title 👩‍💻", blockId: document.blocks[0].id)])
        XCTAssertEqual(document.blocks[0].kind, .heading(level: 1))
        let paragraph = document.blocks[1]
        XCTAssertEqual(paragraph.text.raw, "名 bold link\nnext")
        XCTAssertEqual(
            paragraph.text.spans,
            [
                TextSpan(utf16Start: 2, utf16End: 6, style: .strong),
                TextSpan(utf16Start: 7, utf16End: 11, style: .link(url: "https://example.com", title: "T")),
            ]
        )
        XCTAssertEqual(parse(markdown: "").blocks, [])
        XCTAssertEqual(parse(markdown: "").toc, [])
    }

    func testMath() throws {
        let markdown = "Area $\\pi r^2$, costs $5\n\n$$\n\\frac{a}{b}\n$$\n"
        XCTAssertEqual(parse(markdown: markdown).blocks.count, 2)
        XCTAssertEqual(parse(markdown: markdown).blocks[0].text.raw, "Area $\\pi r^2$, costs $5")
        let document = parse(markdown: markdown, options: ParseOptions(softBreak: .space, math: true))
        XCTAssertEqual(document.blocks[0].text.raw, "Area \u{FFFC}, costs $5")
        XCTAssertEqual(
            document.blocks[0].text.spans,
            [TextSpan(utf16Start: 5, utf16End: 6, style: .math(latex: "\\pi r^2", display: false))]
        )
        XCTAssertEqual(document.blocks[1].kind, .math)
        XCTAssertEqual(document.blocks[1].text.raw, "\\frac{a}{b}")

        let layout = try mathLayout(latex: "\\frac{a}{b}", display: true)
        XCTAssertGreaterThan(layout.width, 0)
        XCTAssertGreaterThan(layout.depth, 0)
        XCTAssertTrue(layout.items.contains { if case .line = $0 { return true } else { return false } })
        XCTAssertTrue(layout.items.contains { if case .glyph(_, _, _, .mathItalic, 97, nil) = $0 { return true } else { return false } })
        XCTAssertThrowsError(try mathLayout(latex: "\\frac{a}{", display: false)) { error in
            XCTAssertTrue(error is MathError)
        }
        XCTAssertEqual(MathFont.allCases.filter { $0.name != nil }.count, 19)
    }

    func testDiagrams() throws {
        let markdown = "```mermaid\nflowchart LR\n  A[开始] --> B{OK?}\n```\n"
        XCTAssertEqual(parse(markdown: markdown).blocks[0].kind, .codeBlock(language: "mermaid", fenced: true))
        let block = parse(markdown: markdown, options: ParseOptions(softBreak: .space, diagrams: true)).blocks[0]
        XCTAssertEqual(block.kind, .diagram)
        XCTAssertEqual(block.text.raw, "flowchart LR\n  A[开始] --> B{OK?}")

        let palette = DiagramPalette(
            text: 0xFFFF_FFFF, secondaryText: 0xAAAA_AAFF, background: 0x1010_10FF, accent: 0x66AA_FFFF, line: 0x8080_80FF)
        let layout = try diagramLayout(source: block.text.raw, palette: palette)
        XCTAssertEqual(layout.kind, "Flowchart")
        XCTAssertEqual(layout.background, palette.background)
        XCTAssertGreaterThan(layout.width, layout.height)
        XCTAssertTrue(layout.items.contains { if case .text(let text) = $0 { return text.text == "开始" } else { return false } })
        XCTAssertThrowsError(try diagramLayout(source: "nope", palette: palette)) { error in
            XCTAssertTrue(error is DiagramError)
        }
    }

    func testBridgedStrings() {
        // An NSString is not stored as UTF-8, so it is converted first.
        let markdown = NSString(string: "## 見出し 👋\n\n~~x~~") as String
        let document = parse(markdown: markdown)
        XCTAssertEqual(document.toc.first?.text, "見出し 👋")
        XCTAssertEqual(document.blocks.last?.text.spans.first?.style, .strikethrough)
    }

    func testSetTaskChecked() throws {
        let markdown = "- [ ] 买菜\n- plain\n"
        let blocks = parse(markdown: markdown).blocks
        let task = try XCTUnwrap(blocks.first { $0.kind == .listItem(task: false) })
        XCTAssertEqual(setTaskChecked(markdown: markdown, blockId: task.id, checked: true), "- [x] 买菜\n- plain\n")
        let plain = try XCTUnwrap(blocks.first { $0.kind == .listItem(task: nil) })
        XCTAssertNil(setTaskChecked(markdown: markdown, blockId: plain.id, checked: true))
    }

    func testHighlight() {
        XCTAssertEqual(
            highlightCode(code: "let 名 = \"👋\";", language: "rust"),
            [
                CodeToken(kind: .keyword, utf16Start: 0, utf16End: 3),
                CodeToken(kind: .string, utf16Start: 8, utf16End: 12),
            ]
        )
        XCTAssertEqual(highlightCode(code: "x", language: "no-such-language"), [])
        XCTAssertEqual(highlightCode(code: "", language: ""), [])
        XCTAssertTrue(highlightLanguages().contains("swift"))
    }

    func testStreamEndsWithTheParsedDocument() throws {
        var markdown = "Intro *text* 👋 with [a][r]\n\n```rust\n"
        for i in 0..<40 {
            markdown += "let v\(i) = \"名\(i)\"; // ok\n"
        }
        markdown += "```\n\n| a | b |\n|---|--:|\n| 1 | 2 |\n\n[r]: /x\n"
        let expected = parse(markdown: markdown, options: highlighted)
        let characters = Array(markdown)
        for size in [1, 3, 40, 10_000] {
            let parser = StreamParser(options: highlighted)
            var edits = 0
            var seq: UInt64 = 0
            for start in stride(from: 0, to: characters.count, by: size) {
                let chunk = String(characters[start..<min(start + size, characters.count)])
                let patch = try parser.pushDelta(chunk: chunk)
                XCTAssertGreaterThan(patch.seq, seq)
                seq = patch.seq
                if patch.textEdit != nil { edits += 1 }
            }
            _ = try parser.finish()
            XCTAssertEqual(parser.document(), expected, "chunk size \(size)")
            if size < 100 { XCTAssertGreaterThan(edits, 0) }
        }
    }

    func testAlreadyFinished() throws {
        let parser = StreamParser()
        _ = try parser.pushDelta(chunk: "text")
        _ = try parser.finish()
        XCTAssertThrowsError(try parser.pushDelta(chunk: "more")) { error in
            XCTAssertEqual(error as? SumiError, .AlreadyFinished)
        }
        XCTAssertThrowsError(try parser.finish()) { error in
            XCTAssertEqual(error as? SumiError, .AlreadyFinished)
        }
        XCTAssertEqual(parser.document().blocks.first?.text.raw, "text")
    }

    func testConcurrentUse() throws {
        let markdown = "# Head\n\nSome `code` and **bold**.\n\n```swift\nlet x = 1\n```\n"
        let expected = parse(markdown: markdown, options: highlighted)
        let shared = StreamParser(options: highlighted)
        let failures = NSLock()
        var failed: [String] = []
        DispatchQueue.concurrentPerform(iterations: 16) { i in
            do {
                if i.isMultiple(of: 2) {
                    // A parser per thread gives the same result as parse().
                    let parser = StreamParser(options: highlighted)
                    for character in markdown { _ = try parser.pushDelta(chunk: String(character)) }
                    _ = try parser.finish()
                    if parser.document() != expected { throw SumiInternalError("thread \(i) differs") }
                } else {
                    // One parser shared by several threads.
                    for j in 0..<200 {
                        _ = try shared.pushDelta(chunk: "t\(i) \(j) *x* ")
                        if j.isMultiple(of: 50) { _ = shared.document() }
                    }
                }
            } catch {
                failures.lock()
                failed.append("\(error)")
                failures.unlock()
            }
        }
        XCTAssertEqual(failed, [])
        _ = try shared.finish()
    }

    func testParsersAreReleased() throws {
        weak var released: StreamParser?
        do {
            let parser = StreamParser()
            released = parser
            _ = try parser.pushDelta(chunk: "x")
        }
        XCTAssertNil(released)
        // Many parsers created and freed in turn.
        for _ in 0..<2_000 {
            _ = try StreamParser(options: highlighted).pushDelta(chunk: "```rust\nfn f() {}\n")
        }
    }

    // MARK: Golden files

    /// crates/sumi-ffi/tests/golden, from this file's path in the repository.
    private var goldenDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()  // SumiFFITests
            .deletingLastPathComponent()  // Tests
            .deletingLastPathComponent()  // apple
            .deletingLastPathComponent()  // repository
            .appendingPathComponent("crates/sumi-ffi/tests/golden")
    }

    /// The responses in a golden `.bin` file, each preceded by its length.
    private func responses(_ name: String) throws -> [Data] {
        let data = try Data(contentsOf: goldenDirectory.appendingPathComponent("\(name).bin"))
        var out: [Data] = []
        var position = data.startIndex
        while position < data.endIndex {
            let length = data[position..<position + 4].enumerated().reduce(0) { $0 | Int($1.element) << (8 * $1.offset) }
            position += 4
            out.append(data[position..<position + length])
            position += length
        }
        return out
    }

    private func decode<T>(_ data: Data, _ read: (inout FlatDecoder) throws -> T) throws -> T {
        try Data(data).withUnsafeBytes { try FlatDecoder.decode($0, read) }
    }

    /// Decodes a golden file and compares it with its `.txt` file, which
    /// holds the Kotlin bindings' `toString()` of each response.
    private func checkGolden(_ name: String, _ read: (Int, Data) throws -> any Kt) throws {
        let text = try responses(name).enumerated().map { i, data -> String in
            do {
                return try read(i, data).kt + "\n"
            } catch let error as SumiError {
                return "\(error)\n"
            } catch let error as SumiInternalError {
                return "InternalException: \(error.message)\n"
            }
        }.joined()
        let expected = try String(contentsOf: goldenDirectory.appendingPathComponent("\(name).txt"), encoding: .utf8)
        if text != expected {
            let got = text.split(separator: "\n", omittingEmptySubsequences: false)
            let want = expected.split(separator: "\n", omittingEmptySubsequences: false)
            let line = (0..<max(got.count, want.count)).first { i in
                i >= got.count || i >= want.count || got[i] != want[i]
            } ?? 0
            let gotLine = line < got.count ? String(got[line]) : "(end)"
            let wantLine = line < want.count ? String(want[line]) : "(end)"
            XCTFail("\(name).bin decodes differently from \(name).txt at line \(line + 1):\n\(gotLine)\nexpected:\n\(wantLine)")
        }
    }

    func testGoldenFiles() throws {
        try checkGolden("document") { _, data in try decode(data) { try $0.document() } }
        try checkGolden("stream") { _, data in try decode(data) { try $0.streamPatch() } }
        try checkGolden("other") { i, data in
            switch i {
            case 0: return try decode(data) { try $0.codeTokens() }
            case 1: return try decode(data) { try $0.strings() }
            case 6, 7: return try decode(data) { try $0.mathResult() }
            case 8, 9: return try decode(data) { try $0.diagramResult() }
            default: return try decode(data) { try $0.optional { try $0.string() } }
            }
        }
    }

    func testDamagedResponsesFailCleanly() throws {
        let good = try XCTUnwrap(responses("document").first)
        var wrongVersion = Data(good)
        wrongVersion[wrongVersion.startIndex] = 99
        var badTag = Data(good)
        // The first block's kind tag: version, status, block count, id,
        // depth, no parent.
        badTag[badTag.startIndex + 2 + 4 + 8 + 1 + 1] = 200
        let damaged: [(Data, String)] = [
            (Data(good.dropLast()), "truncated"),
            (wrongVersion, "wrong version"),
            (Data(good) + Data([0]), "trailing bytes"),
            (badTag, "unknown tag"),
            (Data(), "empty"),
            (Data([FlatDecoder.formatVersion, 0, 0xff, 0xff, 0xff, 0x7f]), "huge count"),
        ]
        for (data, why) in damaged {
            XCTAssertThrowsError(try decode(data) { try $0.document() }, why) { error in
                XCTAssertTrue(error is SumiInternalError, "\(why): \(error)")
            }
        }
    }
}

// MARK: Kotlin's toString(), as in the golden files

protocol Kt {
    var kt: String { get }
}

private func record(_ name: String, _ fields: KeyValuePairs<String, any Kt>) -> String {
    name + "(" + fields.map { "\($0.key)=\($0.value.kt)" }.joined(separator: ", ") + ")"
}

extension UInt8: Kt { var kt: String { String(self) } }
extension UInt32: Kt { var kt: String { String(self) } }
extension UInt64: Kt { var kt: String { String(self) } }
extension Bool: Kt { var kt: String { String(self) } }
// "2.0", "0.0625": the same as Kotlin for the values in the golden files.
extension Float: Kt { var kt: String { String(self) } }
extension String: Kt { var kt: String { self } }

extension Optional: Kt where Wrapped: Kt {
    var kt: String { map(\.kt) ?? "null" }
}

extension Array: Kt where Element: Kt {
    var kt: String { "[" + map(\.kt).joined(separator: ", ") + "]" }
}

extension Document: Kt {
    var kt: String { record("Document", ["blocks": blocks, "toc": toc]) }
}

extension Block: Kt {
    var kt: String {
        record(
            "Block",
            [
                "id": id, "depth": depth, "parentId": parentId, "kind": kind, "text": text,
                "codeTokens": codeTokens,
            ]
        )
    }
}

extension BlockKind: Kt {
    var kt: String {
        switch self {
        case .paragraph: return "Paragraph"
        case let .heading(level): return record("Heading", ["level": level])
        case .blockQuote: return "BlockQuote"
        case let .listBlock(ordered, start, tight):
            return record("ListBlock", ["ordered": ordered, "start": start, "tight": tight])
        case let .listItem(task): return record("ListItem", ["task": task])
        case let .codeBlock(language, fenced): return record("CodeBlock", ["language": language, "fenced": fenced])
        case .htmlBlock: return "HtmlBlock"
        case .thematicBreak: return "ThematicBreak"
        case .math: return "Math"
        case .diagram: return "Diagram"
        case let .table(alignments, header, rows):
            return record("Table", ["alignments": alignments, "header": header, "rows": rows])
        }
    }
}

extension Alignment: Kt {
    var kt: String {
        switch self {
        case .none: return "NONE"
        case .left: return "LEFT"
        case .center: return "CENTER"
        case .right: return "RIGHT"
        }
    }
}

extension TableRow: Kt {
    var kt: String { record("TableRow", ["cells": cells]) }
}

extension StyledText: Kt {
    var kt: String { record("StyledText", ["raw": raw, "spans": spans]) }
}

extension TextSpan: Kt {
    var kt: String { record("TextSpan", ["utf16Start": utf16Start, "utf16End": utf16End, "style": style]) }
}

extension SpanStyle: Kt {
    var kt: String {
        switch self {
        case .emphasis: return "Emphasis"
        case .strong: return "Strong"
        case .strikethrough: return "Strikethrough"
        case .code: return "Code"
        case let .link(url, title): return record("Link", ["url": url, "title": title])
        case let .image(url, title): return record("Image", ["url": url, "title": title])
        case .html: return "Html"
        case let .math(latex, display): return record("Math", ["latex": latex, "display": display])
        }
    }
}

extension CodeToken: Kt {
    var kt: String { record("CodeToken", ["kind": kind, "utf16Start": utf16Start, "utf16End": utf16End]) }
}

extension CodeTokenKind: Kt {
    var kt: String { "\(self)".uppercased() }
}

extension TocEntry: Kt {
    var kt: String { record("TocEntry", ["level": level, "text": text, "blockId": blockId]) }
}

extension StreamPatch: Kt {
    var kt: String {
        record(
            "StreamPatch",
            [
                "seq": seq, "unchangedPrefixLen": unchangedPrefixLen, "textEdit": textEdit, "tail": tail,
                "frozenLen": frozenLen, "revised": revised,
            ]
        )
    }
}

extension TextEdit: Kt {
    var kt: String {
        record(
            "TextEdit",
            ["blockId": blockId, "removeUtf16": removeUtf16, "insert": insert, "spans": spans, "tokens": tokens]
        )
    }
}

extension TokenEdit: Kt {
    var kt: String { record("TokenEdit", ["fromUtf16": fromUtf16, "tokens": tokens]) }
}

extension Result: Kt where Success: Kt, Failure: Kt {
    var kt: String {
        switch self {
        case let .success(layout): return layout.kt
        case let .failure(error): return error.kt
        }
    }
}

extension MathError: Kt {
    var kt: String { record("MathError", ["message": message]) }
}

extension DiagramError: Kt {
    var kt: String { record("DiagramError", ["message": message]) }
}

extension DiagramLayout: Kt {
    var kt: String {
        record(
            "DiagramLayout",
            [
                "kind": kind, "label": label, "width": width, "height": height, "background": background,
                "items": items,
            ]
        )
    }
}

extension DiagramItem: Kt {
    var kt: String {
        switch self {
        case let .path(commands, fill, stroke):
            return record("Path", ["commands": commands, "fill": fill, "stroke": stroke])
        case let .text(text):
            return record(
                "Text",
                [
                    "x": text.x, "y": text.y, "size": text.size, "anchor": text.anchor, "angle": text.angle,
                    "color": text.color, "maxWidth": text.maxWidth, "runs": text.runs,
                ]
            )
        }
    }
}

extension TextAnchor: Kt {
    var kt: String { "\(self)".uppercased() }
}

extension DiagramTextRun: Kt {
    var kt: String {
        record("DiagramTextRun", ["text": text, "bold": bold, "italic": italic, "underline": underline])
    }
}

extension DiagramStroke: Kt {
    var kt: String { record("DiagramStroke", ["color": color, "width": width, "dash": dash, "round": round]) }
}

extension MathLayout: Kt {
    var kt: String { record("MathLayout", ["width": width, "height": height, "depth": depth, "items": items]) }
}

extension MathFont: Kt {
    var kt: String {
        // SCREAMING_SNAKE_CASE, as the Kotlin enum.
        "\(self)".reduce(into: "") { out, c in
            if c.isUppercase { out += "_" }
            out += c.uppercased()
        }
    }
}

extension MathItem: Kt {
    var kt: String {
        switch self {
        case let .glyph(x, y, size, font, char, color):
            return record("Glyph", ["x": x, "y": y, "size": size, "font": font, "char": char, "color": color])
        case let .line(x, y, width, thickness, dashed, color):
            return record(
                "Line", ["x": x, "y": y, "width": width, "thickness": thickness, "dashed": dashed, "color": color]
            )
        case let .rect(x, y, width, height, color):
            return record("Rect", ["x": x, "y": y, "width": width, "height": height, "color": color])
        case let .path(x, y, fill, commands, color):
            return record("Path", ["x": x, "y": y, "fill": fill, "commands": commands, "color": color])
        }
    }
}

extension MathPathCommand: Kt {
    var kt: String {
        switch self {
        case let .moveTo(x, y): return record("MoveTo", ["x": x, "y": y])
        case let .lineTo(x, y): return record("LineTo", ["x": x, "y": y])
        case let .cubicTo(x1, y1, x2, y2, x, y):
            return record("CubicTo", ["x1": x1, "y1": y1, "x2": x2, "y2": y2, "x": x, "y": y])
        case let .quadTo(x1, y1, x, y): return record("QuadTo", ["x1": x1, "y1": y1, "x": x, "y": y])
        case .close: return "Close"
        }
    }
}
