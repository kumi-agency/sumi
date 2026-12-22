import SumiCore
import SumiReaderKit
import SwiftUI
import UniformTypeIdentifiers

/// Export to HTML and PDF (SumiApp Pro): the document as one HTML page made
/// by Sumi, with highlighted code and anchors on its headings, or that page
/// laid out on paper.
enum ExportFormat: String, CaseIterable, Identifiable {
    case html
    case pdf

    var id: Self { self }

    var contentType: UTType {
        switch self {
        case .html: return .html
        case .pdf: return .pdf
        }
    }

    var menuTitle: String {
        switch self {
        case .html: return "Export as HTML…"
        case .pdf: return "Export as PDF…"
        }
    }

    var systemImage: String {
        switch self {
        case .html: return "chevron.left.forwardslash.chevron.right"
        case .pdf: return "doc.richtext"
        }
    }

    /// The file's contents. Images keep their links, relative to the
    /// document, so an HTML file saved next to the document shows them.
    @MainActor
    func data(markdown: String, title: String) throws -> Data {
        switch self {
        case .html:
            return Data(renderHtml(markdown: markdown, title: title).utf8)
        case .pdf:
            let html = renderHtml(markdown: markdown, title: title, forPrint: true)
            #if os(macOS)
            return try DocumentPDF.make(html: html, diagrams: Self.diagrams(in: markdown))
            #else
            return try DocumentPDF.make(html: html)
            #endif
        }
    }

    #if os(macOS)
    /// The diagrams that `renderHtml` draws in the page, in order.
    private static func diagrams(in markdown: String) -> [NSImage] {
        // The colors of the exported page.
        let palette = DiagramPalette(
            text: 0x1F23_28FF, secondaryText: 0x5963_6EFF, background: 0xFFFF_FFFF, accent: 0x0969_DAFF,
            line: 0xD1D9_E0FF
        )
        return parse(markdown: markdown, options: ReaderTheme.parseOptions).blocks.compactMap { block in
            guard block.kind == .diagram else { return nil }
            return try? SumiDiagram.cached(source: block.text.raw, palette: palette).get().image(scale: 0.8)
        }
    }
    #endif

    /// The exported file's name: the document's, with this format's
    /// extension.
    func fileName(for title: String) -> String {
        "\(title).\(rawValue)"
    }
}

/// An exported file, for SwiftUI's file exporter.
struct ExportedFile: FileDocument {
    static var readableContentTypes: [UTType] { [.html, .pdf] }

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
