import Foundation

/// What the system asks the app to open, from Finder, the Dock or the
/// `open` command: folders, which open in folder windows, and files, which
/// open as documents.
public struct OpenRequest: Equatable {
    /// What an item to open is.
    public enum Kind: Equatable {
        /// A folder to browse.
        case folder
        /// A file, or a package such as an `.rtfd` that the system shows as
        /// one file.
        case file
    }

    public var folders: [URL]
    public var files: [URL]

    public init(folders: [URL] = [], files: [URL] = []) {
        self.folders = folders
        self.files = files
    }

    /// Sorts `urls` into folders and files, in the order they came. An item
    /// that comes twice is kept once.
    public init(_ urls: [URL], kind: (URL) -> Kind = OpenRequest.kind) {
        var seen = Set<String>()
        self.init()
        for url in urls where seen.insert(FolderPaths.path(url)).inserted {
            switch kind(url) {
            case .folder: folders.append(url)
            case .file: files.append(url)
            }
        }
    }

    public var isEmpty: Bool { folders.isEmpty && files.isEmpty }

    /// Whether `url` is a folder to browse: a directory that is not a
    /// package. Anything that cannot be read is taken as a file, so that
    /// opening it shows the usual error.
    public static func kind(_ url: URL) -> Kind {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        return values?.isDirectory == true && values?.isPackage != true ? .folder : .file
    }
}

/// Holds work until something can do it, then hands it over in order.
///
/// The system can ask the app to open a folder before any window exists,
/// while it launches. The folder waits here until the app can open
/// windows. Use from the main thread.
public final class PendingWork<Item> {
    private var handler: ((Item) -> Void)?
    private var pending: [Item] = []

    public init() {}

    /// Items waiting for a handler.
    public var waiting: [Item] { pending }

    /// Hands `item` to the handler, or keeps it until there is one.
    public func submit(_ item: Item) {
        if let handler {
            handler(item)
        } else {
            pending.append(item)
        }
    }

    /// Sets the handler, replacing any earlier one, and hands it what was
    /// waiting.
    public func attach(_ handler: @escaping (Item) -> Void) {
        self.handler = handler
        let items = pending
        pending = []
        items.forEach(handler)
    }
}
