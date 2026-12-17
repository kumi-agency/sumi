import Foundation
import SumiCore
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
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

    func testOpenCodeStreamsAsTextEdits() throws {
        let markdown = "Intro\n\n```rust\nfn main() {\n    let s = \"a\nb\"; // é 😀\n    /* long\n comment */\n}\n```\n\nAfter"
        let options = SumiStream.defaultOptions
        let parser = StreamParser(options: options)
        var store = SumiBlockStore()
        var edits = 0
        for character in markdown {
            let patch = try parser.pushDelta(chunk: String(character))
            if let edit = patch.textEdit {
                edits += 1
                XCTAssertTrue(patch.tail.isEmpty)
                // Only new text: the indentation of a line is sent with its
                // first character, since it could start the closing fence.
                XCTAssertLessThanOrEqual(edit.insert.count, 5)
            }
            XCTAssertTrue(store.apply(patch))
        }
        XCTAssertTrue(store.apply(try parser.finish()))
        XCTAssertGreaterThan(edits, 40)
        XCTAssertEqual(store.blocks, parse(markdown: markdown, options: options).blocks)
        let code = try XCTUnwrap(store.blocks.first { $0.codeTokens != nil })
        XCTAssertFalse(code.codeTokens?.isEmpty ?? true)
    }

    func testRendererUpdatesStreamingCodeInPlace() throws {
        let markdown = "```swift\nlet s = \"a\" // é 😀\nfunc f() {\n    /* multi\n line */ return 1\n}\n"
        let parser = StreamParser(options: SumiStream.defaultOptions)
        var store = SumiBlockStore()
        let renderer = SumiRenderer()
        for character in markdown {
            store.apply(try parser.pushDelta(chunk: String(character)))
            let streamed = renderer.items(for: store.blocks)
            let fresh = SumiRenderer().items(for: store.blocks)
            XCTAssertEqual(streamed.map(\.text), fresh.map(\.text))
        }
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

    func testTableColumnWidths() {
        // Natural widths when the table fits.
        XCTAssertEqual(SumiTable.columnWidths(natural: [40, 100], minimum: [30, 60], available: 300, maxColumn: 500), [40, 100])
        // Long columns wrap first.
        let shrunk = SumiTable.columnWidths(natural: [50, 400], minimum: [40, 100], available: 300, maxColumn: 1000)
        XCTAssertLessThanOrEqual(shrunk.reduce(0, +), 300)
        XCTAssertGreaterThanOrEqual(shrunk[0], 40)
        XCTAssertGreaterThanOrEqual(shrunk[1], 100)
        XCTAssertLessThan(50 - shrunk[0], 400 - shrunk[1])
        // Minimums when nothing fits: the table scrolls.
        XCTAssertEqual(SumiTable.columnWidths(natural: [200, 200, 200], minimum: [120, 150, 90], available: 300, maxColumn: 1000), [120, 150, 90])
        // Columns are capped, and a word longer than the cap is broken.
        XCTAssertEqual(SumiTable.columnWidths(natural: [900, 50], minimum: [80, 50], available: 2000, maxColumn: 300), [300, 50])
        XCTAssertEqual(SumiTable.columnWidths(natural: [900], minimum: [600], available: 2000, maxColumn: 300), [300])
    }

    func testTableLayoutAdaptsToWidth() throws {
        let long = String(repeating: "lorem ipsum ", count: 30)
        let markdown = """
        | Name | 数量 | Notes |
        |:-----|-----:|:-----:|
        | **bold** 👩‍👩‍👧 | 12 | \(long) |
        | [link](https://example.com) | 3 | |
        """
        let blocks = parse(markdown: markdown, options: nil).blocks
        let item = try XCTUnwrap(SumiRenderer().items(for: blocks).first)
        XCTAssertEqual(item.kind, .table)
        let table = try XCTUnwrap(item.table)
        XCTAssertEqual(table.columnCount, 3)
        XCTAssertEqual(table.rows.count, 3)
        XCTAssertEqual(table.alignments, [.left, .right, .center])
        XCTAssertTrue(font(at: 0, in: table.rows[0][0]).sumiIsBold)
        XCTAssertEqual(table.rows[2][0].attribute(.link, at: 0, effectiveRange: nil) as? URL,
                       URL(string: "https://example.com"))
        XCTAssertEqual(table.rows[2][2].length, 0)
        let style = table.rows[1][1].attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        XCTAssertEqual(style?.alignment, .right)

        let wide = table.layout(width: 2000)
        let narrow = table.layout(width: 320)
        XCTAssertLessThanOrEqual(narrow.size.width, 320)
        XCTAssertGreaterThan(narrow.rowHeights[1], wide.rowHeights[1])
        XCTAssertEqual(narrow.rowHeights.count, 3)
        // Every cell's text fits its frame.
        let measurer = SumiTextMeasurer()
        for (r, row) in table.rows.enumerated() {
            for (c, cell) in row.enumerated() {
                let frame = narrow.textFrame(row: r, column: c)
                XCTAssertLessThanOrEqual(measurer.size(of: cell, width: frame.width).height, frame.height + 0.5)
            }
        }
    }

    func testWideTableScrolls() throws {
        let header = (1...10).map { "HeaderNumber\($0)" }
        let markdown = "| " + header.joined(separator: " | ") + " |\n|" + String(repeating: "---|", count: 10) + "\n"
        let item = try XCTUnwrap(SumiRenderer().items(for: parse(markdown: markdown, options: nil).blocks).first)
        let layout = try XCTUnwrap(item.table).layout(width: 300)
        XCTAssertGreaterThan(layout.size.width, 300)
        XCTAssertEqual(layout.rowHeights.count, 1)
    }

    func testTaskItemsAndSetTaskChecked() throws {
        let markdown = "- [ ] a\n- [x] b\n  - [ ] c\n- plain\n"
        let items = SumiRenderer().items(for: parse(markdown: markdown, options: nil).blocks)
        let tasks = items.compactMap(\.task)
        XCTAssertEqual(tasks.map(\.index), [0, 1, 0])
        XCTAssertEqual(tasks.map(\.checked), [false, true, false])
        XCTAssertNil(items.last?.task)
        XCTAssertEqual(
            setTaskChecked(markdown: markdown, blockId: tasks[2].itemId, checked: true),
            "- [ ] a\n- [x] b\n  - [x] c\n- plain\n"
        )
        XCTAssertNil(setTaskChecked(markdown: markdown, blockId: try XCTUnwrap(items.last).id, checked: true))
    }

    func testBlockImagesNeedALoader() {
        let markdown = "![cat](cat.png)\n\n[![logo](logo.png \"Logo\")](https://example.com)\n\ntext ![i](i.png) more\n"
        let blocks = parse(markdown: markdown, options: nil).blocks
        XCTAssertEqual(SumiImage.block(blocks[0]), SumiImage(url: "cat.png", alt: "cat", title: "", link: nil))
        XCTAssertEqual(
            SumiImage.block(blocks[1]),
            SumiImage(url: "logo.png", alt: "logo", title: "Logo", link: "https://example.com")
        )
        XCTAssertNil(SumiImage.block(blocks[2]))
        XCTAssertTrue(SumiRenderer().items(for: blocks).allSatisfy { $0.kind == .text })

        let renderer = SumiRenderer(images: SumiImageStore(loader: { _ in nil }))
        let kinds = renderer.items(for: blocks).map(\.kind)
        XCTAssertEqual(kinds.count, 3)
        XCTAssertEqual(kinds[2], .text)
        if case .image(let image) = kinds[1] {
            XCTAssertEqual(image.link, "https://example.com")
        } else {
            XCTFail("expected an image row, got \(kinds[1])")
        }
    }

    @MainActor
    func testLoadedInlineImageReplacesItsAltText() async throws {
        let loaded = expectation(description: "image loaded")
        let store = SumiImageStore(loader: { _ in Self.makeImage() })
        store.onLoad = { url in
            XCTAssertEqual(url, "https://example.com/i.png")
            loaded.fulfill()
        }
        let renderer = SumiRenderer(images: store)
        let blocks = parse(markdown: "an ![icon](https://example.com/i.png) inline", options: nil).blocks
        let before = try XCTUnwrap(renderer.items(for: blocks).first).text
        XCTAssertEqual(before.string, "an icon inline")
        let alt = range(of: "icon", in: before)
        XCTAssertEqual(before.attribute(.sumiImage, at: alt.location, effectiveRange: nil) as? String,
                       "https://example.com/i.png")

        await fulfillment(of: [loaded], timeout: 10)
        renderer.invalidateImage("https://example.com/i.png")
        let after = try XCTUnwrap(renderer.items(for: blocks).first).text
        XCTAssertEqual(after.string, "an \u{FFFC} inline")
        let attachment = after.attribute(.attachment, at: 3, effectiveRange: nil) as? NSTextAttachment
        XCTAssertNotNil(attachment?.image)
        // One line high, keeping the image's aspect ratio.
        let height = try XCTUnwrap(attachment?.bounds.height)
        XCTAssertGreaterThan(height, 0)
        XCTAssertEqual(attachment?.bounds.width ?? 0, 2 * height, accuracy: 1)
    }

    func testCodeBlocksAreHighlighted() throws {
        let blocks = parse(markdown: "```swift\nlet x = \"s\" // c\n```", options: nil).blocks
        let text = try XCTUnwrap(SumiRenderer().items(for: blocks).first).text
        let colors = try XCTUnwrap(theme.syntaxColors)
        func color(of needle: String) -> PlatformColor? {
            text.attribute(.foregroundColor, at: range(of: needle, in: text).location, effectiveRange: nil)
                as? PlatformColor
        }
        XCTAssertEqual(color(of: "let"), colors.keyword)
        XCTAssertEqual(color(of: "\"s\""), colors.string)
        XCTAssertEqual(color(of: "// c"), colors.comment)
        XCTAssertEqual(color(of: "x"), theme.textColor)

        var plain = theme
        plain.syntaxColors = nil
        let plainText = try XCTUnwrap(SumiRenderer(theme: plain).items(for: blocks).first).text
        XCTAssertEqual(plainText.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? PlatformColor,
                       theme.textColor)
    }

    func testThemePresets() throws {
        XCTAssertEqual(SumiTheme.highContrast, SumiTheme.highContrast)
        XCTAssertNotEqual(SumiTheme.light, SumiTheme.dark)
        XCTAssertNotEqual(SumiTheme.light.textColor, SumiTheme.highContrast.textColor)
        XCTAssertEqual(SumiTheme.dark.syntaxColors, .dark)
        // Presets keep the default fonts, so Dynamic Type scales them alike.
        XCTAssertEqual(SumiTheme.light.bodyFont, SumiTheme.default.bodyFont)

        // Presets are drawn as other themes are.
        let blocks = parse(markdown: "```rust\nfn main() {}\n```", options: nil).blocks
        let text = try XCTUnwrap(SumiRenderer(theme: .dark).items(for: blocks).first).text
        XCTAssertEqual(text.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? PlatformColor,
                       SumiSyntaxColors.dark.keyword)
    }

    private static func makeImage() -> PlatformImage {
        let size = CGSize(width: 20, height: 10)
        #if canImport(UIKit)
        return UIGraphicsImageRenderer(size: size).image { _ in }
        #else
        return NSImage(size: size)
        #endif
    }
}
