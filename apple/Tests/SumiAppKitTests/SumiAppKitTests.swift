#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
import SumiAppKit
import SumiCore
import XCTest

final class SumiAppKitTests: XCTestCase {
    private func makeView() -> SumiDocumentView {
        let view = SumiDocumentView(frame: NSRect(x: 0, y: 0, width: 480, height: 640))
        view.layoutSubtreeIfNeeded()
        return view
    }

    func testRowsFollowStreamingUpdates() throws {
        let markdown = """
        # Heading

        A paragraph with a [link](https://example.com) and `code`.

        - one
        - two

        ```swift
        let value = 1
        ```

        ---
        """
        let view = makeView()
        let options = SumiStream.defaultOptions
        let parser = StreamParser(options: options)
        var store = SumiBlockStore()
        func apply(_ patch: StreamPatch) {
            XCTAssertTrue(store.apply(patch))
            view.setBlocks(store.blocks)
            XCTAssertEqual(view.tableView.numberOfRows, view.items.count)
        }
        var index = markdown.startIndex
        while index < markdown.endIndex {
            let next = markdown.index(index, offsetBy: 5, limitedBy: markdown.endIndex) ?? markdown.endIndex
            apply(try parser.pushDelta(chunk: String(markdown[index..<next])))
            index = next
        }
        apply(try parser.finish())

        let expected = parse(markdown: markdown, options: options).blocks
        XCTAssertEqual(view.blocks, expected)
        view.layoutSubtreeIfNeeded()
        for row in 0..<view.tableView.numberOfRows {
            XCTAssertNotNil(view.tableView.view(atColumn: 0, row: row, makeIfNecessary: true))
            XCTAssertGreaterThan(view.tableView.rect(ofRow: row).height, 0)
        }
    }

    func testLongParagraphGetsTallerWhenNarrow() {
        let view = makeView()
        view.setMarkdown(String(repeating: "word ", count: 200))
        view.layoutSubtreeIfNeeded()
        let wide = view.tableView.rect(ofRow: 0).height
        view.setFrameSize(NSSize(width: 240, height: 640))
        view.layoutSubtreeIfNeeded()
        let narrow = view.tableView.rect(ofRow: 0).height
        XCTAssertGreaterThan(narrow, wide)
    }

    func testReadableWidthWidensTheMarginsOfAWideView() {
        let view = makeView()
        view.setMarkdown(String(repeating: "word ", count: 200))
        view.layoutSubtreeIfNeeded()
        let full = view.tableView.rect(ofRow: 0).height

        view.readableWidth = 240
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(view.inset(forWidth: 480).left, 120)
        XCTAssertEqual(view.inset(forWidth: 480).right, 120)
        XCTAssertGreaterThan(view.tableView.rect(ofRow: 0).height, full, "shorter lines make a taller paragraph")

        // A narrow view keeps its own margins.
        XCTAssertEqual(view.inset(forWidth: 200).left, view.contentInset.left)

        view.readableWidth = nil
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(view.tableView.rect(ofRow: 0).height, full)
    }

    func testCodeCopyCallback() {
        let view = makeView()
        var copied: (String, String?)?
        view.onCodeCopy = { copied = ($0, $1) }
        view.setMarkdown("```rust\nfn main() {}\n```")
        view.layoutSubtreeIfNeeded()
        let row = view.tableView.view(atColumn: 0, row: 0, makeIfNecessary: true)
        let button = row.flatMap { findButton(in: $0) }
        XCTAssertNotNil(button)
        button?.performClick(nil)
        XCTAssertEqual(copied?.0, "fn main() {}")
        XCTAssertEqual(copied?.1, "rust")
    }

    func testTableRowShowsCells() throws {
        let view = makeView()
        view.setMarkdown("| A | B |\n|---|--:|\n| one | [two](https://example.com) |\n")
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(view.items.first?.kind, .table)
        let row = try XCTUnwrap(view.tableView.view(atColumn: 0, row: 0, makeIfNecessary: true))
        row.layoutSubtreeIfNeeded()
        let texts = textViews(in: row).compactMap { $0.textStorage?.string }
        XCTAssertEqual(Set(texts), ["A", "B", "one", "two"])
        let height = view.tableView.rect(ofRow: 0).height
        XCTAssertGreaterThan(height, 2 * SumiTheme.default.bodyFont.pointSize)
    }

    func testTaskBoxesReportTheNewState() throws {
        let view = makeView()
        view.setMarkdown("- [ ] first\n- [x] second\n")
        view.layoutSubtreeIfNeeded()
        let row = try XCTUnwrap(view.tableView.view(atColumn: 0, row: 1, makeIfNecessary: true))
        let marker = try XCTUnwrap(markers(in: row).first)
        XCTAssertEqual(marker.accessibilityRole(), .staticText)
        XCTAssertFalse(marker.accessibilityPerformPress())

        var toggles: [(Int, Bool)] = []
        view.onTaskToggle = { _, index, checked in toggles.append((index, checked)) }
        view.layoutSubtreeIfNeeded()
        let interactive = try XCTUnwrap(view.tableView.view(atColumn: 0, row: 1, makeIfNecessary: true))
        let box = try XCTUnwrap(markers(in: interactive).first)
        XCTAssertEqual(box.accessibilityRole(), .checkBox)
        XCTAssertTrue(box.accessibilityPerformPress())
        XCTAssertEqual(toggles.map(\.0), [1])
        XCTAssertEqual(toggles.map(\.1), [false])
    }

    @MainActor
    func testImageRowLoadsThroughTheLoader() async throws {
        let view = makeView()
        let loaded = expectation(description: "image loaded")
        view.imageLoader = { url in
            XCTAssertEqual(url.absoluteString, "https://example.com/cat.png")
            return NSImage(size: NSSize(width: 200, height: 100))
        }
        view.setMarkdown("![cat](https://example.com/cat.png)\n\nafter\n")
        view.layoutSubtreeIfNeeded()
        let image = SumiImage(url: "https://example.com/cat.png", alt: "cat", title: "", link: nil)
        XCTAssertEqual(view.items.first?.kind, .image(image))
        let placeholder = view.tableView.rect(ofRow: 0).height

        Task { @MainActor in
            while view.tableView.rect(ofRow: 0).height == placeholder {
                try await Task.sleep(nanoseconds: 10_000_000)
                view.layoutSubtreeIfNeeded()
            }
            loaded.fulfill()
        }
        await fulfillment(of: [loaded], timeout: 10)
        XCTAssertGreaterThanOrEqual(view.tableView.rect(ofRow: 0).height, 100)
    }

    func testScrollToBlockAndFirstVisibleBlock() throws {
        let view = makeView()
        let markdown = (1...40).map { "## Section \($0)\n\n" + String(repeating: "Some text to read. ", count: 40) }
            .joined(separator: "\n\n")
        view.setMarkdown(markdown)
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(view.firstVisibleBlockId, view.items.first?.id)

        let toc = parse(markdown: markdown, options: nil).toc
        let target = toc[20].blockId
        XCTAssertTrue(view.scrollToBlock(target))
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(view.firstVisibleBlockId, target)

        XCTAssertTrue(view.scrollToBlock(toc[0].blockId))
        XCTAssertEqual(view.firstVisibleBlockId, toc[0].blockId)
        XCTAssertFalse(view.scrollToBlock(12_345))
    }

    func testScrollToContainerShowsItsFirstChild() throws {
        let view = makeView()
        let markdown = String(repeating: "Paragraph.\n\n", count: 80) + "- first\n- second\n\n" + String(repeating: "More.\n\n", count: 80)
        view.setMarkdown(markdown)
        view.layoutSubtreeIfNeeded()
        let list = try XCTUnwrap(view.blocks.first { if case .listBlock = $0.kind { return true } else { return false } })
        XCTAssertTrue(view.scrollToBlock(list.id))
        let top = try XCTUnwrap(view.firstVisibleBlockId)
        let shown = try XCTUnwrap(view.blocks.first { $0.id == top })
        XCTAssertEqual(shown.text.raw, "first")
    }

    private func markers(in view: NSView) -> [NSTextField] {
        if let field = view as? NSTextField, view.className.contains("SumiMarkerField") { return [field] }
        return view.subviews.flatMap { markers(in: $0) }
    }

    private func textViews(in view: NSView) -> [NSTextView] {
        if let text = view as? NSTextView { return [text] }
        return view.subviews.flatMap { textViews(in: $0) }
    }

    private func findButton(in view: NSView) -> NSButton? {
        if let button = view as? NSButton { return button }
        for sub in view.subviews {
            if let found = findButton(in: sub) { return found }
        }
        return nil
    }
}
#endif
