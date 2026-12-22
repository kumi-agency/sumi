import Foundation

/// The searchable text of a rendered document, seen as one string.
///
/// The string is made of pieces, in the order they are shown: the text of
/// each text and code row, the text of each cell of a table row, row by row,
/// and the labels of a diagram. Image rows and rules have no piece. Search for matches within one
/// piece at a time, so that a match never runs from one block or cell into
/// the next.
///
/// Locations and lengths count UTF-16 code units, as `NSString` does. An
/// index is a snapshot: its pieces are immutable, so it can be read from any
/// thread.
public final class SumiTextIndex: @unchecked Sendable {
    /// One piece of the string: the text shown by one text view, or one
    /// label of a diagram.
    public struct Piece {
        /// The row of the item in the rendered rows.
        public let row: Int
        /// The cell of a table row, counted row by row from the header, or
        /// the label of a diagram; 0 for other rows.
        public let cell: Int
        /// Where the piece starts in the whole string.
        public let location: Int
        /// The text, as shown.
        public let text: NSAttributedString

        public var length: Int { text.length }
        /// The range of the piece in the whole string.
        public var range: NSRange { NSRange(location: location, length: length) }
    }

    /// The pieces, in order. Empty texts have no piece.
    public let pieces: [Piece]
    /// The length of the whole string.
    public let length: Int
    /// The number of rows the index was built from.
    public var rowCount: Int { rowStarts.count - 1 }
    /// For each row, the index of its first piece, or of the next row's
    /// first piece when it has none; one more entry for the end.
    private let rowStarts: [Int]

    /// An index with no text.
    public convenience init() {
        self.init(items: [])
    }

    /// The index of `items`, the rows of a rendered document.
    public init(items: [SumiItem]) {
        var pieces: [Piece] = []
        var rowStarts: [Int] = []
        rowStarts.reserveCapacity(items.count + 1)
        var location = 0
        for (row, item) in items.enumerated() {
            rowStarts.append(pieces.count)
            for (cell, text) in Self.texts(of: item).enumerated() where text.length > 0 {
                pieces.append(Piece(row: row, cell: cell, location: location, text: text))
                location += text.length
            }
        }
        rowStarts.append(pieces.count)
        self.pieces = pieces
        self.rowStarts = rowStarts
        length = location
    }

    /// The texts of `item` that can be searched, one per text view or label.
    public static func texts(of item: SumiItem) -> [NSAttributedString] {
        switch item.kind {
        case .text, .code:
            return [item.text]
        case .table:
            return item.table?.rows.flatMap { $0 } ?? []
        case .diagram:
            return item.diagram?.texts ?? []
        case .image, .rule:
            return []
        }
    }

    /// The index in ``pieces`` of the piece that holds the character at
    /// `location`, or `nil` when `location` is not in the string.
    public func pieceIndex(containing location: Int) -> Int? {
        guard location >= 0, location < length else { return nil }
        var low = 0
        var high = pieces.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if pieces[middle].location <= location {
                low = middle
            } else {
                high = middle - 1
            }
        }
        return low
    }

    /// The piece that holds the character at `location`.
    public func piece(containing location: Int) -> Piece? {
        pieceIndex(containing: location).map { pieces[$0] }
    }

    /// The piece of `cell` in `row`, if it has text.
    public func piece(row: Int, cell: Int) -> Piece? {
        guard row >= 0, row + 1 < rowStarts.count else { return nil }
        return pieces[rowStarts[row]..<rowStarts[row + 1]].first { $0.cell == cell }
    }

    /// The pieces of the rows in `rows`.
    public func pieces(inRows rows: Range<Int>) -> ArraySlice<Piece> {
        guard !rowStarts.isEmpty else { return [] }
        let last = rowStarts.count - 1
        let lower = min(max(rows.lowerBound, 0), last)
        let upper = min(max(rows.upperBound, lower), last)
        return pieces[rowStarts[lower]..<rowStarts[upper]]
    }

    /// `range` as a range in `piece`'s text, or `nil` when it does not lie
    /// within that piece.
    public func localRange(_ range: NSRange, in piece: Piece) -> NSRange? {
        guard range.location >= piece.location, NSMaxRange(range) <= NSMaxRange(piece.range) else { return nil }
        return NSRange(location: range.location - piece.location, length: range.length)
    }

    /// The ranges of the matches of `string` in the whole string, case
    /// insensitively, found piece by piece. Meant for tests and simple
    /// searches; the find bar does its own matching.
    public func ranges(of string: String, options: NSString.CompareOptions = [.caseInsensitive]) -> [NSRange] {
        guard !string.isEmpty else { return [] }
        var result: [NSRange] = []
        for piece in pieces {
            let text = piece.text.string as NSString
            var search = NSRange(location: 0, length: text.length)
            while search.length > 0 {
                let found = text.range(of: string, options: options, range: search)
                guard found.location != NSNotFound, found.length > 0 else { break }
                result.append(NSRange(location: piece.location + found.location, length: found.length))
                let next = NSMaxRange(found)
                search = NSRange(location: next, length: text.length - next)
            }
        }
        return result
    }
}
