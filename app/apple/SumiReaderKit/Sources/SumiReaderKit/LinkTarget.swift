import Foundation

/// Where a link in a document leads, relative to the file it is in.
public enum LinkTarget: Equatable {
    /// A heading of the same document, such as `#installation`. The
    /// fragment is as written, still percent encoded.
    case heading(fragment: String)
    /// Another Markdown file, opened in the reader, with the fragment of the
    /// link if it has one.
    case document(URL, fragment: String?)
    /// Any other local file or folder, opened by the system.
    case file(URL)
    /// A web page, a mail address or a link to another app, opened by the
    /// system.
    case external(URL)

    /// Resolves `url`, a link target as written in a document, against
    /// `documentURL`, the file URL of that document.
    ///
    /// Returns `nil` for a relative link when the document has no file URL,
    /// and for a link that is only a query.
    public init?(url: URL, documentURL: URL?) {
        if let scheme = url.scheme?.lowercased(), scheme != "file" {
            self = .external(url)
            return
        }
        let resolved: URL
        if url.scheme != nil {
            resolved = url
        } else if url.path.isEmpty {
            guard let fragment = url.fragment, !fragment.isEmpty else { return nil }
            self = .heading(fragment: fragment)
            return
        } else {
            guard let documentURL, let absolute = URL(string: url.relativeString, relativeTo: documentURL)?.absoluteURL
            else { return nil }
            resolved = absolute
        }
        let file = URL(fileURLWithPath: resolved.path)
        if MarkdownFiles.isMarkdown(file) {
            let fragment = resolved.fragment.flatMap { $0.isEmpty ? nil : $0 }
            self = .document(file, fragment: fragment)
        } else {
            self = .file(file)
        }
    }
}

/// Resolves the source of an image in a document.
public enum ResourceURL {
    /// Web, file and data URLs are kept; a relative path is resolved
    /// against the folder of `documentURL`. Returns `nil` for other schemes,
    /// and for a relative path when the document has no file URL.
    public static func resolve(_ url: URL, documentURL: URL?) -> URL? {
        if let scheme = url.scheme?.lowercased() {
            return ["http", "https", "file", "data"].contains(scheme) ? url : nil
        }
        guard let documentURL else { return nil }
        return URL(string: url.relativeString, relativeTo: documentURL)?.absoluteURL
    }
}
