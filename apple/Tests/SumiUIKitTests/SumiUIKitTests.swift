#if canImport(UIKit)
import SumiCore
import SumiUIKit
import UIKit
import XCTest

final class SumiUIKitTests: XCTestCase {
    private func makeView() -> SumiDocumentView {
        let view = SumiDocumentView(frame: CGRect(x: 0, y: 0, width: 390, height: 640))
        view.layoutIfNeeded()
        return view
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
}
#endif
