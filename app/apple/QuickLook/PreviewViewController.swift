import AppKit
import Quartz
import SumiAppKit
import SumiCore
import SumiReaderKit

/// The Quick Look preview of a Markdown file: Finder's space bar, Quick Look
/// in Open panels and in Spotlight. The document is drawn by Sumi's AppKit
/// view with the reader's theme, in light or dark mode as the system is.
///
/// Quick Look gives the extension read access to the previewed file only,
/// little memory and little time, so the preview reads at most the start of
/// a large file (see ``PreviewText``), loads images only from files it may
/// read and from `data:` URLs, and never goes to the network.
final class PreviewViewController: NSViewController, QLPreviewingController {
    private let documentView = SumiDocumentView(theme: PreviewViewController.theme)

    /// The reader's theme at its default text size. The app's own settings
    /// are in its container, which the extension cannot read; high contrast
    /// follows the system's Increase Contrast setting instead.
    private static var theme: SumiTheme {
        ReaderTheme.make(
            highContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast,
            textSize: ReaderTheme.defaultTextSize
        )
    }

    /// Images larger than this are left out: decoding them could take more
    /// memory than the extension has.
    private static let maxImageFileSize = 16 * 1024 * 1024

    override var nibName: NSNib.Name? { nil }

    override func loadView() {
        let background = PreviewBackgroundView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        documentView.frame = background.bounds
        documentView.autoresizingMask = [.width, .height]
        documentView.contentInset = NSEdgeInsets(top: 20, left: 28, bottom: 28, right: 28)
        documentView.onLinkTap = { url in
            // Relative links point at files the extension may not open.
            guard let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) else { return }
            NSWorkspace.shared.open(url)
        }
        background.addSubview(documentView)
        view = background
        preferredContentSize = NSSize(width: 800, height: 600)
    }

    func preparePreviewOfFile(at url: URL, completionHandler handler: @escaping (Error?) -> Void) {
        // Reading and parsing off the main thread; laying out on it.
        DispatchQueue.global(qos: .userInitiated).async {
            let blocks: [Block]
            do {
                let preview = try PreviewText.read(from: url)
                blocks = parse(markdown: preview.markdown, options: ReaderTheme.parseOptions).blocks
            } catch {
                DispatchQueue.main.async { handler(error) }
                return
            }
            DispatchQueue.main.async {
                self.documentView.imageLoader = { image in
                    await PreviewViewController.loadImage(image, documentURL: url)
                }
                self.documentView.setBlocks(blocks)
                handler(nil)
            }
        }
    }

    private static func loadImage(_ url: URL, documentURL: URL) async -> NSImage? {
        guard let resolved = ResourceURL.resolve(url, documentURL: documentURL) else { return nil }
        if resolved.isFileURL {
            let size = (try? resolved.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size <= maxImageFileSize else { return nil }
            return NSImage(contentsOf: resolved)
        }
        if resolved.scheme?.lowercased() == "data" {
            return (try? Data(contentsOf: resolved)).flatMap(NSImage.init(data:))
        }
        // No web images: a preview should not tell a server that a file was
        // looked at, and the extension has no network access.
        return nil
    }
}

/// Fills the preview with the text background color, which follows light
/// and dark mode, behind Sumi's transparent view.
private final class PreviewBackgroundView: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        dirtyRect.fill()
    }
}
