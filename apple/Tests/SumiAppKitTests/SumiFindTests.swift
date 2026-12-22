#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
import SumiAppKit
import SumiCore
import XCTest

final class SumiFindTests: XCTestCase {
    private var window: NSWindow?

    override func tearDown() {
        window?.close()
        window = nil
        super.tearDown()
    }

    /// A long document with "needle" in a paragraph, a code block, a wide
    /// table's last column and a list, far apart.
    private let markdown: String = {
        let words = String(repeating: "More words. ", count: 12)
        let filler: [String] = (1...30).map { (n: Int) -> String in "Paragraph \(n) of filler text to read through. " + words }
        let header: String = (1...12).map { (n: Int) -> String in "Column \(n)" }.joined(separator: " | ")
        let cells: String = (1...11).map { (n: Int) -> String in "cell \(n)" }.joined(separator: " | ")
        let table = "| \(header) |\n|" + String(repeating: "---|", count: 12) + "\n| \(cells) | a needle far right |\n"
        let long = String(repeating: "x", count: 200)
        let code = "```swift\nlet first = 0\nlet needle = \"long line \(long)\"\n```"
        var parts: [String] = ["# Title"]
        parts += filler[0..<10]
        parts.append("A paragraph with a needle in it.")
        parts += filler[10..<20]
        parts += [code, table]
        parts += filler[20..<30]
        parts.append("- a needle in a list")
        return parts.joined(separator: "\n\n")
    }()

    private func makeView(_ markdown: String? = nil) -> SumiDocumentView {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 400),
            styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = SumiDocumentView(frame: NSRect(x: 0, y: 0, width: 480, height: 400))
        window.contentView = view
        view.setMarkdown(markdown ?? self.markdown)
        view.layoutSubtreeIfNeeded()
        self.window = window
        return view
    }

    private func visibleRows(of view: SumiDocumentView) -> NSRange {
        view.tableView.rows(in: view.scrollView.documentVisibleRect)
    }

    private func menuItem(_ action: NSTextFinder.Action) -> NSMenuItem {
        let item = NSMenuItem(title: "", action: #selector(NSResponder.performTextFinderAction(_:)), keyEquivalent: "")
        item.tag = action.rawValue
        return item
    }

    func testClientStringIsTheIndexWithBoundaries() {
        let view = makeView()
        let index = view.searchIndex
        XCTAssertEqual(view.stringLength(), index.length)
        var location = 0
        var pieces: [String] = []
        while location < view.stringLength() {
            var range = NSRange()
            var boundary: ObjCBool = false
            let string = view.string(at: location, effectiveRange: &range, endsWithSearchBoundary: &boundary)
            XCTAssertEqual(range.location, location)
            XCTAssertEqual(range.length, (string as NSString).length)
            XCTAssertTrue(boundary.boolValue)
            pieces.append(string)
            location = NSMaxRange(range)
        }
        XCTAssertEqual(pieces, index.pieces.map { $0.text.string })
        XCTAssertEqual(index.ranges(of: "needle").count, 4)
        XCTAssertFalse(view.isEditable)
    }

    func testScrollsToMatchesInEveryKindOfBlock() throws {
        let view = makeView()
        let index = view.searchIndex
        for match in index.ranges(of: "needle").reversed() {
            let piece = try XCTUnwrap(index.piece(containing: match.location))
            view.scrollRangeToVisible(match)
            view.layoutSubtreeIfNeeded()
            XCTAssertTrue(NSLocationInRange(piece.row, visibleRows(of: view)), "row \(piece.row) not visible")

            var effective = NSRange()
            let content = view.contentView(at: match.location, effectiveCharacterRange: &effective)
            XCTAssertEqual(effective, piece.range)
            let textView = try XCTUnwrap(content as? NSTextView)
            let local = NSRange(location: match.location - piece.location, length: match.length)
            XCTAssertEqual((textView.string as NSString).substring(with: local).lowercased(), "needle")

            let rects = try XCTUnwrap(view.rects(forCharacterRange: match)).map(\.rectValue)
            XCTAssertFalse(rects.isEmpty)
            for rect in rects {
                XCTAssertGreaterThan(rect.width, 0)
                XCTAssertTrue(textView.bounds.insetBy(dx: -1, dy: -1).contains(rect), "\(rect) outside \(textView.bounds)")
                // The match can be seen: inside the document's visible
                // area, and inside the code block's or table's own visible
                // area when it scrolls sideways.
                let shown = view.scrollView.contentView.convert(rect, from: textView)
                XCTAssertTrue(view.scrollView.contentView.bounds.intersects(shown), "\(shown) not on screen")
                XCTAssertTrue(textView.visibleRect.intersects(rect), "\(rect) scrolled away in \(textView.visibleRect)")
            }
            XCTAssertTrue(view.visibleCharacterRanges.map(\.rangeValue).contains(piece.range))
        }
    }

    func testSelectingAMatchSelectsItInItsRow() throws {
        let view = makeView()
        let index = view.searchIndex
        let match = try XCTUnwrap(index.ranges(of: "needle").first)
        view.selectedRanges = [NSValue(range: match)]
        view.scrollRangeToVisible(match)
        XCTAssertEqual(view.firstSelectedRange, match)
        var effective = NSRange()
        let textView = try XCTUnwrap(view.contentView(at: match.location, effectiveCharacterRange: &effective) as? NSTextView)
        XCTAssertEqual(textView.selectedRange(), NSRange(location: match.location - effective.location, length: match.length))
    }

    func testSearchStartsFromTheUsersSelection() throws {
        let view = makeView()
        let index = view.searchIndex
        // Nothing selected: from the first text that can be seen.
        XCTAssertEqual(view.firstSelectedRange, NSRange(location: 0, length: 0))

        let piece = index.pieces[1]
        var effective = NSRange()
        let textView = try XCTUnwrap(view.contentView(at: piece.location, effectiveCharacterRange: &effective) as? NSTextView)
        XCTAssertTrue(view.window?.makeFirstResponder(textView) ?? false)
        textView.setSelectedRange(NSRange(location: 3, length: 4))
        let selected = NSRange(location: piece.location + 3, length: 4)
        XCTAssertEqual(view.firstSelectedRange, selected)
        // Still there once the find bar has the focus.
        XCTAssertTrue(view.window?.makeFirstResponder(nil) ?? false)
        XCTAssertEqual(view.firstSelectedRange, selected)
    }

    func testFindBarShowsAndHides() throws {
        let view = makeView()
        XCTAssertTrue(view.canPerformFindAction(.showFindInterface))
        XCTAssertFalse(view.canPerformFindAction(.showReplaceInterface))
        XCTAssertFalse(view.canPerformFindAction(.replaceAll))
        view.performFindAction(.showFindInterface)
        XCTAssertTrue(view.scrollView.isFindBarVisible)
        XCTAssertNotNil(view.scrollView.findBarView)
        view.performFindAction(.hideFindInterface)
        XCTAssertFalse(view.scrollView.isFindBarVisible)
    }

    func testRowTextViewsSendFindActionsToTheDocument() throws {
        let view = makeView()
        var effective = NSRange()
        let textView = try XCTUnwrap(view.contentView(at: 0, effectiveCharacterRange: &effective) as? NSTextView)
        let show = menuItem(.showFindInterface)
        XCTAssertTrue(textView.validateMenuItem(show))
        XCTAssertFalse(textView.validateMenuItem(menuItem(.showReplaceInterface)))
        textView.performTextFinderAction(show)
        XCTAssertTrue(view.scrollView.isFindBarVisible)
        textView.performFindPanelAction(menuItem(.hideFindInterface))
        XCTAssertFalse(view.scrollView.isFindBarVisible)
        // The menu items of the document view itself.
        view.performTextFinderAction(show)
        XCTAssertTrue(view.scrollView.isFindBarVisible)
        XCTAssertTrue(view.validateUserInterfaceItem(menuItem(.showFindInterface)))
    }

    func testFindNextAndPreviousGoThroughTheMatches() throws {
        let view = makeView()
        let matches = view.searchIndex.ranges(of: "needle")
        let pasteboard = NSPasteboard(name: .find)
        let saved = pasteboard.string(forType: .string)
        defer {
            pasteboard.clearContents()
            if let saved { pasteboard.setString(saved, forType: .string) }
        }

        // Use Selection for Find with the first match selected in its row.
        let first = matches[0]
        let piece = try XCTUnwrap(view.searchIndex.piece(containing: first.location))
        view.scrollRangeToVisible(first)
        var effective = NSRange()
        let textView = try XCTUnwrap(view.contentView(at: first.location, effectiveCharacterRange: &effective) as? NSTextView)
        XCTAssertTrue(view.window?.makeFirstResponder(textView) ?? false)
        textView.setSelectedRange(NSRange(location: first.location - piece.location, length: first.length))
        XCTAssertEqual(view.firstSelectedRange, first)
        XCTAssertTrue(view.canPerformFindAction(.setSearchString))
        view.performFindAction(.setSearchString)

        func step(_ action: NSTextFinder.Action, to expected: NSRange) {
            view.performFindAction(action)
            let deadline = Date().addingTimeInterval(5)
            while view.firstSelectedRange != expected, Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.02))
            }
            XCTAssertEqual(view.firstSelectedRange, expected, "\(action)")
            if let piece = view.searchIndex.piece(containing: expected.location) {
                XCTAssertTrue(NSLocationInRange(piece.row, visibleRows(of: view)), "row \(piece.row) not visible")
            }
        }
        step(.nextMatch, to: matches[1])
        step(.nextMatch, to: matches[2])
        step(.nextMatch, to: matches[3])
        step(.previousMatch, to: matches[2])
        // The focus followed the matches.
        let focused = try XCTUnwrap(view.window?.firstResponder as? NSTextView)
        XCTAssertEqual((focused.string as NSString).substring(with: focused.selectedRange()).lowercased(), "needle")
    }

    func testIndexFollowsStreamingWhileFinding() throws {
        let view = makeView("Streaming")
        view.performFindAction(.showFindInterface)
        var markdown = "Streaming"
        for chunk in [" needle", "\n\nnew paragraph", " with a needle", "\n\n| a |\n|---|\n| needle |\n"] {
            markdown += chunk
            view.setMarkdown(markdown)
            XCTAssertEqual(view.stringLength(), view.searchIndex.length)
            XCTAssertEqual(view.searchIndex.length, SumiTextIndex(items: view.items).length)
        }
        XCTAssertEqual(view.searchIndex.ranges(of: "needle").count, 3)
        // A selection beyond the end of shorter text is forgotten.
        view.selectedRanges = [NSValue(range: NSRange(location: view.stringLength() - 1, length: 1))]
        view.setMarkdown("Short")
        XCTAssertLessThanOrEqual(NSMaxRange(view.firstSelectedRange), view.stringLength())
    }

    func testDrawsTheMatchedCharacters() throws {
        let view = makeView()
        let match = try XCTUnwrap(view.searchIndex.ranges(of: "needle").first)
        view.scrollRangeToVisible(match)
        var effective = NSRange()
        let textView = try XCTUnwrap(view.contentView(at: match.location, effectiveCharacterRange: &effective) as? NSTextView)
        let rect = try XCTUnwrap(view.rects(forCharacterRange: match)?.first?.rectValue)

        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(textView.bounds.width), pixelsHigh: Int(textView.bounds.height),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let bitmap = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep)).cgContext
        // Flipped, as in the text view's own drawing.
        bitmap.translateBy(x: 0, y: textView.bounds.height)
        bitmap.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: bitmap, flipped: true)
        view.drawCharacters(in: match, forContentView: textView)
        NSGraphicsContext.restoreGraphicsState()

        var inside = 0
        var outside = 0
        for x in 0..<rep.pixelsWide {
            for y in 0..<rep.pixelsHigh {
                guard let color = rep.colorAt(x: x, y: y), color.alphaComponent > 0.1 else { continue }
                // colorAt counts y from the top.
                if rect.insetBy(dx: -1, dy: -1).contains(CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)) {
                    inside += 1
                } else {
                    outside += 1
                }
            }
        }
        XCTAssertGreaterThan(inside, 20, "no glyphs drawn in \(rect)")
        XCTAssertEqual(outside, 0)
    }

    func testFindsTheLabelsOfADiagram() throws {
        let steps = (1...14).map { "  A\($0)[Step number \($0)] --> A\($0 + 1)" }.joined(separator: "\n")
        let filler = String(repeating: "Some words to scroll past.\n\n", count: 40)
        let markdown = "A needle.\n\n\(filler)```mermaid\nflowchart LR\n\(steps)\n  A15[a needle]\n```\n"
        let view = makeView("")
        view.setBlocks(parse(markdown: markdown, options: ParseOptions(softBreak: .space, diagrams: true)).blocks)
        view.layoutSubtreeIfNeeded()
        let index = view.searchIndex
        let matches = index.ranges(of: "needle")
        XCTAssertEqual(matches.count, 2)
        let match = try XCTUnwrap(matches.last)

        // The first match is selected in a text that has the focus.
        view.selectedRanges = [NSValue(range: matches[0])]
        view.scrollRangeToVisible(matches[0])
        var effective = NSRange()
        let textView = view.contentView(at: matches[0].location, effectiveCharacterRange: &effective)
        XCTAssertTrue(view.window?.makeFirstResponder(textView) ?? false)

        view.selectedRanges = [NSValue(range: match)]
        view.scrollRangeToVisible(match)
        view.layoutSubtreeIfNeeded()
        let content = view.contentView(at: match.location, effectiveCharacterRange: &effective)
        XCTAssertTrue(NSLocationInRange(match.location, effective))
        let rect = try XCTUnwrap(view.rects(forCharacterRange: match)?.first).rectValue
        XCTAssertGreaterThan(rect.width, 10)
        XCTAssertTrue(content.bounds.contains(rect), "\(rect) outside \(content.bounds)")
        XCTAssertTrue(content.visibleRect.intersects(rect), "\(rect) scrolled away in \(content.visibleRect)")
        // The next search goes on from here, not from the focused text.
        XCTAssertEqual(view.firstSelectedRange, match)
        // Draws the match without a window server's help.
        let bitmap = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
        content.cacheDisplay(in: content.bounds, to: bitmap)
        view.drawCharacters(in: match, forContentView: content)
    }
}
#endif
