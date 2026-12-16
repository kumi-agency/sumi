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
        let parser = StreamParser(options: nil)
        var blocks: [Block] = []
        func apply(_ patch: StreamPatch) {
            blocks.removeSubrange(Int(patch.unchangedPrefixLen)...)
            blocks.append(contentsOf: patch.tail)
            view.setBlocks(blocks)
            XCTAssertEqual(view.tableView.numberOfRows, view.items.count)
        }
        var index = markdown.startIndex
        while index < markdown.endIndex {
            let next = markdown.index(index, offsetBy: 5, limitedBy: markdown.endIndex) ?? markdown.endIndex
            apply(try parser.pushDelta(chunk: String(markdown[index..<next])))
            index = next
        }
        apply(try parser.finish())

        let expected = parse(markdown: markdown, options: nil).blocks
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
