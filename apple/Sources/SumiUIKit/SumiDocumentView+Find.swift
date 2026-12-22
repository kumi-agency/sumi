#if canImport(UIKit)
import SumiCore
import UIKit

// Find in the document.
//
// The document's text is the text of its rows, code blocks, table cells
// and diagram labels (`SumiTextIndex`), searched one piece at a time, so that a match
// never runs from one block or cell into the next. The system's find
// navigator (`UIFindInteraction`) asks a `SumiFindSession` for matches;
// the view marks them in the rows' texts and scrolls to the current one,
// sideways too in code blocks, tables and diagrams.

/// How a find query matches words.
public enum SumiFindWordMatch {
    /// Anywhere in the text.
    case contains
    /// At the start of a word.
    case startsWith
    /// Whole words only.
    case fullWord
}

/// What a find is looking for and the matches it found.
struct SumiFindState {
    var query: String
    var options: NSString.CompareOptions
    var wordMatch: SumiFindWordMatch
    var index: SumiTextIndex
    var matches: [NSRange]
    var current: Int?
    /// The rows holding a match, by item id.
    var rowIds: Set<UInt64> = []
}

extension SumiDocumentView {
    /// The most matches a find marks.
    public static let findResultLimit = 10_000

    /// The find navigator's interaction, added to the view the first time it
    /// is used. Show the navigator with ``presentFindNavigator()``.
    public var findInteraction: UIFindInteraction {
        if let interaction = findInteractionStorage { return interaction }
        let controller = SumiFindController(view: self)
        let interaction = UIFindInteraction(sessionDelegate: controller)
        findController = controller
        findInteractionStorage = interaction
        addInteraction(interaction)
        return interaction
    }

    /// Shows the system's find navigator for the document.
    public func presentFindNavigator() {
        becomeFirstResponder()
        findInteraction.presentFindNavigator(showingReplace: false)
    }

    /// The ranges of the current find's matches in ``searchIndex``'s string,
    /// in document order.
    public var findResults: [NSRange] { findState?.matches ?? [] }

    /// The match the find is on, as an index into ``findResults``.
    public var currentFindResult: Int? { findState?.current }

    /// The searchable text of the document, as the find sees it.
    public var searchIndex: SumiTextIndex {
        findState?.index ?? SumiTextIndex(items: rows)
    }

    /// Finds `query`, marks every match and goes to the first one at or
    /// after the top of the view. Returns the number of matches.
    @discardableResult
    public func performFind(
        _ query: String,
        options: NSString.CompareOptions = [.caseInsensitive],
        wordMatch: SumiFindWordMatch = .contains
    ) -> Int {
        let previous = findState?.rowIds ?? []
        guard !query.isEmpty else {
            findState = nil
            redrawFind(previous)
            return 0
        }
        let index = SumiTextIndex(items: rows)
        let matches = Self.matches(of: query, in: index, options: options, wordMatch: wordMatch)
        var state = SumiFindState(query: query, options: options, wordMatch: wordMatch, index: index, matches: matches)
        state.rowIds = rowIds(of: matches, in: index)
        if !matches.isEmpty {
            let top = firstVisibleBlockId.flatMap { rowIndex[$0] } ?? 0
            state.current = matches.firstIndex { index.piece(containing: $0.location).map { $0.row >= top } ?? false } ?? 0
        }
        findState = state
        redrawFind(previous.union(state.rowIds))
        revealCurrentFindResult()
        return matches.count
    }

    /// Goes to the next match, or the previous one, wrapping around.
    public func showNextFindResult(forward: Bool = true) {
        guard var state = findState, !state.matches.isEmpty else { return }
        let count = state.matches.count
        if let current = state.current {
            state.current = (current + (forward ? 1 : count - 1)) % count
        } else {
            state.current = forward ? 0 : count - 1
        }
        findState = state
        redrawFind(state.rowIds)
        revealCurrentFindResult()
    }

    /// Clears the matches.
    public func endFind() {
        let previous = findState?.rowIds ?? []
        findState = nil
        redrawFind(previous)
    }

    // MARK: - Matching

    /// The matches of `query` in `index`, piece by piece, up to
    /// ``findResultLimit``.
    static func matches(
        of query: String, in index: SumiTextIndex, options: NSString.CompareOptions, wordMatch: SumiFindWordMatch
    ) -> [NSRange] {
        var result: [NSRange] = []
        let options = options.subtracting([.backwards, .anchored, .regularExpression])
        for piece in index.pieces {
            let text = piece.text.string as NSString
            var search = NSRange(location: 0, length: text.length)
            while search.length > 0 {
                let found = text.range(of: query, options: options, range: search)
                guard found.location != NSNotFound, found.length > 0 else { break }
                if isWordMatch(found, in: text, wordMatch) {
                    result.append(NSRange(location: piece.location + found.location, length: found.length))
                    if result.count >= findResultLimit { return result }
                }
                let next = found.location + 1
                search = NSRange(location: next, length: text.length - next)
            }
        }
        return result
    }

    private static func isWordMatch(_ range: NSRange, in text: NSString, _ wordMatch: SumiFindWordMatch) -> Bool {
        func isWordCharacter(at location: Int) -> Bool {
            guard location >= 0, location < text.length, let scalar = Unicode.Scalar(text.character(at: location)) else {
                return false
            }
            return CharacterSet.alphanumerics.contains(scalar)
        }
        switch wordMatch {
        case .contains:
            return true
        case .startsWith:
            return !isWordCharacter(at: range.location - 1)
        case .fullWord:
            return !isWordCharacter(at: range.location - 1) && !isWordCharacter(at: NSMaxRange(range))
        }
    }

    private func rowIds(of matches: [NSRange], in index: SumiTextIndex) -> Set<UInt64> {
        var ids = Set<UInt64>()
        var lastRow = -1
        for match in matches {
            guard let piece = index.piece(containing: match.location), piece.row != lastRow else { continue }
            lastRow = piece.row
            if piece.row < rows.count { ids.insert(rows[piece.row].id) }
        }
        return ids
    }

    // MARK: - Drawing

    /// The text of a text or code row with the find's matches marked, or
    /// `nil` when it has none.
    func findText(of item: SumiItem) -> NSAttributedString? {
        guard let state = findState, state.rowIds.contains(item.id), let row = rowIndex[item.id] else { return nil }
        return marked(item.text, row: row, cell: 0, state: state)
    }

    /// The cells of a table row with the find's matches marked.
    func findCellTexts(of item: SumiItem) -> [Int: NSAttributedString] {
        guard let state = findState, state.rowIds.contains(item.id), let row = rowIndex[item.id],
              let table = item.table
        else { return [:] }
        var texts: [Int: NSAttributedString] = [:]
        for (cell, text) in table.rows.flatMap({ $0 }).enumerated() {
            if let marked = marked(text, row: row, cell: cell, state: state) { texts[cell] = marked }
        }
        return texts
    }

    /// The labels of a diagram row with the find's matches marked.
    func findDiagramTexts(of item: SumiItem) -> [Int: NSAttributedString] {
        guard let state = findState, state.rowIds.contains(item.id), let row = rowIndex[item.id],
              let diagram = item.diagram
        else { return [:] }
        var texts: [Int: NSAttributedString] = [:]
        for (cell, text) in diagram.texts.enumerated() where text.length > 0 {
            if let marked = marked(text, row: row, cell: cell, state: state) { texts[cell] = marked }
        }
        return texts
    }

    private func marked(_ text: NSAttributedString, row: Int, cell: Int, state: SumiFindState) -> NSAttributedString? {
        guard let piece = state.index.piece(row: row, cell: cell) else { return nil }
        let pieceRange = piece.range
        // The matches are sorted; look at those inside this piece only.
        var low = 0
        var high = state.matches.count
        while low < high {
            let middle = (low + high) / 2
            if state.matches[middle].location < pieceRange.location { low = middle + 1 } else { high = middle }
        }
        var result: NSMutableAttributedString?
        var position = low
        while position < state.matches.count, NSMaxRange(state.matches[position]) <= NSMaxRange(pieceRange) {
            let local = NSRange(location: state.matches[position].location - pieceRange.location, length: state.matches[position].length)
            if NSMaxRange(local) <= text.length {
                let copy = result ?? NSMutableAttributedString(attributedString: text)
                if position == state.current {
                    copy.addAttributes([.backgroundColor: Self.currentFindColor, .foregroundColor: UIColor.black], range: local)
                } else {
                    copy.addAttribute(.backgroundColor, value: Self.findColor, range: local)
                }
                result = copy
            }
            position += 1
        }
        return result
    }

    /// The background of a match.
    static let findColor = UIColor.systemYellow.withAlphaComponent(0.35)
    /// The background of the current match, drawn with black text.
    static let currentFindColor = UIColor.systemYellow

    /// Draws the rows with `ids` again, with the find's current marks.
    private func redrawFind(_ ids: Set<UInt64>) {
        guard !ids.isEmpty else { return }
        var snapshot = dataSource.snapshot()
        let existing = Set(snapshot.itemIdentifiers)
        let shown = ids.filter(existing.contains)
        guard !shown.isEmpty else { return }
        snapshot.reconfigureItems(Array(shown))
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    /// Finds the query again after the rows changed, keeping the current
    /// match where it was. Returns the ids of the rows to draw again.
    func refreshFindAfterTextChange() -> Set<UInt64> {
        guard let old = findState else { return [] }
        let index = SumiTextIndex(items: rows)
        let matches = Self.matches(of: old.query, in: index, options: old.options, wordMatch: old.wordMatch)
        var state = old
        state.index = index
        state.matches = matches
        state.rowIds = rowIds(of: matches, in: index)
        if let current = old.current, current < old.matches.count, !matches.isEmpty {
            let location = old.matches[current].location
            state.current = matches.firstIndex { $0.location >= location } ?? matches.count - 1
        } else {
            state.current = matches.isEmpty ? nil : state.current.map { min($0, matches.count - 1) }
        }
        findState = state
        findInteractionStorage?.updateResultCount()
        return old.rowIds.union(state.rowIds)
    }

    // MARK: - Scrolling

    /// Scrolls the current match into view.
    func revealCurrentFindResult() {
        guard let state = findState, let current = state.current, current < state.matches.count,
              let piece = state.index.piece(containing: state.matches[current].location),
              piece.row < rows.count,
              let path = dataSource.indexPath(for: rows[piece.row].id),
              let local = state.index.localRange(state.matches[current], in: piece)
        else { return }
        collectionView.layoutIfNeeded()
        if !isRowFullyVisible(path) {
            // Measured as it comes into view, so place it twice.
            for _ in 0..<2 {
                collectionView.scrollToItem(at: path, at: .centeredVertically, animated: false)
                collectionView.layoutIfNeeded()
            }
        }
        guard let cell = collectionView.cellForItem(at: path) else { return }
        let rect: CGRect?
        switch cell {
        case let cell as SumiTextCell: rect = cell.findRect(of: local, cell: piece.cell)
        case let cell as SumiCodeCell: rect = cell.findRect(of: local, cell: piece.cell)
        case let cell as SumiTableCell: rect = cell.findRect(of: local, cell: piece.cell)
        case let cell as SumiDiagramCell: rect = cell.findRect(of: local, cell: piece.cell)
        default: rect = nil
        }
        guard let rect else { return }
        let target = cell.contentView.convert(rect, to: collectionView)
        let margin = min(48, collectionView.bounds.height / 4)
        collectionView.scrollRectToVisible(target.insetBy(dx: 0, dy: -margin), animated: false)
    }

    private func isRowFullyVisible(_ path: IndexPath) -> Bool {
        guard let frame = collectionView.layoutAttributesForItem(at: path)?.frame else { return false }
        let visible = collectionView.bounds.inset(by: collectionView.adjustedContentInset)
        return visible.contains(frame)
    }
}

/// Hands the find navigator a session over the document.
final class SumiFindController: NSObject, UIFindInteractionDelegate {
    private weak var view: SumiDocumentView?

    init(view: SumiDocumentView) {
        self.view = view
    }

    func findInteraction(_ interaction: UIFindInteraction, sessionFor view: UIView) -> UIFindSession? {
        guard let document = self.view else { return nil }
        return SumiFindSession(view: document)
    }

    func findInteraction(_ interaction: UIFindInteraction, didEnd session: UIFindSession) {
        view?.endFind()
    }
}

/// The find navigator's session: searches the document and steps through
/// the matches.
final class SumiFindSession: UIFindSession {
    private weak var view: SumiDocumentView?

    init(view: SumiDocumentView) {
        self.view = view
        super.init()
    }

    override var resultCount: Int { view?.findResults.count ?? 0 }

    override var highlightedResultIndex: Int { view?.currentFindResult ?? NSNotFound }

    override func performSearch(query: String, options: UITextSearchOptions?) {
        let compare = options?.stringCompareOptions ?? [.caseInsensitive]
        let wordMatch: SumiFindWordMatch
        switch options?.wordMatchMethod {
        case .some(.startsWith): wordMatch = .startsWith
        case .some(.fullWord): wordMatch = .fullWord
        default: wordMatch = .contains
        }
        view?.performFind(query, options: compare, wordMatch: wordMatch)
    }

    override func highlightNextResult(in direction: UITextStorageDirection) {
        view?.showNextFindResult(forward: direction == .forward)
    }

    override func invalidateFoundResults() {
        view?.endFind()
    }
}
#endif
