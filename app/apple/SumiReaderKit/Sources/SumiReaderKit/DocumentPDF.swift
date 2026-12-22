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
    ///
    /// The text system reads the page, and it leaves out inline SVG, so the
    /// diagrams are put in as images: the `diagrams`, in order, or their
    /// SVG when there are not as many as in the page.
    @MainActor
    public static func make(html: String, pageSize: CGSize = letter, diagrams: [NSImage] = []) throws -> Data {
        let (page, svgs) = takeDiagrams(from: html)
        guard let text = NSMutableAttributedString(
            html: Data(page.utf8),
            options: [.characterEncoding: String.Encoding.utf8.rawValue],
            documentAttributes: nil
        ) else { throw Failure.layout }

        let width = pageSize.width - 2 * margin
        let images = diagrams.count == svgs.count ? diagrams : svgs.map { NSImage(data: Data($0.utf8)) ?? NSImage() }
        for (n, image) in images.enumerated() {
            insert(image, at: placeholder(n), in: text, fitting: CGSize(width: width, height: pageSize.height - 2 * margin))
        }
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

    /// Stands for diagram `n` while the text system reads the page.
    private static func placeholder(_ n: Int) -> String { "\u{E000}diagram-\(n)\u{E001}" }

    /// `html` with a paragraph in place of each diagram, and the diagrams'
    /// SVG.
    static func takeDiagrams(from html: String) -> (html: String, svgs: [String]) {
        var page = ""
        var svgs: [String] = []
        var rest = html[...]
        while let start = rest.range(of: "<figure class=\"diagram\">"),
              let end = rest.range(of: "</figure>", range: start.upperBound..<rest.endIndex) {
            page += rest[..<start.lowerBound]
            page += "<p>\(placeholder(svgs.count))</p>"
            svgs.append(String(rest[start.upperBound..<end.lowerBound]))
            rest = rest[end.upperBound...]
        }
        return (page + rest, svgs)
    }

    /// Replaces `placeholder` with `image`, centered and small enough for
    /// one page.
    private static func insert(
        _ image: NSImage, at placeholder: String, in text: NSMutableAttributedString, fitting room: CGSize
    ) {
        let range = (text.string as NSString).range(of: placeholder)
        guard range.location != NSNotFound else { return }
        let size = image.size
        // Room for the line's own leading.
        let scale = min(1, room.width / max(size.width, 1), (room.height - 24) / max(size.height, 1))
        let attachment = NSTextAttachment()
        attachment.image = image
        attachment.bounds = CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.paragraphSpacing = 12
        let line = NSMutableAttributedString(attachment: attachment)
        line.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: line.length))
        text.replaceCharacters(in: range, with: line)
    }
    #endif
}
