package agency.kumi.sumi.app.reader

/** Where a link in a document leads. */
sealed interface LinkTarget {
    /** A heading of the same document, such as `#installation`. The fragment is as written, still percent encoded. */
    data class Heading(val fragment: String) : LinkTarget

    /**
     * Another file, by a path relative to the document (or an absolute path
     * of a `file:` URL, then [fromFileUrl] is set), percent decoded, with
     * the link's fragment if it has one.
     */
    data class File(val path: String, val fragment: String?, val fromFileUrl: Boolean = false) : LinkTarget {
        /** Whether the link leads to a Markdown file, which the reader would open itself. */
        val isMarkdown: Boolean get() = MarkdownFiles.isMarkdown(path)
    }

    /** A web page, a mail address or a link to another app, opened by the system. */
    data class External(val url: String) : LinkTarget

    companion object {
        private val scheme = Regex("^([A-Za-z][A-Za-z0-9+.-]*):")

        /**
         * Reads [url], a link target as written in a document. Returns `null`
         * for an empty link, a bare `#` and a link that is only a query.
         */
        fun parse(url: String): LinkTarget? {
            val link = url.trim()
            if (link.isEmpty()) return null
            val match = scheme.find(link)
            var rest = link
            if (match != null) {
                if (!match.groupValues[1].equals("file", ignoreCase = true)) return External(link)
                rest = link.substring(match.value.length).removePrefix("//")
            }
            val hash = rest.indexOf('#')
            val fragment = if (hash >= 0) rest.substring(hash + 1) else null
            val path = (if (hash >= 0) rest.substring(0, hash) else rest).substringBefore('?')
            if (path.isEmpty()) {
                if (match != null || hash != 0 || fragment.isNullOrEmpty()) return null
                return Heading(fragment)
            }
            return File(PercentDecoding.decode(path) ?: path, fragment?.takeIf { it.isNotEmpty() }, fromFileUrl = match != null)
        }
    }
}
