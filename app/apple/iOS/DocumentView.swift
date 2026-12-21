import SumiCore
import SumiReaderKit
import SumiUIKit
import SwiftUI
import UIKit

/// Shows the find navigator over a document view, for buttons outside it.
final class DocumentFinder {
    fileprivate weak var view: SumiDocumentView?

    func present() {
        view?.presentFindNavigator()
    }
}

/// The document, drawn by Sumi's UIKit view.
struct DocumentView: UIViewRepresentable {
    var blocks: [Block]
    var theme: SumiTheme
    /// The widest that lines may run, in points, or `nil`.
    var readableWidth: CGFloat? = nil
    var documentURL: URL?
    var access: FolderAccess
    var scrollRequest: ScrollRequest?
    var onLinkTap: (URL) -> Void
    /// Called with the block at the top of the view when it changes.
    var onTopBlockChange: (UInt64?) -> Void
    /// Called with a file next to the document that the app may not read.
    var onResourceDenied: (URL) -> Void
    var finder: DocumentFinder?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> SumiDocumentView {
        let view = SumiDocumentView(theme: theme)
        view.collectionView.accessibilityIdentifier = "document"
        // Command-F, Command-G and the find navigator over the document.
        _ = view.findInteraction
        finder?.view = view
        context.coordinator.attach(view)
        update(view, coordinator: context.coordinator)
        return view
    }

    func updateUIView(_ view: SumiDocumentView, context: Context) {
        update(view, coordinator: context.coordinator)
    }

    private func update(_ view: SumiDocumentView, coordinator: Coordinator) {
        coordinator.onTopBlockChange = onTopBlockChange
        coordinator.onResourceDenied = onResourceDenied
        view.onLinkTap = onLinkTap
        if view.theme != theme { view.theme = theme }
        view.readableWidth = readableWidth
        if coordinator.loaderURL != documentURL || view.imageLoader == nil {
            coordinator.loaderURL = documentURL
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
                view.layoutIfNeeded()
                view.scrollToBlock(scrollRequest.blockId)
            }
        }
    }

    final class Coordinator {
        var lastRequest: ScrollRequest?
        var loaderURL: URL?
        var onTopBlockChange: ((UInt64?) -> Void)?
        var onResourceDenied: ((URL) -> Void)?
        private weak var view: SumiDocumentView?
        private var lastTop: UInt64?
        private var observation: NSKeyValueObservation?

        func attach(_ view: SumiDocumentView) {
            self.view = view
            observation = view.collectionView.observe(\.contentOffset, options: [.new]) { [weak self] _, _ in
                // KVO calls back on the thread that scrolled: the main thread.
                DispatchQueue.main.async { self?.scrolled() }
            }
        }

        private func scrolled() {
            let top = view?.firstVisibleBlockId
            guard top != lastTop else { return }
            lastTop = top
            onTopBlockChange?(top)
        }
    }
}
