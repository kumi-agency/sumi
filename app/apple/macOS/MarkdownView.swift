import AppKit
import SumiAppKit
import SumiCore
import SumiReaderKit
import SwiftUI

/// A request to scroll a block to the top. A new `serial` scrolls again even
/// to the same block.
struct ScrollRequest: Equatable {
    var blockId: UInt64
    var serial: Int
}

/// The document, drawn by Sumi's AppKit view.
struct MarkdownView: NSViewRepresentable {
    var blocks: [Block]
    var theme: SumiTheme
    var documentURL: URL?
    var scrollRequest: ScrollRequest?
    var onLinkTap: (URL) -> Void
    /// Called with the block at the top of the view when it changes.
    var onTopBlockChange: (UInt64?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> SumiDocumentView {
        let view = SumiDocumentView(theme: theme)
        view.contentInset = NSEdgeInsets(top: 16, left: 32, bottom: 32, right: 32)
        let documentURL = self.documentURL
        view.imageLoader = { url in await ImageLoading.image(at: url, documentURL: documentURL) }
        context.coordinator.attach(view)
        update(view, coordinator: context.coordinator)
        return view
    }

    func updateNSView(_ view: SumiDocumentView, context: Context) {
        update(view, coordinator: context.coordinator)
    }

    private func update(_ view: SumiDocumentView, coordinator: Coordinator) {
        coordinator.onTopBlockChange = onTopBlockChange
        view.onLinkTap = onLinkTap
        view.theme = theme
        if view.blocks != blocks {
            view.setBlocks(blocks)
        }
        if let scrollRequest, scrollRequest != coordinator.lastRequest {
            coordinator.lastRequest = scrollRequest
            // After SwiftUI has sized the view, so that rows are measured at
            // their real width.
            DispatchQueue.main.async { [weak view] in
                guard let view else { return }
                view.layoutSubtreeIfNeeded()
                view.scrollToBlock(scrollRequest.blockId)
            }
        }
    }

    final class Coordinator {
        var lastRequest: ScrollRequest?
        var onTopBlockChange: ((UInt64?) -> Void)?
        private weak var view: SumiDocumentView?
        private var lastTop: UInt64?
        private var observer: NSObjectProtocol?

        func attach(_ view: SumiDocumentView) {
            self.view = view
            let clip = view.scrollView.contentView
            clip.postsBoundsChangedNotifications = true
            observer = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification, object: clip, queue: .main
            ) { [weak self] _ in
                self?.scrolled()
            }
        }

        private func scrolled() {
            let top = view?.firstVisibleBlockId
            guard top != lastTop else { return }
            lastTop = top
            onTopBlockChange?(top)
        }

        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }
    }
}

/// Loads the images of a document: files next to it and web images.
enum ImageLoading {
    static func image(at url: URL, documentURL: URL?) async -> NSImage? {
        guard let resolved = ResourceURL.resolve(url, documentURL: documentURL) else { return nil }
        if resolved.isFileURL {
            return NSImage(contentsOf: resolved)
        }
        if resolved.scheme?.lowercased() == "data" {
            return (try? Data(contentsOf: resolved)).flatMap(NSImage.init(data:))
        }
        guard let (data, response) = try? await URLSession.shared.data(from: resolved) else { return nil }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return nil }
        return NSImage(data: data)
    }
}

/// Opens files in the reader, as File > Open does.
enum FileOpener {
    static func open(_ urls: [URL]) {
        for url in urls {
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
                if let error, (error as? CocoaError)?.code != .userCancelled {
                    NSApplication.shared.presentError(error)
                }
            }
        }
    }
}
