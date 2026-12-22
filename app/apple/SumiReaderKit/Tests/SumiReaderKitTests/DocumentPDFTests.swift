import PDFKit
@testable import SumiReaderKit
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

    #if canImport(AppKit) && !canImport(UIKit)
    func testPutsDiagramsInAsImages() throws {
        let figure = "<figure class=\"diagram\"><svg xmlns=\"http://www.w3.org/2000/svg\" width=\"60\" height=\"40\">"
            + "<rect width=\"60\" height=\"40\" fill=\"#f00\"/></svg></figure>"
        let page = "<html><body><p>Before</p>\(figure)<p>Between</p>\(figure)<p>After</p></body></html>"
        let (html, svgs) = DocumentPDF.takeDiagrams(from: page)
        XCTAssertEqual(svgs.count, 2)
        XCTAssertFalse(html.contains("<svg"))
        XCTAssertTrue(html.contains("<p>Between</p>"))

        let image = NSImage(size: NSSize(width: 900, height: 300), flipped: true) { rect in
            NSColor.red.setFill()
            rect.fill()
            return true
        }
        let pdf = try XCTUnwrap(PDFDocument(data: DocumentPDF.make(html: page, diagrams: [image, image])))
        let first = try XCTUnwrap(pdf.page(at: 0))
        let text = try XCTUnwrap(pdf.string)
        XCTAssertTrue(text.contains("Before") && text.contains("Between") && text.contains("After"), text)
        XCTAssertFalse(text.contains("diagram-0"), text)

        // Red across the width of the page, and no wider.
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 612, pixelsHigh: 792, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        let context = try XCTUnwrap(bitmap.flatMap { NSGraphicsContext(bitmapImageRep: $0) })
        context.cgContext.setFillColor(CGColor(gray: 1, alpha: 1))
        context.cgContext.fill(CGRect(x: 0, y: 0, width: 612, height: 792))
        first.draw(with: .mediaBox, to: context.cgContext)
        var columns = Set<Int>()
        for y in 0..<792 {
            for x in 0..<612 {
                guard let color = bitmap?.colorAt(x: x, y: y) else { continue }
                if color.redComponent > 0.8, color.greenComponent < 0.3 { columns.insert(x) }
            }
        }
        XCTAssertGreaterThan(columns.count, 450)
        XCTAssertGreaterThanOrEqual(columns.min() ?? 0, 52)
        XCTAssertLessThanOrEqual(columns.max() ?? 0, 560)
    }
    #endif
}
