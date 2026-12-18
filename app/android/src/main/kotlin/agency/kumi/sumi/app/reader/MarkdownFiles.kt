package agency.kumi.sumi.app.reader

/** Which files the reader treats as Markdown. */
object MarkdownFiles {
    /** File name extensions of Markdown files, in lower case. */
    val extensions: Set<String> = setOf("md", "markdown", "mdown", "mkd", "mkdn", "mdwn", "mdtext", "mdtxt")

    /** Whether [path], a file name or a path, names a Markdown file, judged by its extension. */
    fun isMarkdown(path: String): Boolean {
        val name = path.substringAfterLast('/')
        val dot = name.lastIndexOf('.')
        return dot > 0 && name.substring(dot + 1).lowercase() in extensions
    }
}
