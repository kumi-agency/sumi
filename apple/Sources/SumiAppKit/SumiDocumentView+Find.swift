#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
import SumiCore

// The find bar.
//
// `NSTextFinder` searches one string. The document's string is made of the
// texts of its rows, code blocks, table cells and diagram labels
// (`SumiTextIndex`), each ending with a search boundary so that a match
// never runs from one block into the next. Each piece is shown by one text
// view, or by the view that draws a diagram, which is the content view the
// finder draws its highlights over. Rows are created only
// while visible, so the finder asks for content views only after scrolling
// to a match or for the visible part of the document.

extension SumiDocumentView {
    /// Performs a find action, as the Find menu items do: shows or hides
    /// the find bar, goes to the next or previous match, or uses the
    /// selected text as the search string.
    public func performFindAction(_ action: NSTextFinder.Action) {
        if !isFinding {
            isFinding = true
            rebuildSearchIndex()
        }
        textFinder.performAction(action)
    }

    /// Whether `action` can be performed now.
    public func canPerformFindAction(_ action: NSTextFinder.Action) -> Bool {
        textFinder.validateAction(action)
    }

    /// The searchable text of the document, as the find bar sees it.
    public var searchIndex: SumiTextIndex {
        searchLock.lock()
        defer { searchLock.unlock() }
        if let index = searchIndexStorage { return index }
        // Built on the main thread only; the rows may change meanwhile.
        guard Thread.isMainThread else { return SumiTextIndex() }
        let index = SumiTextIndex(items: items)
        searchIndexStorage = index
        return index
    }

    static func textFinderAction(of sender: Any?) -> NSTextFinder.Action? {
        let tag: Int
        if let item = sender as? NSValidatedUserInterfaceItem {
            tag = item.tag
        } else if let control = sender as? NSControl {
            tag = control.tag
        } else {
            return nil
        }
        return NSTextFinder.Action(rawValue: tag)
    }

    func validateFindAction(_ tag: Int) -> Bool {
        guard let action = NSTextFinder.Action(rawValue: tag) else { return false }
        return textFinder.validateAction(action)
    }

    /// Called before the rows change.
    func willChangeText() {
        if isFinding { textFinder.noteClientStringWillChange() }
    }

    /// Called after the rows changed.
    func didChangeText() {
        if isFinding {
            rebuildSearchIndex()
        } else {
            searchLock.lock()
            searchIndexStorage = nil
            searchLock.unlock()
        }
    }

    private func rebuildSearchIndex() {
        let index = SumiTextIndex(items: items)
        searchLock.lock()
        searchIndexStorage = index
        searchLock.unlock()
        if let selection = findSelection, NSMaxRange(selection) > index.length {
            findSelection = nil
        }
    }

    /// Remembers the selection of a row's text view as it loses the focus,
    /// so that Find Next goes on from there.
    func textViewDidResignFocus(_ textView: NSTextView) {
        guard let range = searchRange(of: textView.selectedRange(), in: textView) else { return }
        findSelection = range
        findSelectionView = textView
    }

    // MARK: - Mapping

    /// `range` of `textView`'s text as a range of the search index's
    /// string.
    func searchRange(of range: NSRange, in textView: NSView) -> NSRange? {
        let row = tableView.row(for: textView)
        guard row >= 0,
              let rowView = tableView.view(atColumn: 0, row: row, makeIfNecessary: false) as? SumiRow,
              let cell = rowView.searchCell(of: textView),
              let piece = searchIndex.piece(row: row, cell: cell),
              range.location != NSNotFound, NSMaxRange(range) <= piece.length
        else { return nil }
        return NSRange(location: piece.location + range.location, length: range.length)
    }

    /// The piece that holds `range` and `range` within it.
    private func piece(for range: NSRange) -> (piece: SumiTextIndex.Piece, local: NSRange)? {
        let index = searchIndex
        // An empty range at the end of a piece belongs to that piece.
        let location = range.length == 0 && range.location > 0 ? range.location - 1 : range.location
        guard let piece = index.piece(containing: location),
              let local = index.localRange(range, in: piece) else { return nil }
        return (piece, local)
    }

    /// The text view that shows `piece`, laid out, if its row is visible
    /// (or exists, with `onlyVisible` false).
    private func textView(for piece: SumiTextIndex.Piece, onlyVisible: Bool = true) -> NSTextView? {
        guard let textView = rowView(for: piece, onlyVisible: onlyVisible)?.searchTextView(cell: piece.cell),
              (textView.string as NSString).length == piece.length
        else { return nil }
        return textView
    }

    /// The view that draws the diagram whose label is `piece`, as
    /// ``textView(for:onlyVisible:)`` does for texts.
    private func diagram(for piece: SumiTextIndex.Piece) -> SumiDiagramCanvas? {
        rowView(for: piece, onlyVisible: true)?.searchDiagram
    }

    /// The text view or diagram that shows `piece`, if its row is visible.
    private func pieceView(for piece: SumiTextIndex.Piece) -> NSView? {
        if let textView = textView(for: piece) { return textView }
        return diagram(for: piece)
    }

    /// The row that shows `piece`, laid out.
    private func rowView(for piece: SumiTextIndex.Piece, onlyVisible: Bool) -> SumiRow? {
        let visible = tableView.rows(in: tableView.visibleRect)
        let isVisible = NSLocationInRange(piece.row, visible)
        guard let rowView = tableView.view(atColumn: 0, row: piece.row, makeIfNecessary: isVisible) as? SumiRow
        else { return nil }
        if onlyVisible, !isVisible { return nil }
        rowView.layoutSubtreeIfNeeded()
        return rowView
    }

    /// Selects `findSelection` in the diagram that shows it.
    private func showFindSelection(_ selection: NSRange, local: NSRange, cell: Int, in diagram: SumiDiagramCanvas) {
        // A row that has the focus would go on being the selection.
        if let focused = window?.firstResponder as? NSTextView,
           searchRange(of: focused.selectedRange(), in: focused) != nil {
            window?.makeFirstResponder(tableView)
            findSelection = selection
        }
        findSelectionView?.setSelectedRange(NSRange(location: 0, length: 0))
        findSelectionView = nil
        if findSelectionDiagram !== diagram { findSelectionDiagram?.selection = nil }
        diagram.selection = local.length > 0 ? (cell, local) : nil
        findSelectionDiagram = diagram
    }

    /// Selects `findSelection` in its text view or diagram, if that is
    /// shown.
    private func showFindSelection() {
        guard let selection = findSelection, let found = piece(for: selection) else { return }
        if let diagram = diagram(for: found.piece) {
            showFindSelection(selection, local: found.local, cell: found.piece.cell, in: diagram)
            return
        }
        guard let textView = textView(for: found.piece) else { return }
        findSelectionDiagram?.selection = nil
        findSelectionDiagram = nil
        // When a row has the focus, as after Use Selection for Find, the
        // focus moves with the match, as the selection would in a single
        // text view. The find bar's field keeps the focus it has.
        if let focused = window?.firstResponder as? NSTextView, focused !== textView,
           searchRange(of: focused.selectedRange(), in: focused) != nil {
            window?.makeFirstResponder(textView)
            // Losing the focus remembered the old row's selection.
            findSelection = selection
        }
        if let previous = findSelectionView, previous !== textView {
            previous.setSelectedRange(NSRange(location: 0, length: 0))
        }
        textView.setSelectedRange(found.local)
        findSelectionView = textView
    }

    /// Where a search starts when nothing is selected: the first text that
    /// can be seen.
    private var firstVisibleLocation: Int {
        let rows = tableView.rows(in: scrollView.documentVisibleRect)
        guard rows.length > 0 else { return 0 }
        let index = searchIndex
        let lower = min(rows.location, index.rowCount)
        return index.pieces(inRows: lower..<index.rowCount).first?.location ?? index.length
    }
}

extension SumiDocumentView: NSTextFinderClient {
    public var isSelectable: Bool { true }
    public var allowsMultipleSelection: Bool { false }
    public var isEditable: Bool { false }

    public func string(
        at characterIndex: Int, effectiveRange outRange: NSRangePointer,
        endsWithSearchBoundary outFlag: UnsafeMutablePointer<ObjCBool>
    ) -> String {
        let index = searchIndex
        outFlag.pointee = true
        guard let piece = index.piece(containing: characterIndex) else {
            outRange.pointee = NSRange(location: index.length, length: 0)
            return ""
        }
        outRange.pointee = piece.range
        return piece.text.string
    }

    public func stringLength() -> Int {
        searchIndex.length
    }

    public var firstSelectedRange: NSRange {
        let length = searchIndex.length
        if let textView = window?.firstResponder as? NSTextView,
           let range = searchRange(of: textView.selectedRange(), in: textView) {
            return range
        }
        if let selection = findSelection, NSMaxRange(selection) <= length {
            return selection
        }
        return NSRange(location: firstVisibleLocation, length: 0)
    }

    public var selectedRanges: [NSValue] {
        get { [NSValue(range: firstSelectedRange)] }
        set {
            guard let range = newValue.first?.rangeValue, NSMaxRange(range) <= searchIndex.length else { return }
            findSelection = range
            showFindSelection()
        }
    }

    public func scrollRangeToVisible(_ range: NSRange) {
        guard let found = piece(for: range) else { return }
        // Bring the row into view so that it has a text view to measure.
        if !NSLocationInRange(found.piece.row, tableView.rows(in: tableView.visibleRect)) {
            tableView.scrollRowToVisible(found.piece.row)
            tableView.layoutSubtreeIfNeeded()
        }
        guard let view = pieceView(for: found.piece) else { return }
        let rects = Self.rects(of: found.local, in: view, cell: found.piece.cell)
        guard var rect = rects.first else { return }
        for other in rects.dropFirst() { rect = rect.union(other) }
        // Across a code block, table or diagram that scrolls sideways, then
        // down the document, with some room around the match.
        if view.enclosingScrollView !== scrollView {
            view.scrollToVisible(rect.insetBy(dx: -24, dy: 0))
        }
        let margin = min(48, scrollView.contentSize.height / 4)
        tableView.scrollToVisible(tableView.convert(rect, from: view).insetBy(dx: 0, dy: -margin))
        showFindSelection()
    }

    public func contentView(at index: Int, effectiveCharacterRange outRange: NSRangePointer) -> NSView {
        guard let piece = searchIndex.piece(containing: index) else {
            outRange.pointee = NSRange(location: index, length: 0)
            return tableView
        }
        outRange.pointee = piece.range
        return pieceView(for: piece) ?? tableView
    }

    public func rects(forCharacterRange range: NSRange) -> [NSValue]? {
        guard let found = piece(for: range), let view = pieceView(for: found.piece) else { return nil }
        return Self.rects(of: found.local, in: view, cell: found.piece.cell).map { NSValue(rect: $0) }
    }

    /// Where `range` of the piece `cell` is drawn in the view that shows it.
    private static func rects(of range: NSRange, in view: NSView, cell: Int) -> [CGRect] {
        if let diagram = view as? SumiDiagramCanvas {
            return diagram.rect(of: range, inText: cell).map { [$0] } ?? []
        }
        guard let textView = view as? NSTextView else { return [] }
        return SumiTextGeometry.segments(of: range, in: textView).map(\.frame)
    }

    public var visibleCharacterRanges: [NSValue] {
        let rows = tableView.rows(in: scrollView.documentVisibleRect)
        guard rows.length > 0 else { return [] }
        return searchIndex.pieces(inRows: rows.location..<NSMaxRange(rows)).map { NSValue(range: $0.range) }
    }

    public func drawCharacters(in range: NSRange, forContentView view: NSView) {
        if let diagram = view as? SumiDiagramCanvas {
            guard let found = piece(for: range) else { return }
            diagram.drawCharacters(
                in: found.local, ofText: found.piece.cell, indicator: view.isDrawingFindIndicator)
            return
        }
        guard let textView = view as? NSTextView, let storage = textView.textStorage,
              let local = piece(for: range)?.local, NSMaxRange(local) <= storage.length
        else { return }
        // Text views draw their text in layers, so draw the matched text
        // here, line by line. The find indicator is yellow in both
        // appearances: draw dark text on it, without backgrounds.
        let indicator = view.isDrawingFindIndicator
        for segment in SumiTextGeometry.segments(of: local, in: textView) where segment.range.length > 0 {
            guard NSMaxRange(segment.range) <= storage.length else { continue }
            let text = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: segment.range))
            let all = NSRange(location: 0, length: text.length)
            text.removeAttribute(.paragraphStyle, range: all)
            if indicator {
                text.removeAttribute(.backgroundColor, range: all)
                text.addAttribute(.foregroundColor, value: NSColor.black, range: all)
            }
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: segment.frame).addClip()
            text.draw(at: segment.frame.origin)
            NSGraphicsContext.restoreGraphicsState()
        }
    }
}

/// Where ranges of a text view's text are drawn.
enum SumiTextGeometry {
    /// The parts of `range` in `textView`, one per line, with their frames
    /// in the text view's coordinates.
    static func segments(of range: NSRange, in textView: NSTextView) -> [(range: NSRange, frame: CGRect)] {
        let origin = textView.textContainerOrigin
        guard range.location != NSNotFound, NSMaxRange(range) <= (textView.string as NSString).length
        else { return [] }
        if let layout = textView.textLayoutManager, let content = textView.textContentStorage {
            let start = content.documentRange.location
            guard let from = content.location(start, offsetBy: range.location),
                  let to = content.location(from, offsetBy: range.length),
                  let textRange = NSTextRange(location: from, end: to)
            else { return [] }
            layout.ensureLayout(for: textRange)
            var result: [(range: NSRange, frame: CGRect)] = []
            layout.enumerateTextSegments(in: textRange, type: .standard, options: []) { segment, frame, _, _ in
                let segmentRange = segment.map {
                    NSRange(
                        location: content.offset(from: start, to: $0.location),
                        length: content.offset(from: $0.location, to: $0.endLocation))
                } ?? range
                result.append((segmentRange, frame.offsetBy(dx: origin.x, dy: origin.y)))
                return true
            }
            return result
        }
        // A text view that fell back to TextKit 1.
        guard let layout = textView.layoutManager, let container = textView.textContainer else { return [] }
        let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        var result: [(range: NSRange, frame: CGRect)] = []
        layout.enumerateEnclosingRects(
            forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container
        ) { rect, _ in
            result.append((range, rect.offsetBy(dx: origin.x, dy: origin.y)))
        }
        return result
    }
}

/// The text view of every row. Find actions sent to it go to the document,
/// which searches all rows; a text view on its own would search only its
/// own text.
final class SumiTextView: NSTextView {
    private var document: SumiDocumentView? {
        var view = superview
        while let current = view {
            if let document = current as? SumiDocumentView { return document }
            view = current.superview
        }
        return nil
    }

    private static func isFindAction(_ action: Selector?) -> Bool {
        action == #selector(NSResponder.performTextFinderAction(_:))
            || action == #selector(NSTextView.performFindPanelAction(_:))
    }

    override func performTextFinderAction(_ sender: Any?) {
        if let document {
            document.performTextFinderAction(sender)
        } else {
            super.performTextFinderAction(sender)
        }
    }

    override func performFindPanelAction(_ sender: Any?) {
        if let document {
            document.performTextFinderAction(sender)
        } else {
            super.performFindPanelAction(sender)
        }
    }

    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if Self.isFindAction(menuItem.action), let document {
            return document.validateFindAction(menuItem.tag)
        }
        return super.validateMenuItem(menuItem)
    }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if Self.isFindAction(item.action), let document {
            return document.validateFindAction(item.tag)
        }
        return super.validateUserInterfaceItem(item)
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { document?.textViewDidResignFocus(self) }
        return resigned
    }
}
#endif
