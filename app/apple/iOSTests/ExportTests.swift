import PDFKit
import XCTest
@testable import SumiApp

/// Export to HTML and PDF, as the app makes the files.
@MainActor
final class ExportTests: XCTestCase {
    private let markdown = "# Title\n\nSome *text* and $x^2$.\n\n```swift\nlet answer = 42\n```\n\n| A | B |\n|---|---|\n| 1 | 2 |\n"

    func testExportsOneHTMLPage() throws {
        let html = String(decoding: try ExportFormat.html.data(markdown: markdown, title: "Notes"), as: UTF8.self)
        XCTAssertTrue(html.hasPrefix("<!DOCTYPE html>"))
        XCTAssertTrue(html.contains("<title>Notes</title>"))
        XCTAssertTrue(html.contains(#"<h1 id="title">Title</h1>"#))
        XCTAssertTrue(html.contains(#"<span class="tok-keyword">let</span>"#), html)
        XCTAssertTrue(html.contains(#"<span class="math math-inline">\(x^2\)</span>"#))
        XCTAssertTrue(html.contains("prefers-color-scheme: dark"), "the page follows dark mode on screen")
    }

    func testExportsAPDF() throws {
        let pdf = try XCTUnwrap(PDFDocument(data: ExportFormat.pdf.data(markdown: markdown, title: "Notes")))
        XCTAssertGreaterThanOrEqual(pdf.pageCount, 1)
        let text = try XCTUnwrap(pdf.string)
        XCTAssertTrue(text.contains("Title"), text)
        XCTAssertTrue(text.contains("let answer = 42"), text)
    }

    func testExportsDiagrams() throws {
        let markdown = "Before\n\n```mermaid\nflowchart LR\n  A[Kettle] --> B[Teapot]\n```\n\nAfter\n"
        let html = String(decoding: try ExportFormat.html.data(markdown: markdown, title: "Tea"), as: UTF8.self)
        XCTAssertTrue(html.contains("<figure class=\"diagram\">"))
        XCTAssertTrue(html.contains(">Kettle</text>"))
        let pdf = try XCTUnwrap(PDFDocument(data: ExportFormat.pdf.data(markdown: markdown, title: "Tea")))
        let text = try XCTUnwrap(pdf.string)
        XCTAssertTrue(text.contains("Kettle") && text.contains("Teapot"), text)
        XCTAssertFalse(text.contains("flowchart"), "drawn, not shown as code: \(text)")
    }

    func testNamesTheFileAfterTheDocument() {
        XCTAssertEqual(ExportFormat.html.fileName(for: "Guide"), "Guide.html")
        XCTAssertEqual(ExportFormat.pdf.fileName(for: "Guide"), "Guide.pdf")
        XCTAssertEqual(ReaderModel(text: "x", fileURL: URL(fileURLWithPath: "/tmp/My notes.md")).title, "My notes")
    }
}
