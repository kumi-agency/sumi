package agency.kumi.sumi.app.reader

/** Which files the reader treats as Markdown. */
object MarkdownFiles {
    /** File name extensions of Markdown files, in lower case. */
    val extensions: Set<String> = setOf("md", "markdown", "mdown", "mkd", "mkdn", "mdwn", "mdtext", "mdtxt")

    /** The types apps report for Markdown files. */
    val mimeTypes: Set<String> = setOf("text/markdown", "text/x-markdown")

    /** Whether [path], a file name or a path, names a Markdown file, judged by its extension. */
    fun isMarkdown(path: String): Boolean {
        val name = path.substringAfterLast('/')
        val dot = name.lastIndexOf('.')
        return dot > 0 && name.substring(dot + 1).lowercase() in extensions
    }

    /** Whether a file named [name], of the type [mimeType] if known, is a Markdown file. */
    fun isMarkdown(name: String, mimeType: String?): Boolean =
        isMarkdown(name) || (mimeType != null && mimeType.lowercase() in mimeTypes)
}
