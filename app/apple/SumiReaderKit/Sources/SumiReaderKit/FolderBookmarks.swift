import Foundation

/// A list of folders kept as bookmarks in user defaults, most recently used
/// first.
///
/// In the App Sandbox, the app can read a folder the user chose only until
/// it quits. A security-scoped bookmark, made while it can still read the
/// folder, lets it read the folder again after a restart. ``FolderAccess``
/// resolves the bookmarks when a folder is needed.
public final class FolderBookmarks {
    public struct Entry: Equatable {
        /// The folder's path when it was saved.
        public let path: String
        public let bookmark: Data

        public init(path: String, bookmark: Data) {
            self.path = path
            self.bookmark = bookmark
        }

        /// The folder's name.
        public var name: String { URL(fileURLWithPath: path).lastPathComponent }
    }

    public typealias MakeBookmark = (URL) throws -> Data
    public typealias ResolveBookmark = (Data) throws -> (url: URL, isStale: Bool)

    private let defaults: UserDefaults
    private let key: String
    private let limit: Int
    private let makeBookmark: MakeBookmark
    private let resolveBookmark: ResolveBookmark

    /// - Parameters:
    ///   - limit: how many folders to keep; the least recently used are
    ///     dropped first.
    ///   - makeBookmark, resolveBookmark: how bookmarks are made and read;
    ///     security-scoped, read-only bookmarks on macOS unless replaced.
    public init(
        defaults: UserDefaults = .standard,
        key: String,
        limit: Int,
        makeBookmark: @escaping MakeBookmark = FolderBookmarks.makeSecurityScopedBookmark,
        resolveBookmark: @escaping ResolveBookmark = FolderBookmarks.resolveSecurityScopedBookmark
    ) {
        self.defaults = defaults
        self.key = key
        self.limit = limit
        self.makeBookmark = makeBookmark
        self.resolveBookmark = resolveBookmark
    }

    /// The folders, most recently used first.
    public private(set) var entries: [Entry] {
        get {
            let stored = defaults.array(forKey: key) as? [[String: Any]] ?? []
            return stored.compactMap { item in
                guard let path = item["path"] as? String, let bookmark = item["bookmark"] as? Data else { return nil }
                return Entry(path: path, bookmark: bookmark)
            }
        }
        set {
            defaults.set(newValue.prefix(limit).map { ["path": $0.path, "bookmark": $0.bookmark] as [String: Any] }, forKey: key)
        }
    }

    /// Saves a bookmark to `folder` and puts it first. The app must be able
    /// to read the folder now, for example because the user just chose it.
    public func add(_ folder: URL) throws {
        let entry = Entry(path: FolderPaths.path(folder), bookmark: try makeBookmark(folder))
        entries = [entry] + entries.filter { $0.path != entry.path }
    }

    /// Puts the folder at `path` first, if it is in the list.
    public func touch(path: String) {
        var list = entries
        guard let index = list.firstIndex(where: { $0.path == path }), index > 0 else { return }
        list.insert(list.remove(at: index), at: 0)
        entries = list
    }

    public func remove(path: String) {
        entries = entries.filter { $0.path != path }
    }

    public func removeAll() {
        defaults.removeObject(forKey: key)
    }

    /// The saved folders that hold `url` or are `url`, deepest first.
    public func entries(covering url: URL) -> [Entry] {
        let path = FolderPaths.path(url)
        return entries
            .filter { FolderPaths.contains(folderPath: $0.path, itemPath: path) }
            .sorted { $0.path.count > $1.path.count }
    }

    /// Where the bookmark of `entry` leads now, or `nil` when it no longer
    /// resolves, for example because the folder was deleted.
    public func resolve(_ entry: Entry) -> (url: URL, isStale: Bool)? {
        try? resolveBookmark(entry.bookmark)
    }

    /// Replaces the bookmark of `entry`, which resolved as stale, with a new
    /// one to `url`, keeping its place in the list. The app must be able to
    /// read `url`.
    public func refresh(_ entry: Entry, with url: URL) {
        guard let bookmark = try? makeBookmark(url) else { return }
        let path = FolderPaths.path(url)
        entries = entries.compactMap { existing in
            if existing.path == entry.path { return Entry(path: path, bookmark: bookmark) }
            return existing.path == path ? nil : existing
        }
    }

    /// A bookmark that keeps read access to `url` across restarts in the App
    /// Sandbox. Elsewhere, a plain bookmark.
    public static func makeSecurityScopedBookmark(_ url: URL) throws -> Data {
        #if os(macOS)
        return try url.bookmarkData(
            options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
            includingResourceValuesForKeys: nil, relativeTo: nil)
        #else
        return try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        #endif
    }

    public static func resolveSecurityScopedBookmark(_ data: Data) throws -> (url: URL, isStale: Bool) {
        var isStale = false
        #if os(macOS)
        let url = try URL(
            resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI],
            relativeTo: nil, bookmarkDataIsStale: &isStale)
        #else
        let url = try URL(resolvingBookmarkData: data, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &isStale)
        #endif
        return (url, isStale)
    }
}

/// Gives the app back its access to folders the user chose before.
///
/// Access to a folder covers everything inside it. Once started, access
/// lasts until the app quits. Safe to use from any thread.
public final class FolderAccess {
    private let stores: [FolderBookmarks]
    private let startAccessing: (URL) -> Bool
    private let lock = NSLock()
    /// Folders the app can read this session, by path.
    private var active: [String: URL] = [:]

    /// - Parameters:
    ///   - stores: where the folders are saved, searched in order.
    ///   - startAccessing: starts access to a resolved bookmark; returns
    ///     whether it worked.
    public init(
        stores: [FolderBookmarks],
        startAccessing: @escaping (URL) -> Bool = { $0.startAccessingSecurityScopedResource() }
    ) {
        self.stores = stores
        self.startAccessing = startAccessing
    }

    /// Records that the user chose `folder` and saves it in `store`. The app
    /// can read the folder for the rest of the session even if the bookmark
    /// cannot be saved; then the error is thrown.
    public func grant(_ folder: URL, in store: FolderBookmarks) throws {
        lock.lock()
        active[FolderPaths.path(folder)] = folder
        lock.unlock()
        try store.add(folder)
    }

    /// Makes sure the app can read `url` if a saved folder holds it,
    /// starting access to that folder when needed. Returns whether a folder
    /// the user chose holds `url` and is accessible.
    @discardableResult
    public func startAccess(covering url: URL) -> Bool {
        let path = FolderPaths.path(url)
        lock.lock()
        defer { lock.unlock() }
        if active.keys.contains(where: { FolderPaths.contains(folderPath: $0, itemPath: path) }) {
            return true
        }
        let candidates = stores
            .flatMap { store in store.entries(covering: url).map { (store: store, entry: $0) } }
            .sorted { $0.entry.path.count > $1.entry.path.count }
        for candidate in candidates {
            guard let resolved = candidate.store.resolve(candidate.entry), startAccessing(resolved.url) else { continue }
            if resolved.isStale {
                candidate.store.refresh(candidate.entry, with: resolved.url)
            }
            let resolvedPath = FolderPaths.path(resolved.url)
            active[resolvedPath] = resolved.url
            // A folder that moved no longer holds `url`.
            if FolderPaths.contains(folderPath: resolvedPath, itemPath: path) { return true }
        }
        return false
    }
}
