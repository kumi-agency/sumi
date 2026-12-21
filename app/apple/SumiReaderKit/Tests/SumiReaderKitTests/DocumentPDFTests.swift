import PDFKit
import SumiReaderKit
import XCTest

@MainActor
final class DocumentPDFTests: XCTestCase {
    private let html = "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><title>T</title>"
        + "<style>body { font: 14px serif; } pre { background: #eee; }</style></head><body>"
        + "<h1>Export title</h1>"
        + String(repeating: "<p>Some paragraph text, long enough to wrap onto a second line of the page.</p>", count: 120)
        + "<pre><code>let code = 1</code></pre><p>Last words, 終わり.</p></body></html>"

    func testLaysOutAPageOnPagesWithItsText() throws {
        let data = try DocumentPDF.make(html: html)
        let pdf = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertGreaterThan(pdf.pageCount, 1, "a long page takes more than one sheet")
        let size = try XCTUnwrap(pdf.page(at: 0)).bounds(for: .mediaBox).size
        XCTAssertEqual(size.width, DocumentPDF.letter.width, accuracy: 1)
        XCTAssertEqual(size.height, DocumentPDF.letter.height, accuracy: 1)
        let text = try XCTUnwrap(pdf.string)
        XCTAssertTrue(text.contains("Export title"), text.prefix(200).description)
        XCTAssertTrue(text.contains("let code = 1"))
        XCTAssertTrue(text.contains("終わり"))
    }

    func testTakesAPaperSize() throws {
        let a4 = CGSize(width: 595, height: 842)
        let pdf = try XCTUnwrap(PDFDocument(data: DocumentPDF.make(html: html, pageSize: a4)))
        let size = try XCTUnwrap(pdf.page(at: 0)).bounds(for: .mediaBox).size
        XCTAssertEqual(size.width, a4.width, accuracy: 1)
        XCTAssertEqual(size.height, a4.height, accuracy: 1)
    }
}
