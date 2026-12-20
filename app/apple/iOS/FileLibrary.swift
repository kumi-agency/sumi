import Foundation
import SumiReaderKit

/// The files and folders the user opened, and the access the app has to
/// them.
///
/// The app may read a file or folder the user picked, or that another app
/// sent to it, only until it quits. Recent files and folders are kept as
/// bookmarks so that they open again after a restart.
final class FileLibrary: ObservableObject {
    static let shared = FileLibrary()

    let recent: RecentFiles
    /// Folders opened with Open Folder, most recent first.
    let folders: FolderBookmarks
    /// Access to the opened folders, and so to the files, images and links
    /// in them. A file opened on its own gives no access to the files next
    /// to it.
    let access: FolderAccess

    @Published private(set) var recentFiles: [RecentFiles.Entry] = []
    @Published private(set) var recentFolders: [FolderBookmarks.Entry] = []

    private init() {
        recent = RecentFiles(store: FolderBookmarks(key: "RecentFiles", limit: 30))
        folders = FolderBookmarks(key: "RecentFolders", limit: 10)
        access = FolderAccess(stores: [folders])
        recentFiles = recent.entries
        recentFolders = folders.entries
    }

    /// Starts reading `folder`, which the user picked, and puts it first in
    /// the recent folders.
    func openedFolder(_ folder: URL) -> FolderRoute {
        _ = folder.startAccessingSecurityScopedResource()
        // Without a bookmark the folder still opens; it just does not come
        // back after a restart.
        try? access.grant(folder, in: folders)
        recentFolders = folders.entries
        return FolderRoute(path: FolderPaths.path(folder))
    }

    /// Moves a folder that was opened to the top of the recent folders.
    func noteOpened(folder path: String) {
        folders.touch(path: path)
        recentFolders = folders.entries
    }

    func forgetFolder(path: String) {
        folders.remove(path: path)
        recentFolders = folders.entries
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

    func clearFolders() {
        folders.removeAll()
        recentFolders = []
    }
}
