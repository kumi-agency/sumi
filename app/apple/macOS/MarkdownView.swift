import AppKit
import SumiAppKit
import SumiCore
import SumiReaderKit
import SwiftUI

/// The document, drawn by Sumi's AppKit view.
struct MarkdownView: NSViewRepresentable {
    var blocks: [Block]
    var theme: SumiTheme
    var documentURL: URL?
    /// A new value loads the images again, after the app got access to more
    /// files.
    var accessGeneration: Int
    var access: FolderAccess
    var scrollRequest: ScrollRequest?
    var onLinkTap: (URL) -> Void
    /// Called with the block at the top of the view when it changes.
    var onTopBlockChange: (UInt64?) -> Void
    /// Called with a file next to the document that the app may not read.
    var onResourceDenied: (URL) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> SumiDocumentView {
        let view = SumiDocumentView(theme: theme)
        view.contentInset = NSEdgeInsets(top: 16, left: 32, bottom: 32, right: 32)
        context.coordinator.attach(view)
        update(view, coordinator: context.coordinator)
        return view
    }

    func updateNSView(_ view: SumiDocumentView, context: Context) {
        update(view, coordinator: context.coordinator)
    }

    private func update(_ view: SumiDocumentView, coordinator: Coordinator) {
        coordinator.onTopBlockChange = onTopBlockChange
        coordinator.onResourceDenied = onResourceDenied
        view.onLinkTap = onLinkTap
        view.theme = theme
        let loaderKey = Coordinator.LoaderKey(documentURL: documentURL, generation: accessGeneration)
        if coordinator.loaderKey != loaderKey {
            coordinator.loaderKey = loaderKey
            // Setting a loader forgets the images loaded before.
            let documentURL = self.documentURL
            let access = self.access
            view.imageLoader = { [weak coordinator] url in
                await ImageLoading.image(at: url, documentURL: documentURL, access: access) { denied in
                    coordinator?.onResourceDenied?(denied)
                }
            }
        }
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
        struct LoaderKey: Equatable {
            var documentURL: URL?
            var generation: Int
        }

        var lastRequest: ScrollRequest?
        var loaderKey: LoaderKey?
        var onTopBlockChange: ((UInt64?) -> Void)?
        var onResourceDenied: ((URL) -> Void)?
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
            // Not during a SwiftUI update, which may have moved the view.
            DispatchQueue.main.async { [weak self] in
                self?.onTopBlockChange?(top)
            }
        }

        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }
    }
}

/// Loads the images of a document: files next to it and web images.
enum ImageLoading {
    /// - Parameter denied: called on the main thread when the image is a
    ///   file that the app may not read.
    static func image(
        at url: URL, documentURL: URL?, access: FolderAccess, denied: @escaping (URL) -> Void
    ) async -> NSImage? {
        guard let resolved = ResourceURL.resolve(url, documentURL: documentURL) else { return nil }
        if resolved.isFileURL {
            access.startAccess(covering: resolved)
            if let image = NSImage(contentsOf: resolved) { return image }
            if FileAccess.isDenied(resolved) {
                await MainActor.run { denied(resolved) }
            }
            return nil
        }
        if resolved.scheme?.lowercased() == "data" {
            return (try? Data(contentsOf: resolved)).flatMap(NSImage.init(data:))
        }
        guard let (data, response) = try? await URLSession.shared.data(from: resolved) else { return nil }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return nil }
        return NSImage(data: data)
    }
}
