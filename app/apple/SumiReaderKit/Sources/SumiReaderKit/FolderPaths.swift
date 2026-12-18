import Foundation

/// Compares file locations by their path components, so that `/a/bc` is not
/// taken to be inside `/a/b`.
public enum FolderPaths {
    /// The standardized path of `url`, without a trailing slash.
    public static func path(_ url: URL) -> String {
        url.standardizedFileURL.path
    }

    /// Whether `item` is `folder` itself or inside it, at any depth.
    public static func contains(_ folder: URL, _ item: URL) -> Bool {
        contains(folderPath: path(folder), itemPath: path(item))
    }

    /// Whether the path `item` is the path `folder` or inside it.
    public static func contains(folderPath folder: String, itemPath item: String) -> Bool {
        let outer = components(folder)
        let inner = components(item)
        return inner.count >= outer.count && Array(inner.prefix(outer.count)) == outer
    }

    /// The path of `item` relative to `folder`, such as `guide/intro.md`, or
    /// `nil` when `item` is not inside `folder`. Empty for the folder itself.
    public static func relativePath(of item: URL, in folder: URL) -> String? {
        let outer = components(path(folder))
        let inner = components(path(item))
        guard inner.count >= outer.count, Array(inner.prefix(outer.count)) == outer else { return nil }
        return inner.dropFirst(outer.count).joined(separator: "/")
    }

    /// The deepest folder that holds both `a` and `b`; `/` when they share
    /// nothing else.
    public static func commonAncestor(_ a: URL, _ b: URL) -> URL {
        let first = components(path(a))
        let second = components(path(b))
        var count = 0
        while count < min(first.count, second.count), first[count] == second[count] {
            count += 1
        }
        return URL(fileURLWithPath: "/" + first.prefix(count).joined(separator: "/"), isDirectory: true)
    }

    private static func components(_ path: String) -> [String] {
        path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
    }
}
