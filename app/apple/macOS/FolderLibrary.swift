import AppKit
import SumiReaderKit
import SwiftUI

/// What a folder window shows: the folder's path. Kept with the window, so
/// that folder windows come back after a restart.
struct FolderWindowValue: Codable, Hashable {
    var path: String
}

/// The folders the user gave the app access to.
///
/// The app runs in the App Sandbox: it can read only what the user opened,
/// dropped on it or chose in an open panel. Folders opened with Open Folder
/// are kept as recent folders; folders chosen to show the images and files
/// next to a document are kept apart. Both are saved as security-scoped
/// bookmarks, so the app can read them again after a restart.
final class FolderLibrary: ObservableObject {
    static let shared = FolderLibrary()

    /// Folders opened in a folder window, for File > Open Recent Folder.
    let recent: FolderBookmarks
    /// Folders chosen to give access to files next to a document.
    let granted: FolderBookmarks
    let access: FolderAccess

    @Published private(set) var recentFolders: [FolderBookmarks.Entry] = []

    private init() {
        let recent = FolderBookmarks(key: "RecentFolders", limit: 10)
        let granted = FolderBookmarks(key: "GrantedFolders", limit: 100)
        self.recent = recent
        self.granted = granted
        access = FolderAccess(stores: [recent, granted])
        recentFolders = recent.entries
    }

    /// Asks the user for a folder to open, starting in `directory`.
    func chooseFolder(startingAt directory: URL? = nil) -> FolderWindowValue? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = "Open"
        panel.message = "Choose a folder of Markdown files."
        if let directory { panel.directoryURL = directory }
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return remember(url)
    }

    /// Keeps `folder`, which the user just chose or dropped, as a recent
    /// folder, and returns its window.
    func remember(_ folder: URL) -> FolderWindowValue {
        // Without a bookmark the folder still opens; it just will not come
        // back after a restart.
        try? access.grant(folder, in: recent)
        recentFolders = recent.entries
        return FolderWindowValue(path: FolderPaths.path(folder))
    }

    /// Moves a folder that was opened to the top of the recent folders.
    func noteOpened(_ path: String) {
        recent.touch(path: path)
        recentFolders = recent.entries
    }

    func forget(_ path: String) {
        recent.remove(path: path)
        recentFolders = recent.entries
    }

    func clearRecentFolders() {
        recent.removeAll()
        recentFolders = []
    }

    /// Asks the user to give the app access to `folder`, the folder of the
    /// images and files a document refers to. Returns whether the app can
    /// now read it.
    func requestAccess(to folder: URL) -> Bool {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.directoryURL = folder
        panel.prompt = "Allow Access"
        panel.message = "SumiApp can only read files you choose. Allow access to “\(folder.lastPathComponent)” "
            + "to show the images and open the files next to this document."
        guard panel.runModal() == .OK, let chosen = panel.url else { return false }
        try? access.grant(chosen, in: granted)
        return FolderPaths.contains(chosen, folder)
    }

    /// Whether the app can read `url`, starting access to a saved folder
    /// that holds it if needed.
    func canRead(_ url: URL) -> Bool {
        access.startAccess(covering: url)
        return !FileAccess.isDenied(url)
    }
}

/// Opens files in the reader, as File > Open does.
enum FileOpener {
    static func open(_ urls: [URL]) {
        for url in urls {
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
                if let error, (error as? CocoaError)?.code != .userCancelled {
                    NSApplication.shared.presentError(error)
                }
            }
        }
    }

    /// Opens dropped items: folders in folder windows, files as documents.
    static func open(dropped urls: [URL], library: FolderLibrary, openWindow: OpenWindowAction) -> Bool {
        var files: [URL] = []
        for url in urls {
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            if values?.isDirectory == true, values?.isPackage != true {
                openWindow(value: library.remember(url))
            } else {
                files.append(url)
            }
        }
        open(files)
        return !urls.isEmpty
    }
}
