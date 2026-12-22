import Foundation
import SumiCore
import SumiReaderKit

/// Search across the Markdown files of an open folder (SumiApp Pro). Each
/// file is read and parsed once and kept until it changes on disk, so that
/// typing a longer query does not read the folder again.
@MainActor
final class FolderSearchModel: ObservableObject {
    /// What the user typed.
    @Published var query = "" {
        didSet { if query != oldValue { schedule() } }
    }

    @Published private(set) var results: [FileSearchResult] = []
    /// The number of matches in all files, up to ``FolderSearch/totalLimit``.
    @Published private(set) var matchCount = 0
    @Published private(set) var isSearching = false
    /// Whether the search stopped at ``FolderSearch/totalLimit`` matches.
    @Published private(set) var reachedLimit = false

    /// Whether a query long enough to search was typed.
    var isActive: Bool { FolderSearch.normalized(query) != nil }

    private let root: URL
    private let files: () -> [URL]
    private let cache = SearchPieceCache()
    private var pending: Task<Void, Never>?

    /// - Parameters:
    ///   - root: the folder, for the paths shown with each file.
    ///   - files: the folder's Markdown files, in the order of its list.
    init(root: URL, files: @escaping () -> [URL]) {
        self.root = root
        self.files = files
    }

    /// Searches again, for instance after files changed on disk.
    func refresh() {
        schedule(delay: 0)
    }

    func clear() {
        query = ""
    }

    private func schedule(delay: UInt64 = 250_000_000) {
        pending?.cancel()
        // Without Pro the results show what Pro adds instead.
        guard ProStore.shared.isUnlocked, let query = FolderSearch.normalized(query) else {
            results = []
            matchCount = 0
            reachedLimit = false
            isSearching = false
            return
        }
        isSearching = true
        let files = files()
        let root = root
        let cache = cache
        pending = Task { [weak self] in
            // Wait for a pause in typing.
            if delay > 0 { try? await Task.sleep(nanoseconds: delay) }
            guard !Task.isCancelled else { return }
            let found = await Task.detached(priority: .userInitiated) {
                Self.search(query, files: files, root: root, cache: cache)
            }.value
            guard !Task.isCancelled, let self else { return }
            self.results = found.results
            self.matchCount = found.count
            self.reachedLimit = found.count >= FolderSearch.totalLimit
            self.isSearching = false
        }
    }

    private nonisolated static func search(
        _ query: String, files: [URL], root: URL, cache: SearchPieceCache
    ) -> (results: [FileSearchResult], count: Int) {
        var results: [FileSearchResult] = []
        var count = 0
        for url in files {
            let left = FolderSearch.totalLimit - count
            guard left > 0 else { break }
            let pieces = cache.pieces(for: url)
            let (hits, matches) = FolderSearch.search(query, in: pieces, countLimit: left)
            guard matches > 0 else { continue }
            count += matches
            results.append(FileSearchResult(url: url, path: FolderPaths.relativePath(of: url, in: root) ?? url.lastPathComponent, hits: hits, matchCount: matches))
        }
        return (results, count)
    }
}

/// The search pieces of each file, kept while the file's modification date
/// and size stay the same.
final class SearchPieceCache: @unchecked Sendable {
    private struct Entry {
        var modified: Date?
        var size: Int?
        var pieces: [SearchPiece]
    }

    /// The parse options of the reader, so that block ids match the
    /// document shown; code is not highlighted, which search does not need.
    private static let options = ParseOptions(
        softBreak: .space, highlightCode: false, math: true, diagrams: true)

    private let lock = NSLock()
    private var entries: [URL: Entry] = [:]

    func pieces(for url: URL) -> [SearchPiece] {
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let modified = values?.contentModificationDate
        let size = values?.fileSize
        lock.lock()
        let cached = entries[url]
        lock.unlock()
        if let cached, cached.modified == modified, cached.size == size { return cached.pieces }

        var pieces: [SearchPiece] = []
        if (size ?? 0) <= DocumentReading.maximumSize, let data = try? Data(contentsOf: url) {
            let document = parse(markdown: TextDecoding.string(from: data), options: Self.options)
            pieces = Self.pieces(of: document)
        }
        lock.lock()
        entries[url] = Entry(modified: modified, size: size, pieces: pieces)
        lock.unlock()
        return pieces
    }

    /// The text of each block that shows text, with the heading it is under.
    static func pieces(of document: Document) -> [SearchPiece] {
        var pieces: [SearchPiece] = []
        var heading: String?
        func add(_ text: String, _ block: Block) {
            // An inline formula is one object replacement character in the
            // text; it is not searched.
            let text = text.replacingOccurrences(of: "\u{FFFC}", with: " ")
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                pieces.append(SearchPiece(blockId: block.id, text: text, heading: heading))
            }
        }
        for block in document.blocks {
            switch block.kind {
            case .heading:
                heading = block.text.raw.replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespaces)
                add(block.text.raw, block)
            case .paragraph, .codeBlock:
                add(block.text.raw, block)
            case .table(_, let header, let rows):
                for cell in header + rows.flatMap(\.cells) { add(cell.raw, block) }
            case .diagram:
                // Its labels, or its source where it is shown as code.
                for text in SumiDiagram.labels(source: block.text.raw) ?? [block.text.raw] { add(text, block) }
            case .blockQuote, .listBlock, .listItem, .htmlBlock, .thematicBreak, .math:
                break
            }
        }
        return pieces
    }
}
