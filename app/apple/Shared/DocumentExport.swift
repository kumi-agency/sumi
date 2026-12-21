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
            return try DocumentPDF.make(html: renderHtml(markdown: markdown, title: title, forPrint: true))
        }
    }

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
