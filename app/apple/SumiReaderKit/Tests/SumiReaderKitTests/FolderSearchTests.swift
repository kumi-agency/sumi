import Foundation
import SumiReaderKit
import XCTest

final class FolderSearchTests: XCTestCase {
    private func piece(_ text: String, block: UInt64 = 1, heading: String? = nil) -> SearchPiece {
        SearchPiece(blockId: block, text: text, heading: heading)
    }

    private func matched(_ hit: SearchHit) -> String {
        (hit.snippet as NSString).substring(with: hit.match)
    }

    func testFindsWordsIgnoringCaseAndAccents() {
        let pieces = [
            piece("The Café opens at nine.", block: 1, heading: "Hours"),
            piece("A cafe in the park.", block: 2, heading: "Places"),
            piece("No match here.", block: 3),
        ]
        let (hits, count) = FolderSearch.search("CAFE", in: pieces)
        XCTAssertEqual(count, 2)
        XCTAssertEqual(hits.map(\.blockId), [1, 2])
        XCTAssertEqual(hits.map(\.heading), ["Hours", "Places"])
        XCTAssertEqual(hits.map(matched), ["Café", "cafe"])
        XCTAssertEqual(hits.map(\.index), [0, 1])
    }

    func testFindsEveryMatchInAPiece() {
        let (hits, count) = FolderSearch.search("ab", in: [piece("ab ab ab")])
        XCTAssertEqual(count, 3)
        XCTAssertEqual(hits.map(\.match.location), [0, 3, 6])
    }

    func testListsAFewHitsAndCountsTheRest() {
        let pieces = (0..<10).map { piece("word \($0)", block: UInt64($0)) }
        let (hits, count) = FolderSearch.search("word", in: pieces, hitLimit: 3, countLimit: 7)
        XCTAssertEqual(hits.count, 3)
        XCTAssertEqual(count, 7)
    }

    func testIgnoresQueriesThatAreTooShort() {
        XCTAssertNil(FolderSearch.normalized(" a "))
        XCTAssertEqual(FolderSearch.normalized("  go  "), "go")
        XCTAssertEqual(FolderSearch.search("a", in: [piece("a a a")]).count, 0)
    }

    func testAMatchDoesNotRunFromOnePieceIntoTheNext() {
        XCTAssertEqual(FolderSearch.search("endstart", in: [piece("the end"), piece("start here")]).count, 0)
    }

    func testCutsLongTextAtWordsAroundTheMatch() {
        let text = String(repeating: "lorem ipsum ", count: 20) + "needle" + String(repeating: " dolor sit", count: 20)
        let (hits, _) = FolderSearch.search("needle", in: [piece(text)])
        let hit = try! XCTUnwrap(hits.first)
        XCTAssertTrue(hit.snippet.hasPrefix("…"))
        XCTAssertTrue(hit.snippet.hasSuffix("…"))
        XCTAssertEqual(matched(hit), "needle")
        // Whole words only, besides the ellipses.
        let words = hit.snippet.trimmingCharacters(in: CharacterSet(charactersIn: "…")).split(separator: " ")
        XCTAssertTrue(words.allSatisfy { ["lorem", "ipsum", "needle", "dolor", "sit"].contains(String($0)) }, hit.snippet)
        XCTAssertLessThanOrEqual((hit.snippet as NSString).length, 40 + 6 + 80 + 2)
    }

    func testKeepsToTheLineOfTheMatchInCode() {
        let code = "let a = 1\nlet needle = 2\nlet b = 3"
        let (hits, _) = FolderSearch.search("needle", in: [piece(code)])
        XCTAssertEqual(hits.first?.snippet, "let needle = 2")
        XCTAssertEqual(hits.first.map(matched), "needle")
    }

    func testShortTextIsShownWhole() {
        let (hits, _) = FolderSearch.search("two", in: [piece("one two three")])
        XCTAssertEqual(hits.first?.snippet, "one two three")
        XCTAssertEqual(hits.first?.match, NSRange(location: 4, length: 3))
    }

    func testKeepsCharactersOutsideTheBasicPlaneWhole() {
        let text = String(repeating: "😀", count: 30) + " target"
        let (hits, _) = FolderSearch.search("target", in: [piece(text)])
        let hit = try! XCTUnwrap(hits.first)
        XCTAssertEqual(matched(hit), "target")
        XCTAssertFalse(hit.snippet.unicodeScalars.contains { $0.properties.generalCategory == .surrogate })
    }
}
