import Foundation

/// Which files the reader opens itself.
public enum MarkdownFiles {
    /// File name extensions of Markdown files, in lower case.
    public static let extensions: Set<String> = [
        "md", "markdown", "mdown", "mkd", "mkdn", "mdwn", "mdtext", "mdtxt",
    ]

    /// Whether `url` names a Markdown file, judged by its extension.
    public static func isMarkdown(_ url: URL) -> Bool {
        extensions.contains(url.pathExtension.lowercased())
    }
}
