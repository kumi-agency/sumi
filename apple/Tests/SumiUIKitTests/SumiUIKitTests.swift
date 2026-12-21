#if canImport(UIKit)
import SumiCore
import SumiUIKit
import UIKit
import XCTest

final class SumiUIKitTests: XCTestCase {
    /// Keeps the view in a window, so that its cells are made and laid out.
    private var window: UIWindow?

    private func makeView() -> SumiDocumentView {
        let frame = CGRect(x: 0, y: 0, width: 390, height: 640)
        let window = UIWindow(frame: frame)
        let view = SumiDocumentView(frame: frame)
        window.addSubview(view)
        window.isHidden = false
        self.window = window
        view.layoutIfNeeded()
        return view
    }

    override func tearDown() {
        window?.isHidden = true
        window = nil
    }

    private let sections = (1...40)
        .map { "## Section \($0)\n\n" + String(repeating: "Some text that fills a line or two of the page. ", count: 6) }
        .joined(separator: "\n\n")

    func testShowsBlocks() {
        let view = makeView()
        view.setMarkdown("# Title\n\nA paragraph.")
        view.layoutIfNeeded()
        XCTAssertEqual(view.blocks.count, 2)
        XCTAssertEqual(view.collectionView.numberOfItems(inSection: 0), 2)
    }

    func testReadableWidthMakesLinesShorter() throws {
        let view = makeView()
        view.setMarkdown(String(repeating: "word ", count: 200))
        view.layoutIfNeeded()
        let cell = { try XCTUnwrap(view.collectionView.cellForItem(at: IndexPath(item: 0, section: 0))) }
        let full = try cell().frame

        view.readableWidth = 200
        view.layoutIfNeeded()
        let short = try cell().frame
        XCTAssertEqual(short.width, 200, accuracy: 0.5)
        XCTAssertEqual(short.midX, view.bounds.midX, accuracy: 0.5)
        XCTAssertGreaterThan(short.height, full.height)

        view.readableWidth = nil
        view.layoutIfNeeded()
        XCTAssertEqual(try cell().frame.width, full.width, accuracy: 0.5)
    }

    func testScrollToBlockPutsItAtTheTop() {
        let view = makeView()
        view.setMarkdown(sections)
        view.layoutIfNeeded()
        XCTAssertEqual(view.firstVisibleBlockId, view.blocks.first?.id)

        let toc = parse(markdown: sections, options: nil).toc
        XCTAssertTrue(view.scrollToBlock(toc[20].blockId))
        view.layoutIfNeeded()
        XCTAssertEqual(view.firstVisibleBlockId, toc[20].blockId)

        XCTAssertTrue(view.scrollToBlock(toc[0].blockId))
        view.layoutIfNeeded()
        XCTAssertEqual(view.firstVisibleBlockId, toc[0].blockId)
        XCTAssertEqual(view.collectionView.contentOffset.y, -view.collectionView.adjustedContentInset.top, accuracy: 0.5)

        XCTAssertFalse(view.scrollToBlock(12_345))
    }

    func testScrollToTheLastBlockStopsAtTheEnd() throws {
        let view = makeView()
        view.setMarkdown(sections)
        view.layoutIfNeeded()
        let last = try XCTUnwrap(view.blocks.last)
        XCTAssertTrue(view.scrollToBlock(last.id))
        view.layoutIfNeeded()
        let scroll = view.collectionView!
        let bottom = scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height
        XCTAssertEqual(scroll.contentOffset.y, bottom, accuracy: 1)
    }

    func testScrollToContainerShowsItsFirstChild() throws {
        let view = makeView()
        let markdown = String(repeating: "Paragraph.\n\n", count: 80) + "- first\n- second\n\n" + String(repeating: "More.\n\n", count: 80)
        view.setMarkdown(markdown)
        view.layoutIfNeeded()
        let list = try XCTUnwrap(view.blocks.first { if case .listBlock = $0.kind { return true } else { return false } })
        XCTAssertTrue(view.scrollToBlock(list.id))
        view.layoutIfNeeded()
        let top = try XCTUnwrap(view.firstVisibleBlockId)
        let shown = try XCTUnwrap(view.blocks.first { $0.id == top })
        XCTAssertEqual(shown.text.raw, "first")
    }

    // MARK: - Find

    private func textViews(in view: UIView) -> [UITextView] {
        if let text = view as? UITextView { return [text] }
        return view.subviews.flatMap { textViews(in: $0) }
    }

    private func hasFindMark(_ text: NSAttributedString?, at location: Int) -> Bool {
        guard let text, location < text.length else { return false }
        return text.attribute(.backgroundColor, at: location, effectiveRange: nil) != nil
    }

    func testFindsInParagraphsCodeAndTableCellsButNotAcrossThem() {
        let view = makeView()
        view.setMarkdown("""
        # Apple

        An apple a day.

        ```
        let apple = 1
        ```

        | Fruit | Note |
        | --- | --- |
        | APPLE | app |

        app

        le
        """)
        view.layoutIfNeeded()
        XCTAssertEqual(view.performFind("apple"), 4)
        XCTAssertEqual(view.findResults.count, 4)
        XCTAssertEqual(view.currentFindResult, 0)
        // "app" and "le" are separate paragraphs.
        XCTAssertEqual(view.performFind("pple"), 4)
        XCTAssertEqual(view.performFind("Apple", options: []), 1)
        XCTAssertEqual(view.performFind("app", wordMatch: .fullWord), 2)
        XCTAssertEqual(view.performFind("app", wordMatch: .startsWith), 6)
        XCTAssertEqual(view.performFind(""), 0)
        XCTAssertTrue(view.findResults.isEmpty)
    }

    func testMarksMatchesAndStepsThroughThem() throws {
        let view = makeView()
        view.setMarkdown("One cat.\n\nTwo cats and a cat.")
        view.layoutIfNeeded()
        XCTAssertEqual(view.performFind("cat"), 3)
        view.layoutIfNeeded()
        let texts = textViews(in: view.collectionView).compactMap(\.attributedText).filter { $0.string.contains("cat") }
        let second = try XCTUnwrap(texts.first { $0.string.hasPrefix("Two") })
        XCTAssertTrue(hasFindMark(second, at: 4))
        XCTAssertTrue(hasFindMark(second, at: 15))
        XCTAssertFalse(hasFindMark(second, at: 0))

        view.showNextFindResult()
        XCTAssertEqual(view.currentFindResult, 1)
        view.showNextFindResult()
        view.showNextFindResult()
        XCTAssertEqual(view.currentFindResult, 0, "wraps around")
        view.showNextFindResult(forward: false)
        XCTAssertEqual(view.currentFindResult, 2)

        view.endFind()
        view.layoutIfNeeded()
        let cleared = textViews(in: view.collectionView).compactMap(\.attributedText).first { $0.string.hasPrefix("Two") }
        XCTAssertFalse(hasFindMark(cleared, at: 4))
    }

    func testStartsAtTheTopOfTheViewAndScrollsToTheMatch() throws {
        let view = makeView()
        let markdown = sections + "\n\nThe word zebra is here."
        view.setMarkdown(markdown)
        view.layoutIfNeeded()

        XCTAssertEqual(view.performFind("zebra"), 1)
        view.layoutIfNeeded()
        XCTAssertNotEqual(view.firstVisibleBlockId, view.blocks.first?.id, "scrolled down to the match")
        let shown = textViews(in: view.collectionView).filter { !$0.isHidden && $0.attributedText.string.contains("zebra") }
        XCTAssertFalse(shown.isEmpty)

        let toc = parse(markdown: markdown, options: nil).toc
        XCTAssertTrue(view.scrollToBlock(toc[30].blockId))
        view.layoutIfNeeded()
        XCTAssertEqual(view.performFind("Section 3"), 11)
        let current = try XCTUnwrap(view.currentFindResult)
        let piece = try XCTUnwrap(view.searchIndex.piece(containing: view.findResults[current].location))
        XCTAssertEqual(view.searchIndex.pieces.first { $0.row == piece.row }?.text.string, "Section 31")
    }

    func testKeepsUpWhenTheTextChanges() {
        let view = makeView()
        view.setMarkdown("A cat.\n\nA dog.\n\nA cat.")
        view.layoutIfNeeded()
        XCTAssertEqual(view.performFind("cat"), 2)
        view.showNextFindResult()
        XCTAssertEqual(view.currentFindResult, 1)
        view.setMarkdown("A cat.\n\nA cat and a dog.\n\nA cat.")
        XCTAssertEqual(view.findResults.count, 3)
        XCTAssertEqual(view.currentFindResult, 2, "stays on the same cat")
    }

    func testScrollsSidewaysToAMatchInWideCode() throws {
        let view = makeView()
        view.setMarkdown("```\n" + String(repeating: "x", count: 400) + " needle\n```")
        view.layoutIfNeeded()
        XCTAssertEqual(view.performFind("needle"), 1)
        view.layoutIfNeeded()
        let code = try XCTUnwrap(scrollViews(in: view.collectionView).first)
        XCTAssertGreaterThan(code.contentOffset.x, 0)
    }

    private func scrollViews(in view: UIView) -> [UIScrollView] {
        view.subviews.flatMap { sub -> [UIScrollView] in
            if let scroll = sub as? UIScrollView, !(sub is UITextView), !(sub is UICollectionView) { return [scroll] }
            return scrollViews(in: sub)
        }
    }
}
#endif
