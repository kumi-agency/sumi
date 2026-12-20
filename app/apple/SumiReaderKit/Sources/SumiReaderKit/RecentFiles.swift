import Foundation

/// The files opened in the reader, most recently opened first.
///
/// On iOS and iPadOS the app may read a file the user picked or sent to it
/// only until it quits. Each file is kept as a bookmark, made while the app
/// can still read it, so that it opens again from the list after a restart.
public final class RecentFiles {
    public typealias Entry = FolderBookmarks.Entry

    private let store: FolderBookmarks
    private let startAccessing: (URL) -> Bool

    /// - Parameters:
    ///   - store: where the bookmarks are kept.
    ///   - startAccessing: starts access to a resolved bookmark.
    public init(
        store: FolderBookmarks,
        startAccessing: @escaping (URL) -> Bool = { $0.startAccessingSecurityScopedResource() }
    ) {
        self.store = store
        self.startAccessing = startAccessing
    }

    /// The files, most recently opened first.
    public var entries: [Entry] { store.entries }

    /// Puts `file`, which the app can read now, first. A file whose bookmark
    /// cannot be made still opens; it is just not listed.
    public func add(_ file: URL) {
        try? store.add(file)
    }

    /// Gets back access to the file of `entry` and puts it first. Returns
    /// the URL to read it from, which differs from the saved path when the
    /// file was moved or renamed, or `nil` when the bookmark no longer leads
    /// anywhere; the entry is then forgotten.
    public func open(_ entry: Entry) -> URL? {
        guard let resolved = store.resolve(entry) else {
            store.remove(path: entry.path)
            return nil
        }
        _ = startAccessing(resolved.url)
        if resolved.isStale {
            store.refresh(entry, with: resolved.url)
        }
        store.touch(path: FolderPaths.path(resolved.url))
        return resolved.url
    }

    /// Forgets the file at `path`, for example because it can no longer be
    /// read.
    public func remove(path: String) {
        store.remove(path: path)
    }

    public func removeAll() {
        store.removeAll()
    }
}
