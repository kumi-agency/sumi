import Foundation
import SumiCore
import XCTest

final class SumiCoreTests: XCTestCase {
    private let theme = SumiTheme.default

    private func range(of needle: String, in text: NSAttributedString,
                       options: NSString.CompareOptions = []) -> NSRange {
        let range = (text.string as NSString).range(of: needle, options: options)
        XCTAssertNotEqual(range.location, NSNotFound, "\(needle) not found")
        return range
    }

    private func font(at location: Int, in text: NSAttributedString) -> PlatformFont {
        text.attribute(.font, at: location, effectiveRange: nil) as! PlatformFont
    }

    func testNestedSpansWithCJKAndEmoji() {
        let markdown = "中文 👩‍👩‍👧 **bold [link `code`](https://example.com/x)** and *it* ~~old~~"
        let block = parse(markdown: markdown, options: nil).blocks[0]
        let text = SumiAttributedText.make(block.text, font: theme.bodyFont, color: theme.textColor, theme: theme)
        XCTAssertEqual(text.string, block.text.raw)

        let bold = range(of: "bold", in: text)
        XCTAssertTrue(font(at: bold.location, in: text).sumiIsBold)
        XCTAssertNil(text.attribute(.link, at: bold.location, effectiveRange: nil))

        let link = range(of: "link", in: text)
        XCTAssertEqual(text.attribute(.link, at: link.location, effectiveRange: nil) as? URL,
                       URL(string: "https://example.com/x"))
        XCTAssertEqual(text.attribute(.sumiLink, at: link.location, effectiveRange: nil) as? String,
                       "https://example.com/x")
        XCTAssertTrue(font(at: link.location, in: text).sumiIsBold)

        let code = range(of: "code", in: text)
        XCTAssertTrue(font(at: code.location, in: text).sumiIsMonospaced)
        XCTAssertNotNil(text.attribute(.link, at: code.location, effectiveRange: nil))
        XCTAssertEqual(text.attribute(.sumiInlineCode, at: code.location, effectiveRange: nil) as? Bool, true)

        let italic = range(of: "it", in: text)
        XCTAssertTrue(font(at: italic.location, in: text).sumiIsItalic)
        XCTAssertFalse(font(at: italic.location, in: text).sumiIsBold)

        // Search from the end: "bold" also contains "old".
        let old = range(of: "old", in: text, options: .backwards)
        XCTAssertNotNil(text.attribute(.strikethroughStyle, at: old.location, effectiveRange: nil))

        // Text before the first span keeps the base font.
        XCTAssertFalse(font(at: 0, in: text).sumiIsBold)
    }

    func testBlockStoreMatchesParse() throws {
        let markdown = """
        # Title

        Intro with [a ref][r] and **bold**.

        - one
        - two

        > quote

        ```swift
        let x = 1
        ```

        [r]: https://example.com
        """
        let parser = StreamParser(options: nil)
        var store = SumiBlockStore()
        for character in markdown {
            XCTAssertTrue(store.apply(try parser.pushDelta(chunk: String(character))))
        }
        XCTAssertTrue(store.apply(try parser.finish()))
        XCTAssertEqual(store.blocks, parse(markdown: markdown, options: nil).blocks)
        XCTAssertEqual(store.frozenCount, store.blocks.count)
    }

    func testBlockStoreRejectsOutOfOrderPatches() throws {
        let parser = StreamParser(options: nil)
        let first = try parser.pushDelta(chunk: "one\n\ntwo")
        let second = try parser.pushDelta(chunk: "\n\nthree")
        var store = SumiBlockStore()
        XCTAssertTrue(store.apply(first))
        XCTAssertFalse(store.apply(first))
        XCTAssertTrue(store.apply(second))
    }

    func testRendererItems() {
        let markdown = """
        Para

        3. three
        4. four

        - [x] done
        - [ ] todo

        > quoted
        > - inside

        ---

        ```rust
        fn main() {}
        ```

        | a | b |
        |---|---|
        | 1 | 2 |
        """
        let blocks = parse(markdown: markdown, options: nil).blocks
        let items = SumiRenderer().items(for: blocks)
        let byText = Dictionary(items.map { ($0.text.string, $0) }, uniquingKeysWith: { a, _ in a })

        XCTAssertEqual(byText["Para"]?.indent, 0)
        XCTAssertEqual(byText["Para"]?.spacingBefore, 0)
        XCTAssertEqual(byText["three"]?.marker, "3.")
        XCTAssertEqual(byText["four"]?.marker, "4.")
        XCTAssertEqual(byText["three"]?.indent, 1)
        XCTAssertEqual(byText["done"]?.marker, "\u{2611}")
        XCTAssertEqual(byText["todo"]?.marker, "\u{2610}")
        XCTAssertEqual(byText["quoted"]?.quoteBars, [0])
        XCTAssertEqual(byText["inside"]?.quoteBars, [0])
        XCTAssertEqual(byText["inside"]?.indent, 2)
        XCTAssertEqual(byText["inside"]?.marker, "\u{2022}")
        XCTAssertTrue(items.contains { $0.kind == .rule })
        let code = items.first { $0.kind == .code(language: "rust") }
        XCTAssertEqual(code?.code, "fn main() {}")
        XCTAssertTrue(code?.text.length ?? 0 > 0)
        XCTAssertTrue(items.contains { $0.kind == .table })
        // Container blocks have no rows of their own.
        XCTAssertEqual(Set(items.map(\.id)).count, items.count)
    }

    func testRendererReusesUnchangedText() {
        let renderer = SumiRenderer()
        let blocks = parse(markdown: "one\n\ntwo", options: nil).blocks
        let first = renderer.items(for: blocks)
        let second = renderer.items(for: blocks)
        XCTAssertTrue(first[0].text === second[0].text)
        XCTAssertTrue(first[0].hasSameContent(as: second[0]))

        let changed = parse(markdown: "one\n\ntwo!", options: nil).blocks
        let third = renderer.items(for: changed)
        XCTAssertTrue(first[0].text === third[0].text)
        XCTAssertFalse(first[1].hasSameContent(as: third[1]))
    }

    func testStreamPublishesOnMainQueue() {
        let markdown = "# Streaming\n\nSome **bold** text.\n\n- a\n- b\n"
        let stream = SumiStream()
        let done = expectation(description: "finished")
        let cancellable = stream.$isFinished.sink { finished in
            if finished {
                XCTAssertTrue(Thread.isMainThread)
                done.fulfill()
            }
        }
        var index = markdown.startIndex
        while index < markdown.endIndex {
            let next = markdown.index(index, offsetBy: 3, limitedBy: markdown.endIndex) ?? markdown.endIndex
            stream.push(String(markdown[index..<next]))
            index = next
        }
        stream.finish()
        wait(for: [done], timeout: 10)
        cancellable.cancel()
        XCTAssertEqual(stream.blocks, parse(markdown: markdown, options: nil).blocks)
    }

    func testOptimisticInlineThroughBindings() throws {
        let parser = StreamParser(options: ParseOptions(softBreak: .space, optimisticInline: true))
        var store = SumiBlockStore()
        store.apply(try parser.pushDelta(chunk: "Some **bold"))
        XCTAssertEqual(store.blocks.last?.text.raw, "Some bold")
        store.apply(try parser.finish())
        XCTAssertEqual(store.blocks.last?.text.raw, "Some **bold")
    }
}
