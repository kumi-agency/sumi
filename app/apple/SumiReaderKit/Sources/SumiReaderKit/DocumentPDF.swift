import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// PDF export (SumiApp Pro): an HTML page, as the app exports it, laid out
/// on pages by the system's own print system.
public enum DocumentPDF {
    /// US Letter, in points; the system's print settings pick the paper
    /// when printing, this is only for files.
    public static let letter = CGSize(width: 612, height: 792)
    /// The margin on each side, in points.
    public static let margin: CGFloat = 54

    public enum Failure: Error {
        /// The system could not read the page or lay it out.
        case layout
    }

    #if canImport(UIKit)
    /// A PDF of `html` on pages of `pageSize`.
    @MainActor
    public static func make(html: String, pageSize: CGSize = letter) throws -> Data {
        let renderer = UIPrintPageRenderer()
        renderer.addPrintFormatter(UIMarkupTextPrintFormatter(markupText: html), startingAtPageAt: 0)
        let paper = CGRect(origin: .zero, size: pageSize)
        // The renderer has no setters for these; key-value coding is the
        // documented way to set them for a PDF.
        renderer.setValue(NSValue(cgRect: paper), forKey: "paperRect")
        renderer.setValue(NSValue(cgRect: paper.insetBy(dx: margin, dy: margin)), forKey: "printableRect")
        let data = NSMutableData()
        UIGraphicsBeginPDFContextToData(data, paper, nil)
        let pages = renderer.numberOfPages
        renderer.prepare(forDrawingPages: NSRange(location: 0, length: pages))
        for page in 0..<pages {
            UIGraphicsBeginPDFPage()
            renderer.drawPage(at: page, in: UIGraphicsGetPDFContextBounds())
        }
        UIGraphicsEndPDFContext()
        guard pages > 0 else { throw Failure.layout }
        return data as Data
    }
    #elseif canImport(AppKit)
    /// A PDF of `html` on pages of `pageSize`.
    @MainActor
    public static func make(html: String, pageSize: CGSize = letter) throws -> Data {
        guard let text = NSAttributedString(
            html: Data(html.utf8),
            options: [.characterEncoding: String.Encoding.utf8.rawValue],
            documentAttributes: nil
        ) else { throw Failure.layout }

        let width = pageSize.width - 2 * margin
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: pageSize.height))
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.isVerticallyResizable = true
        view.drawsBackground = false
        view.textStorage?.setAttributedString(text)
        view.sizeToFit()

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        let info = NSPrintInfo(dictionary: [.jobSavingURL: url])
        info.jobDisposition = .save
        info.paperSize = pageSize
        info.topMargin = margin
        info.bottomMargin = margin
        info.leftMargin = margin
        info.rightMargin = margin
        info.horizontalPagination = .clip
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        let operation = NSPrintOperation(view: view, printInfo: info)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        guard operation.run() else { throw Failure.layout }
        return try Data(contentsOf: url)
    }
    #endif
}
