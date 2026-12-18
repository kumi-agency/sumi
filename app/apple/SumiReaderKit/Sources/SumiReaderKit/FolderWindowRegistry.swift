import Foundation

/// The windows that show folders, by folder path, so that opening a folder
/// that already has a window brings that window back instead of opening a
/// second one.
///
/// Windows are held weakly. A window counts only while `isOpen` says so,
/// since a closed window may live on for a while. Use from the main thread.
public final class FolderWindowRegistry<Window: AnyObject> {
    private struct Entry {
        let path: String
        weak var window: Window?
    }

    private var entries: [Entry] = []
    private let isOpen: (Window) -> Bool

    /// - Parameter isOpen: whether a window is still on screen (or in the
    ///   Dock).
    public init(isOpen: @escaping (Window) -> Bool = { _ in true }) {
        self.isOpen = isOpen
    }

    /// Records that `window` shows the folder at `path`. A window shows one
    /// folder at a time, so it leaves any folder it showed before.
    public func add(_ window: Window, path: String) {
        let path = Self.key(path)
        entries.removeAll { $0.window == nil || $0.window === window }
        entries.append(Entry(path: path, window: window))
    }

    public func remove(_ window: Window) {
        entries.removeAll { $0.window == nil || $0.window === window }
    }

    /// The open window that shows the folder at `path`, if any; the one
    /// shown most recently when there are several.
    public func window(for path: String) -> Window? {
        let path = Self.key(path)
        entries.removeAll { $0.window == nil }
        return entries.last { $0.path == path && $0.window.map(isOpen) == true }?.window
    }

    private static func key(_ path: String) -> String {
        FolderPaths.path(URL(fileURLWithPath: path, isDirectory: true))
    }
}
