import Foundation

/// A Markdown file, or a folder that holds some, in a ``FolderListing``.
public struct FileNode: Identifiable, Hashable {
    public let url: URL
    public let name: String
    /// The files and folders inside a folder; `nil` for a file.
    public let children: [FileNode]?

    public init(url: URL, name: String, children: [FileNode]?) {
        self.url = url
        self.name = name
        self.children = children
    }

    public var id: URL { url }
    public var isFolder: Bool { children != nil }
}

/// The Markdown files in a folder and its subfolders, as a tree.
///
/// Hidden files and folders, packages, symbolic links to folders and
/// `node_modules` folders are left out, and so are folders that hold no
/// Markdown file. Folders come before files; each is sorted as the Finder
/// sorts names.
public struct FolderListing: Equatable {
    public static let empty = FolderListing(nodes: [], truncated: false)
    /// Folders the listing does not look into.
    public static let skippedFolderNames: Set<String> = ["node_modules"]
    /// How many files a listing holds at most.
    public static let defaultLimit = 5000

    public let nodes: [FileNode]
    /// Whether files were left out because the folder holds more than the
    /// limit.
    public let truncated: Bool
    /// Every file, in the order of the tree.
    public let files: [URL]
    private let filesByPath: [String: URL]
    private let folders: [URL]

    public init(nodes: [FileNode], truncated: Bool) {
        self.nodes = nodes
        self.truncated = truncated
        var files: [URL] = []
        var folders: [URL] = []
        func collect(_ nodes: [FileNode]) {
            for node in nodes {
                if let children = node.children {
                    folders.append(node.url)
                    collect(children)
                } else {
                    files.append(node.url)
                }
            }
        }
        collect(nodes)
        self.files = files
        self.folders = folders
        var byPath: [String: URL] = [:]
        for file in files { byPath[FolderPaths.path(file)] = file }
        filesByPath = byPath
    }

    /// The listed file at the same location as `url`.
    public func file(matching url: URL) -> URL? {
        filesByPath[FolderPaths.path(url)]
    }

    /// Whether `url` is a listed folder.
    public func isFolder(_ url: URL) -> Bool {
        let path = FolderPaths.path(url)
        return folders.contains { FolderPaths.path($0) == path }
    }

    /// The listed folders that hold `url`, outermost first.
    public func folders(containing url: URL) -> [URL] {
        let path = FolderPaths.path(url)
        return folders.filter {
            let folder = FolderPaths.path($0)
            return folder != path && FolderPaths.contains(folderPath: folder, itemPath: path)
        }
    }

    /// The file to show first: a README or index file at the top of the
    /// folder, or else the first file.
    public var defaultFile: URL? {
        let top = nodes.filter { !$0.isFolder }
        for wanted in ["readme", "index"] {
            if let node = top.first(where: { $0.url.deletingPathExtension().lastPathComponent.lowercased() == wanted }) {
                return node.url
            }
        }
        return files.first
    }

    /// Lists the Markdown files in `folder`, stopping after `limit` files.
    public static func scan(_ folder: URL, limit: Int = defaultLimit, fileManager: FileManager = .default) -> FolderListing {
        var count = 0
        var truncated = false

        func walk(_ directory: URL, depth: Int) -> [FileNode] {
            guard depth < 64, let names = try? fileManager.contentsOfDirectory(atPath: directory.path) else { return [] }
            var folders: [FileNode] = []
            var files: [FileNode] = []
            for name in names.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
                if truncated { break }
                if name.hasPrefix(".") { continue }
                let item = directory.appendingPathComponent(name, isDirectory: false)
                let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey])
                if values?.isDirectory == true {
                    if values?.isPackage == true || values?.isSymbolicLink == true || FolderListing.skippedFolderNames.contains(name) {
                        continue
                    }
                    let folderURL = directory.appendingPathComponent(name, isDirectory: true)
                    let children = walk(folderURL, depth: depth + 1)
                    if !children.isEmpty {
                        folders.append(FileNode(url: folderURL, name: name, children: children))
                    }
                } else if MarkdownFiles.isMarkdown(item) {
                    if count >= limit {
                        truncated = true
                        break
                    }
                    count += 1
                    files.append(FileNode(url: item, name: name, children: nil))
                }
            }
            return folders + files
        }

        return FolderListing(nodes: walk(folder, depth: 0), truncated: truncated)
    }
}

/// Remembers which file was last shown in each folder.
public final class FolderSelections {
    private let defaults: UserDefaults
    private let key: String
    private let limit: Int

    public init(defaults: UserDefaults = .standard, key: String = "FolderSelections", limit: Int = 50) {
        self.defaults = defaults
        self.key = key
        self.limit = limit
    }

    /// The file last shown in `folder`.
    public func file(in folder: URL) -> URL? {
        let path = FolderPaths.path(folder)
        guard let relative = entries.first(where: { $0.folder == path })?.file, !relative.isEmpty else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true).appendingPathComponent(relative, isDirectory: false)
    }

    /// Saves `file` as the one shown in `folder`, or forgets the folder when
    /// `file` is `nil` or not inside it.
    public func setFile(_ file: URL?, in folder: URL) {
        let path = FolderPaths.path(folder)
        var list = entries.filter { $0.folder != path }
        if let file, let relative = FolderPaths.relativePath(of: file, in: folder), !relative.isEmpty {
            list.insert((path, relative), at: 0)
        }
        entries = Array(list.prefix(limit))
    }

    private var entries: [(folder: String, file: String)] {
        get {
            let stored = defaults.array(forKey: key) as? [[String: String]] ?? []
            return stored.compactMap { entry in
                guard let folder = entry["folder"], let file = entry["file"] else { return nil }
                return (folder, file)
            }
        }
        set {
            defaults.set(newValue.map { ["folder": $0.folder, "file": $0.file] }, forKey: key)
        }
    }
}
