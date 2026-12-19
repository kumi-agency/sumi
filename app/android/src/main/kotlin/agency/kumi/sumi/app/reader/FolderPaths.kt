package agency.kumi.sumi.app.reader

/** Paths inside an opened folder, such as `guide/intro.md`: `/`-separated, from the top of the folder. */
object FolderPaths {
    /**
     * Where [link], a path written in the file at [from], leads: a path from
     * the top of the folder, or `null` when it leads outside the folder or
     * to the folder itself. A link that starts with `/` starts at the top
     * of the folder, as on GitHub.
     */
    fun resolve(from: String, link: String): String? {
        val parts = ArrayList<String>()
        if (!link.startsWith("/")) parts.addAll(from.split('/').dropLast(1).filter { it.isNotEmpty() })
        for (part in link.split('/')) {
            when (part) {
                "", "." -> Unit
                ".." -> if (parts.isEmpty()) return null else parts.removeAt(parts.lastIndex)
                else -> parts.add(part)
            }
        }
        return parts.joinToString("/").takeIf { it.isNotEmpty() }
    }

    /** The folders that hold [path], outermost first: `a` and `a/b` for `a/b/c.md`. */
    fun ancestors(path: String): List<String> {
        val parts = path.split('/')
        return (1 until parts.size).map { parts.subList(0, it).joinToString("/") }
    }
}

/**
 * Finds items of a folder by their path, for images next to a document,
 * which may be in folders that hold no Markdown file. Remembers what it
 * listed. Blocks.
 */
class FolderLookup(private val source: FolderSource, private val rootId: String) {
    private val listed = HashMap<String, List<FolderEntry>?>()

    /** The document id of the item at [path], or `null` when there is none or it cannot be read. */
    @Synchronized
    fun documentId(path: String): String? {
        var id = rootId
        for (name in path.split('/')) {
            val children = listed.getOrPut(id) {
                try {
                    source.children(id)
                } catch (e: Exception) {
                    null
                }
            } ?: return null
            id = children.firstOrNull { it.name == name }?.documentId ?: return null
        }
        return id
    }
}
