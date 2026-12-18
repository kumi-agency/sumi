import Foundation
@testable import SumiReaderKit
import XCTest

final class PreviewTextTests: XCTestCase {
    func testSmallFileIsShownWhole() {
        let preview = PreviewText.make(from: Data("# Title\n\nText".utf8), byteLimit: 100)
        XCTAssertEqual(preview, PreviewText(markdown: "# Title\n\nText", isTruncated: false))
    }

    func testFileOfExactlyTheLimitIsShownWhole() {
        let text = String(repeating: "a", count: 64)
        let preview = PreviewText.make(from: Data(text.utf8), byteLimit: 64)
        XCTAssertFalse(preview.isTruncated)
        XCTAssertEqual(preview.markdown, text)
    }

    func testLargeFileIsCutAtTheLastParagraph() {
        let paragraphs = (1...50).map { "Paragraph \($0) has a few words in it." }
        let text = paragraphs.joined(separator: "\n\n")
        let preview = PreviewText.make(from: Data(text.utf8), byteLimit: 1000, fileSize: text.utf8.count)
        XCTAssertTrue(preview.isTruncated)
        let body = try! XCTUnwrap(preview.markdown.components(separatedBy: "\n---\n").first)
        XCTAssertTrue(body.hasPrefix("Paragraph 1 has"))
        XCTAssertLessThanOrEqual(body.utf8.count, 1000)
        // Every paragraph kept is whole.
        for paragraph in body.split(separator: "\n", omittingEmptySubsequences: true) {
            XCTAssertTrue(paragraphs.contains(String(paragraph)), "cut paragraph: \(paragraph)")
        }
        XCTAssertTrue(preview.markdown.contains("This preview shows the first"))
        XCTAssertTrue(preview.markdown.hasSuffix("read all of it.*\n"))
    }

    func testNoticeIsAfterARuleOnItsOwn() {
        let text = String(repeating: "word ", count: 400)
        let preview = PreviewText.make(from: Data(text.utf8), byteLimit: 100)
        // A blank line before the rule, so that it is not read as a
        // setext heading underline.
        XCTAssertTrue(preview.markdown.contains("\n\n---\n\n*This preview"))
    }

    func testCutInsideACodeBlockClosesIt() {
        let code = (1...200).map { "let value\($0) = \($0)" }.joined(separator: "\n")
        let text = "# Code\n\n~~~~swift\n" + code + "\n~~~~\n"
        let preview = PreviewText.make(from: Data(text.utf8), byteLimit: 500)
        let body = try! XCTUnwrap(preview.markdown.components(separatedBy: "\n---\n").first)
        XCTAssertTrue(body.hasPrefix("# Code\n\n~~~~swift\nlet value1 = 1\n"))
        XCTAssertTrue(body.hasSuffix("\n~~~~\n"))
        XCTAssertFalse(body.contains("let value200"))
    }

    func testBlankLinesInsideACodeBlockAreNotBoundaries() {
        let code = (1...100).map { "line \($0)\n" }.joined(separator: "\n")
        let text = "Intro\n\n```\n" + code + "```\n"
        let cut = PreviewText.cut(String(text.prefix(400)))
        XCTAssertTrue(cut.hasPrefix("Intro\n\n```\nline 1\n"))
        XCTAssertTrue(cut.hasSuffix("```\n"))
    }

    func testCutDropsThePartialLastLine() {
        XCTAssertEqual(PreviewText.cut("one\ntwo\nthr"), "one\ntwo\n")
        XCTAssertEqual(PreviewText.cut("no line break"), "no line break")
    }

    func testFences() {
        XCTAssertNotNil(PreviewText.Fence(opening: "```swift"))
        XCTAssertNotNil(PreviewText.Fence(opening: "   ~~~"))
        XCTAssertNil(PreviewText.Fence(opening: "    ```"), "indented code, not a fence")
        XCTAssertNil(PreviewText.Fence(opening: "``"))
        XCTAssertNil(PreviewText.Fence(opening: "``` a`b"))
        let fence = try! XCTUnwrap(PreviewText.Fence(opening: "````"))
        XCTAssertFalse(PreviewText.Fence.closes(fence, "```"))
        XCTAssertTrue(PreviewText.Fence.closes(fence, "`````  "))
        XCTAssertFalse(PreviewText.Fence.closes(fence, "```` swift"))
        XCTAssertFalse(PreviewText.Fence.closes(fence, "~~~~"))
    }

    func testUTF8CharactersAreNotSplit() {
        // Three bytes per character: most limits fall inside one.
        let line = String(repeating: "墨", count: 20)
        let text = Array(repeating: line, count: 20).joined(separator: "\n\n")
        for limit in 300...305 {
            let preview = PreviewText.make(from: Data(text.utf8), byteLimit: limit)
            XCTAssertTrue(preview.isTruncated)
            XCTAssertTrue(preview.markdown.hasPrefix(line + "\n"), "limit \(limit)")
            XCTAssertFalse(preview.markdown.contains("\u{FFFD}"), "limit \(limit)")
        }
    }

    func testWholeCharactersKeepsCompleteUTF8() {
        let data = Data("a墨🎉".utf8)
        XCTAssertEqual(PreviewText.wholeCharacters(data), data)
        XCTAssertEqual(PreviewText.wholeCharacters(data.prefix(3)), Data("a".utf8))
        XCTAssertEqual(PreviewText.wholeCharacters(data.prefix(4)), Data("a墨".utf8))
        XCTAssertEqual(PreviewText.wholeCharacters(data.prefix(7)), Data("a墨".utf8))
    }

    func testUTF16IsCutOnWholeCharacters() throws {
        let line = "墨 🎉 text"
        let text = Array(repeating: line, count: 40).joined(separator: "\n\n")
        let data = Data([0xFF, 0xFE]) + (try XCTUnwrap(text.data(using: .utf16LittleEndian)))
        for limit in 201...206 {
            let preview = PreviewText.make(from: data, byteLimit: limit)
            XCTAssertTrue(preview.markdown.hasPrefix(line + "\n"), "limit \(limit): \(preview.markdown.prefix(20))")
        }
    }

    func testReadsOnlyTheStartOfTheFile() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("PreviewTextTests-\(UUID().uuidString).md")
        defer { try? FileManager.default.removeItem(at: url) }
        let text = (1...2000).map { "Paragraph \($0)." }.joined(separator: "\n\n")
        try Data(text.utf8).write(to: url)

        let preview = try PreviewText.read(from: url, byteLimit: 4096)
        XCTAssertTrue(preview.isTruncated)
        XCTAssertTrue(preview.markdown.hasPrefix("Paragraph 1.\n\nParagraph 2."))
        XCTAssertFalse(preview.markdown.contains("Paragraph 2000."))
        let size = ByteCountFormatter.string(fromByteCount: Int64(text.utf8.count), countStyle: .file)
        XCTAssertTrue(preview.markdown.contains("of \(size)."), preview.markdown.suffix(120).description)

        let whole = try PreviewText.read(from: url, byteLimit: text.utf8.count)
        XCTAssertEqual(whole, PreviewText(markdown: text, isTruncated: false))
    }
}
