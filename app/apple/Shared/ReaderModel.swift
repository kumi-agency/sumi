import Foundation
import SumiCore
import SumiReaderKit

/// One open document: its parsed blocks and outline, kept up to date with
/// the file on disk.
final class ReaderModel: ObservableObject {
    /// How the reader parses: soft breaks as spaces, like a web page, and
    /// highlighted code.
    static let options = ParseOptions(softBreak: .space, highlightCode: true)

    @Published private(set) var blocks: [Block] = []
    @Published private(set) var toc: [TocEntry] = []

    /// The file, if the document has one.
    let fileURL: URL?
    /// Where each block is in ``blocks``.
    private(set) var blockIndex: [UInt64: Int] = [:]
    /// Where each heading of ``toc`` is in ``blocks``.
    private(set) var headingPositions: [Int] = []

    private var watcher: FileWatcher?
    private var generation = 0
    private var pendingReload: DispatchWorkItem?

    /// Parses `text` straight away, so that the first frame shows the
    /// document, and starts watching `fileURL`.
    init(text: String, fileURL: URL?) {
        self.fileURL = fileURL
        apply(parse(markdown: text, options: Self.options))
        if let fileURL {
            watcher = FileWatcher(url: fileURL) { [weak self] in self?.reloadSoon() }
        }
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
            let document = parse(markdown: TextDecoding.string(from: data), options: Self.options)
            DispatchQueue.main.async {
                guard let self, self.generation == current else { return }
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
}
