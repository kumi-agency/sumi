import Combine
import Foundation

/// A list of blocks kept up to date by applying `StreamPatch`es in order.
public struct SumiBlockStore: Equatable {
    /// The current blocks.
    public private(set) var blocks: [Block]
    /// Number of leading blocks that will never change again, except
    /// through a revision.
    public private(set) var frozenCount: Int = 0
    /// Sequence number of the last applied patch.
    public private(set) var lastSeq: UInt64 = 0

    public init(blocks: [Block] = []) {
        self.blocks = blocks
    }

    /// Applies a patch. Returns `false`, and changes nothing, if the patch
    /// is out of order.
    @discardableResult
    public mutating func apply(_ patch: StreamPatch) -> Bool {
        let keep = Int(patch.unchangedPrefixLen)
        guard patch.seq > lastSeq, keep <= blocks.count else { return false }
        lastSeq = patch.seq
        blocks.removeSubrange(keep...)
        blocks.append(contentsOf: patch.tail)
        frozenCount = min(Int(patch.frozenLen), blocks.count)
        for revised in patch.revised {
            if let index = blocks[..<frozenCount].firstIndex(where: { $0.id == revised.id }) {
                blocks[index] = revised
            }
        }
        return true
    }
}

/// Streams Markdown through the Rust `StreamParser` on a background queue
/// and publishes the resulting blocks on the main queue.
///
/// Use it from the main thread. Chunks are parsed in the order they are
/// pushed, and `blocks` always reflects a prefix of the pushed text.
///
/// ```swift
/// let stream = SumiStream()
/// for await chunk in llmResponse { stream.push(chunk) }
/// stream.finish()
/// ```
public final class SumiStream: ObservableObject {
    /// The blocks parsed so far.
    @Published public private(set) var blocks: [Block] = []
    /// Number of leading blocks that will not change any more.
    @Published public private(set) var frozenCount: Int = 0
    /// Whether ``finish()`` has been processed.
    @Published public private(set) var isFinished = false

    private let parser: StreamParser
    private let queue = DispatchQueue(label: "sumi.stream", qos: .userInitiated)
    private var store = SumiBlockStore()

    public init(options: ParseOptions? = nil) {
        parser = StreamParser(options: options)
    }

    /// Appends a chunk of Markdown.
    public func push(_ chunk: String) {
        queue.async { [weak self] in
            guard let self, let patch = try? self.parser.pushDelta(chunk: chunk) else { return }
            self.publish(patch)
        }
    }

    /// Marks the end of the text. Later pushes are ignored.
    public func finish() {
        queue.async { [weak self] in
            guard let self, let patch = try? self.parser.finish() else { return }
            self.publish(patch, finished: true)
        }
    }

    /// Runs on `queue`.
    private func publish(_ patch: StreamPatch, finished: Bool = false) {
        guard store.apply(patch) else { return }
        let blocks = store.blocks
        let frozen = store.frozenCount
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.blocks = blocks
            self.frozenCount = frozen
            if finished { self.isFinished = true }
        }
    }
}
