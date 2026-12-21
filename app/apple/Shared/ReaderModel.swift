import Foundation
import SumiCore
import SumiReaderKit

/// A request to scroll a block to the top. A new `serial` scrolls again even
/// to the same block.
struct ScrollRequest: Equatable {
    var blockId: UInt64
    var serial: Int
}

/// One open document: its parsed blocks and outline, kept up to date with
/// the file on disk, and where the reader is in it.
final class ReaderModel: ObservableObject {
    /// How the reader parses: soft breaks as spaces, like a web page, and
    /// highlighted code.
    static let options = ReaderTheme.parseOptions
    private static let positions = ReadingPositions()

    @Published private(set) var blocks: [Block] = []
    @Published private(set) var toc: [TocEntry] = []
    /// Where the document view should scroll next.
    @Published private(set) var scrollRequest: ScrollRequest?
    /// The heading of ``toc`` whose section is at the top of the view.
    @Published private(set) var currentHeading: Int?
    /// A folder the app may not read and that holds images or files the
    /// document refers to. The window offers to ask the user for it.
    @Published private(set) var folderNeedingAccess: URL?
    /// Goes up when the user gives the app access to more files, so that
    /// images that could not be read are loaded again.
    @Published private(set) var accessGeneration = 0

    /// The file, if the document has one.
    let fileURL: URL?
    /// The Markdown being shown, for export.
    private(set) var markdown: String
    /// Where each block is in ``blocks``.
    private(set) var blockIndex: [UInt64: Int] = [:]
    /// Where each heading of ``toc`` is in ``blocks``.
    private(set) var headingPositions: [Int] = []

    private var watcher: FileWatcher?
    private var generation = 0
    private var pendingReload: DispatchWorkItem?
    private var serial = 0
    private var restored = false
    private var topBlock: UInt64?
    private var accessRequestDismissed = false

    /// Parses `text` straight away, so that the first frame shows the
    /// document, and starts watching `fileURL`.
    init(text: String, fileURL: URL?) {
        self.fileURL = fileURL
        markdown = text
        apply(parse(markdown: text, options: Self.options))
        if let fileURL {
            watcher = FileWatcher(url: fileURL) { [weak self] in self?.reloadSoon() }
        }
    }

    /// The document's name, for an exported file and its title: the file's
    /// name without its extension.
    var title: String {
        fileURL?.deletingPathExtension().lastPathComponent ?? "Document"
    }

    /// The anchor names of the headings, for `#fragment` links.
    var headingTitles: [String] { toc.map(\.text) }

    /// Reads and parses the file again, a moment after the last change, so
    /// that a burst of writes is parsed once.
    func reloadSoon() {
        pendingReload?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.reload() }
        pendingReload = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: work)
    }

    private func reload() {
        guard let fileURL else { return }
        generation += 1
        let current = generation
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let data = try? Data(contentsOf: fileURL) else { return }
            let text = TextDecoding.string(from: data)
            let document = parse(markdown: text, options: Self.options)
            DispatchQueue.main.async {
                guard let self, self.generation == current else { return }
                self.markdown = text
                self.apply(document)
            }
        }
    }

    private func apply(_ document: Document) {
        var index: [UInt64: Int] = [:]
        index.reserveCapacity(document.blocks.count)
        for (position, block) in document.blocks.enumerated() { index[block.id] = position }
        blockIndex = index
        headingPositions = document.toc.compactMap { index[$0.blockId] }
        blocks = document.blocks
        toc = document.toc
    }

    /// The heading of ``toc`` whose section holds block `id`.
    func heading(containing id: UInt64?) -> Int? {
        guard let id, let position = blockIndex[id] else { return nil }
        return Outline.currentHeading(headingPositions: headingPositions, top: position)
    }

    // MARK: - Reading position

    func scroll(to blockId: UInt64) {
        serial += 1
        scrollRequest = ScrollRequest(blockId: blockId, serial: serial)
    }

    /// Scrolls to the heading that a `#fragment` link names. Returns `false`
    /// when there is no such heading.
    @discardableResult
    func scroll(toAnchor fragment: String) -> Bool {
        guard let index = HeadingAnchor.index(of: fragment, in: headingTitles) else { return false }
        scroll(to: toc[index].blockId)
        return true
    }

    /// Opens the document at the heading of `fragment` instead of where the
    /// reader was last time.
    func show(anchor fragment: String) {
        show(.anchor(fragment))
    }

    /// A place to go to in the document.
    enum Place {
        /// The heading that a `#fragment` link names.
        case anchor(String)
        /// A block, or the nearest one when the file changed since the id
        /// was taken (a search result, for instance).
        case block(UInt64)
    }

    /// Opens the document at `place` instead of where the reader was last
    /// time.
    func show(_ place: Place) {
        restored = true
        go(to: place)
    }

    /// Scrolls to `place`.
    func go(to place: Place) {
        switch place {
        case .anchor(let fragment):
            scroll(toAnchor: fragment)
        case .block(let id):
            if let block = ReadingPositions.nearest(to: id, in: blocks.map(\.id)) { scroll(to: block) }
        }
    }

    /// Goes back to where the reader was the last time this file was open.
    func restorePosition() {
        guard !restored else { return }
        restored = true
        guard let url = fileURL, let saved = Self.positions.position(for: url),
              let block = ReadingPositions.nearest(to: saved, in: blocks.map(\.id)),
              block != blocks.first?.id
        else { return }
        scroll(to: block)
    }

    /// Follows the block at the top of the view: the current heading and the
    /// saved reading position.
    func topBlockChanged(_ block: UInt64?) {
        topBlock = block
        let heading = heading(containing: block)
        if heading != currentHeading { currentHeading = heading }
        if let fileURL {
            Self.positions.setPosition(block == blocks.first?.id ? nil : block, for: fileURL)
        }
    }

    // MARK: - Access to files next to the document

    /// Notes that `resource`, an image or file the document refers to, could
    /// not be read because the app has no access to it.
    func resourceDenied(_ resource: URL) {
        guard !accessRequestDismissed, let fileURL else { return }
        let needed = FolderPaths.commonAncestor(
            fileURL.deletingLastPathComponent(), resource.deletingLastPathComponent())
        let folder = folderNeedingAccess.map { FolderPaths.commonAncestor($0, needed) } ?? needed
        if folder != folderNeedingAccess { folderNeedingAccess = folder }
    }

    /// Like ``resourceDenied(_:)``, for a link the user clicked: asks again
    /// even after ``dismissAccessRequest()``.
    func requestAccess(for resource: URL) {
        accessRequestDismissed = false
        resourceDenied(resource)
    }

    /// Stops offering to ask for access until the user clicks a link that
    /// needs it.
    func dismissAccessRequest() {
        accessRequestDismissed = true
        folderNeedingAccess = nil
    }

    /// Loads the images again now that the app can read more, staying where
    /// the reader is.
    func accessGranted() {
        folderNeedingAccess = nil
        accessGeneration += 1
        if let topBlock, topBlock != blocks.first?.id { scroll(to: topBlock) }
    }
}
