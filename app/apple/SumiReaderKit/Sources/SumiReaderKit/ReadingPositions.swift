import Foundation

/// Remembers where the reader was in each file: the id of the block at the
/// top of the window.
///
/// Block ids come from the block's position in the file, so after the file
/// changes the saved id may be gone; ``nearest(to:in:)`` then finds the
/// block that now starts closest after it.
public final class ReadingPositions {
    private let defaults: UserDefaults
    private let key: String
    private let limit: Int

    /// - Parameters:
    ///   - limit: how many files to remember; the least recently read are
    ///     forgotten first.
    public init(defaults: UserDefaults = .standard, key: String = "ReadingPositions", limit: Int = 200) {
        self.defaults = defaults
        self.key = key
        self.limit = limit
    }

    /// The saved block for `url`.
    public func position(for url: URL) -> UInt64? {
        entries.first { $0.path == url.standardizedFileURL.path }.map(\.block)
    }

    /// Saves `block` for `url`, or forgets the file when `block` is `nil`.
    public func setPosition(_ block: UInt64?, for url: URL) {
        let path = url.standardizedFileURL.path
        var list = entries.filter { $0.path != path }
        if let block { list.insert((path, block), at: 0) }
        entries = Array(list.prefix(limit))
    }

    /// The first of `ids` (in document order) at or after `saved`, or the
    /// last one when every block starts before it.
    public static func nearest(to saved: UInt64, in ids: [UInt64]) -> UInt64? {
        ids.first { $0 >= saved } ?? ids.last
    }

    private var entries: [(path: String, block: UInt64)] {
        get {
            let stored = defaults.array(forKey: key) as? [[String: String]] ?? []
            return stored.compactMap { entry in
                guard let path = entry["path"], let block = entry["block"].flatMap(UInt64.init) else { return nil }
                return (path, block)
            }
        }
        set {
            // Ids are 64-bit unsigned, so they are stored as strings.
            defaults.set(newValue.map { ["path": $0.path, "block": String($0.block)] }, forKey: key)
        }
    }
}
