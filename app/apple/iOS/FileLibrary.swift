import Foundation
import SumiReaderKit

/// The files the user opened, and the access the app has to them.
///
/// The app may read a file the user picked in the file picker, or that
/// another app sent to it, only until it quits. Recent files are kept as
/// bookmarks so that they open again after a restart.
final class FileLibrary: ObservableObject {
    static let shared = FileLibrary()

    let recent: RecentFiles
    /// Access to folders that hold images next to a document. None yet: a
    /// file opened on its own gives no access to the files next to it.
    let access = FolderAccess(stores: [])

    @Published private(set) var recentFiles: [RecentFiles.Entry] = []

    private init() {
        recent = RecentFiles(store: FolderBookmarks(key: "RecentFiles", limit: 30))
        recentFiles = recent.entries
    }

    /// Starts reading `url`, a file the user picked or another app sent,
    /// and puts it first in the recent files.
    func opened(_ url: URL) -> URL {
        _ = url.startAccessingSecurityScopedResource()
        recent.add(url)
        recentFiles = recent.entries
        return url
    }

    /// The file of a recent entry, or `nil` when it can no longer be found.
    func open(_ entry: RecentFiles.Entry) -> URL? {
        let url = recent.open(entry)
        recentFiles = recent.entries
        return url
    }

    /// Drops a file that can no longer be read from the recent files.
    func forget(_ url: URL) {
        recent.remove(path: FolderPaths.path(url))
        recentFiles = recent.entries
    }

    func forget(path: String) {
        recent.remove(path: path)
        recentFiles = recent.entries
    }

    func clear() {
        recent.removeAll()
        recentFiles = []
    }
}
