import Foundation
import SumiCore
import XCTest

final class SumiTextIndexTests: XCTestCase {
    private let markdown = """
    # Find me

    A paragraph about a needle, and 中文 with 👩‍👩‍👧.

    - a list item with a needle

    ```swift
    let needle = 1
    ```

    ---

    | Name | Needle |
    |------|--------|
    | one  | needle in a cell |

    Last needle.
    """

    private func index() -> (SumiTextIndex, [SumiItem]) {
        let items = SumiRenderer().items(for: parse(markdown: markdown, options: nil).blocks)
        return (SumiTextIndex(items: items), items)
    }

    func testPiecesFollowRowsAndTableCells() throws {
        let (index, items) = index()
        XCTAssertEqual(index.rowCount, items.count)
        let texts = index.pieces.map { $0.text.string.trimmingCharacters(in: .whitespacesAndNewlines) }
        XCTAssertEqual(texts, [
            "Find me",
            "A paragraph about a needle, and 中文 with 👩‍👩‍👧.",
            "a list item with a needle",
            "let needle = 1",
            "Name", "Needle", "one", "needle in a cell",
            "Last needle.",
        ])
        // The rule has no piece; the table's cells are counted row by row.
        let rule = try XCTUnwrap(items.firstIndex { $0.kind == .rule })
        XCTAssertTrue(index.pieces(inRows: rule..<rule + 1).isEmpty)
        let table = try XCTUnwrap(items.firstIndex { $0.kind == .table })
        XCTAssertEqual(index.pieces(inRows: table..<table + 1).map(\.cell), [0, 1, 2, 3])
        XCTAssertEqual(index.piece(row: table, cell: 3)?.text.string, "needle in a cell")
        XCTAssertNil(index.piece(row: rule, cell: 0))

        // Pieces follow each other in UTF-16 units.
        var location = 0
        for piece in index.pieces {
            XCTAssertEqual(piece.location, location)
            location += (piece.text.string as NSString).length
        }
        XCTAssertEqual(index.length, location)
    }

    func testLocationsFindTheirPiece() {
        let (index, _) = index()
        for (number, piece) in index.pieces.enumerated() {
            XCTAssertEqual(index.pieceIndex(containing: piece.location), number)
            XCTAssertEqual(index.pieceIndex(containing: NSMaxRange(piece.range) - 1), number)
        }
        XCTAssertNil(index.pieceIndex(containing: -1))
        XCTAssertNil(index.pieceIndex(containing: index.length))
        XCTAssertNil(SumiTextIndex().pieceIndex(containing: 0))
        XCTAssertEqual(SumiTextIndex().length, 0)
    }

    func testMatchesStayWithinOnePiece() {
        let (index, _) = index()
        let matches = index.ranges(of: "needle")
        XCTAssertEqual(matches.count, 6)
        for match in matches {
            let piece = index.piece(containing: match.location)
            XCTAssertNotNil(piece)
            if let piece {
                XCTAssertEqual(index.localRange(match, in: piece).map { (piece.text.string as NSString).substring(with: $0).lowercased() }, "needle")
            }
        }
        // "Find me" and "a paragraph" are next to each other in the string
        // but in different blocks.
        XCTAssertTrue(index.ranges(of: "meA").isEmpty)
        XCTAssertTrue(index.ranges(of: "NeedleOne").isEmpty)
        XCTAssertEqual(index.ranges(of: "中文").count, 1)
    }

    func testDiagramLabelsArePieces() throws {
        let options = ParseOptions(softBreak: .space, diagrams: true)
        let blocks = parse(markdown: "One.\n\n```mermaid\npie\n  \"Tea\" : 3\n  \"Coffee\" : 2\n```\n\nTwo.\n", options: options).blocks
        let items = SumiRenderer().items(for: blocks)
        let index = SumiTextIndex(items: items)
        let match = try XCTUnwrap(index.ranges(of: "coffee").first)
        let piece = try XCTUnwrap(index.piece(containing: match.location))
        XCTAssertEqual(piece.row, 1)
        XCTAssertEqual(items[1].diagram?.texts[piece.cell].string.contains("Coffee"), true)
        XCTAssertEqual(index.ranges(of: "pie\n").count, 0, "the source is not shown")
        XCTAssertEqual(index.ranges(of: "Two").count, 1)
    }
}
