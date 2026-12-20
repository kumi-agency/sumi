import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// A GFM table, ready to lay out: one attributed string per cell, with
/// column widths that adapt to the space available.
///
/// Columns take the width their content needs when the table fits. When it
/// does not, columns with long text wrap first, down to their longest word;
/// past that the table keeps its width and scrolls horizontally. A single
/// column is never wider than ``SumiTheme/tableMaxColumnWidth``.
///
/// Shared by the UIKit and AppKit views. Not thread safe: lay it out from the
/// main thread.
public final class SumiTable {
    /// Cell frames and sizes for one available width.
    public struct Layout: Equatable {
        /// The width the layout was made for.
        public let availableWidth: CGFloat
        /// Width of each column, padding included.
        public let columnWidths: [CGFloat]
        /// Height of each row, padding included. The first row is the header.
        public let rowHeights: [CGFloat]
        /// Horizontal and vertical padding inside each cell.
        public let cellInsets: CGSize

        /// The size of the whole table. Wider than ``availableWidth`` when
        /// the table scrolls horizontally.
        public var size: CGSize {
            CGSize(width: columnWidths.reduce(0, +), height: rowHeights.reduce(0, +))
        }

        /// The frame of a cell, padding included, from the table's top left.
        public func cellFrame(row: Int, column: Int) -> CGRect {
            let x = columnWidths[..<column].reduce(0, +)
            let y = rowHeights[..<row].reduce(0, +)
            return CGRect(x: x, y: y, width: columnWidths[column], height: rowHeights[row])
        }

        /// The frame of a cell's text, from the table's top left.
        public func textFrame(row: Int, column: Int) -> CGRect {
            cellFrame(row: row, column: column).insetBy(dx: cellInsets.width, dy: cellInsets.height)
        }
    }

    /// Number of columns.
    public let columnCount: Int
    /// Alignment of each column.
    public let alignments: [Alignment]
    /// The cells to show, row by row; the first row is the header. Every row
    /// has ``columnCount`` cells, with empty strings for missing ones.
    public let rows: [[NSAttributedString]]

    private let measured: [[NSAttributedString]]
    private let cellInsets: CGSize
    private let maxColumnWidth: CGFloat
    private let emptyLineHeight: CGFloat
    private var natural: [CGFloat]?
    private var minimum: [CGFloat]?
    private var cached: Layout?

    /// Builds the cells of a table block with `theme`.
    ///
    /// `resolveColor` resolves the colors of formulas, see
    /// ``SumiAttributedText/make(_:font:color:theme:resolveColor:)``.
    public init(
        alignments: [Alignment], header: [StyledText], rows: [TableRow], theme: SumiTheme,
        resolveColor: (PlatformColor) -> CGColor = { $0.cgColor }
    ) {
        let source = [header] + rows.map(\.cells)
        let columns = max(alignments.count, source.map(\.count).max() ?? 0)
        columnCount = columns
        self.alignments = (0..<columns).map { $0 < alignments.count ? alignments[$0] : .none }
        cellInsets = theme.tableCellInsets
        maxColumnWidth = theme.tableMaxColumnWidth
        let font = theme.bodyFont
        emptyLineHeight = ceil(font.ascender - font.descender + font.leading)

        let headerFont = font.sumiAdding(bold: true, italic: false)
        var measured: [[NSAttributedString]] = []
        var shown: [[NSAttributedString]] = []
        for (r, row) in source.enumerated() {
            var plainRow: [NSAttributedString] = []
            var shownRow: [NSAttributedString] = []
            for c in 0..<columns {
                let cell = c < row.count ? row[c] : StyledText(raw: "", spans: [])
                let text = SumiAttributedText.make(
                    cell, font: r == 0 ? headerFont : font, color: theme.textColor, theme: theme,
                    resolveColor: resolveColor)
                let all = NSRange(location: 0, length: text.length)
                // Measure with the same line spacing that is drawn, but with
                // natural alignment so one-line widths are not padded.
                let plain = NSMutableAttributedString(attributedString: text)
                let spacing = NSMutableParagraphStyle()
                spacing.lineSpacing = theme.lineSpacing
                plain.addAttribute(.paragraphStyle, value: spacing, range: all)
                plainRow.append(plain)
                let aligned = NSMutableAttributedString(attributedString: text)
                let paragraph = NSMutableParagraphStyle()
                paragraph.lineSpacing = theme.lineSpacing
                paragraph.alignment = Self.textAlignment(self.alignments[c])
                aligned.addAttribute(.paragraphStyle, value: paragraph, range: all)
                shownRow.append(aligned)
            }
            measured.append(plainRow)
            shown.append(shownRow)
        }
        self.measured = measured
        self.rows = shown
    }

    /// The layout for `width`, cached until the width changes.
    public func layout(width: CGFloat, measurer: SumiTextMeasurer = .main) -> Layout {
        if let cached, abs(cached.availableWidth - width) < 0.5 { return cached }
        let pad = 2 * cellInsets.width
        if natural == nil {
            natural = column { measurer.size(of: $0, width: nil).width + pad }
            minimum = column { Self.longestWord(in: $0) + pad }
        }
        let widths = Self.columnWidths(
            natural: natural ?? [],
            minimum: minimum ?? [],
            available: width,
            maxColumn: maxColumnWidth + pad
        )
        let heights = measured.map { row in
            var height: CGFloat = 0
            for (c, cell) in row.enumerated() {
                let text = cell.length == 0
                    ? emptyLineHeight
                    : measurer.size(of: cell, width: max(1, widths[c] - pad)).height
                height = max(height, text)
            }
            return height + 2 * cellInsets.height
        }
        let layout = Layout(availableWidth: width, columnWidths: widths, rowHeights: heights, cellInsets: cellInsets)
        cached = layout
        return layout
    }

    /// Column widths for content of the given natural (one line) and minimum
    /// (longest word) widths.
    ///
    /// Columns are capped at `maxColumn`. If the capped widths fit in
    /// `available` they are used as they are. Otherwise each column gives up
    /// space in proportion to how much it can shrink, down to its minimum;
    /// if even the minimums do not fit, the minimums are used and the table
    /// is wider than `available`.
    public static func columnWidths(
        natural: [CGFloat],
        minimum: [CGFloat],
        available: CGFloat,
        maxColumn: CGFloat
    ) -> [CGFloat] {
        let low = zip(natural, minimum).map { min($1, $0, maxColumn) }
        let high = zip(natural, low).map { max(min($0, maxColumn), $1) }
        let total = high.reduce(0, +)
        if total <= available { return high.map { ceil($0) } }
        let floor = low.reduce(0, +)
        if floor >= available { return low.map { ceil($0) } }
        let excess = total - available
        let slack = total - floor
        return zip(high, low).map { high, low in
            (high - excess * (high - low) / slack).rounded(.down)
        }
    }

    private func column(_ width: (NSAttributedString) -> CGFloat) -> [CGFloat] {
        var result = [CGFloat](repeating: 0, count: columnCount)
        for row in measured {
            for (c, cell) in row.enumerated() where cell.length > 0 {
                result[c] = max(result[c], width(cell))
            }
        }
        return result
    }

    /// The width of the widest word, which text cannot be narrower than
    /// without breaking inside a word.
    private static func longestWord(in text: NSAttributedString) -> CGFloat {
        let string = text.string as NSString
        var widest: CGFloat = 0
        string.enumerateSubstrings(
            in: NSRange(location: 0, length: string.length),
            options: [.byWords, .substringNotRequired]
        ) { _, range, enclosing, _ in
            // Keep punctuation that follows the word on the same line.
            var end = range.location + range.length
            let limit = enclosing.location + enclosing.length
            while end < limit, let scalar = UnicodeScalar(string.character(at: end)),
                  !CharacterSet.whitespacesAndNewlines.contains(scalar) {
                end += 1
            }
            let word = text.attributedSubstring(from: NSRange(location: range.location, length: end - range.location))
            let width = word.boundingRect(
                with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin], context: nil
            ).width
            widest = max(widest, ceil(width))
        }
        return widest
    }

    private static func textAlignment(_ alignment: Alignment) -> NSTextAlignment {
        switch alignment {
        case .none: return .natural
        case .left: return .left
        case .center: return .center
        case .right: return .right
        }
    }
}
