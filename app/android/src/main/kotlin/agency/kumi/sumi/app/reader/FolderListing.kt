package agency.kumi.sumi.app.reader

import java.text.Collator

/** An item of a folder, as the app that holds the folder lists it. */
data class FolderEntry(
    /** The item's id with its app (a document id of the storage access framework). */
    val documentId: String,
    val name: String,
    val isFolder: Boolean,
    /** The item's type, as its app reports it, if it does. */
    val mimeType: String? = null,
)

/** Lists the items of folders. */
fun interface FolderSource {
    /** The items of the folder [documentId]. Throws when the folder cannot be read. Blocks. */
    fun children(documentId: String): List<FolderEntry>
}

/** A Markdown file, or a folder that holds some, in a [FolderListing]. */
data class FolderNode(
    val name: String,
    /** Where the item is in the opened folder, such as `guide/intro.md`. */
    val path: String,
    val documentId: String,
    /** The files and folders inside a folder; `null` for a file. */
    val children: List<FolderNode>?,
) {
    val isFolder: Boolean get() = children != null
}

/** A row of the file list: a node, how deep it is, and whether a folder is shown open. */
data class FolderRow(val node: FolderNode, val depth: Int, val isExpanded: Boolean)

/**
 * The Markdown files in a folder and its subfolders, as a tree, as the
 * macOS app lists them.
 *
 * Hidden files and folders (names starting with a dot) and `node_modules`
 * folders are left out, and so are folders that hold no Markdown file.
 * Folders come before files; each is sorted by [NaturalOrder].
 */
class FolderListing(val nodes: List<FolderNode>, val truncated: Boolean) {
    /** Every file, in the order of the tree. */
    val files: List<FolderNode>
    private val filesById: Map<String, FolderNode>
    private val filesByPath: Map<String, FolderNode>

    init {
        val files = ArrayList<FolderNode>()
        fun collect(nodes: List<FolderNode>) {
            for (node in nodes) {
                val children = node.children
                if (children != null) collect(children) else files.add(node)
            }
        }
        collect(nodes)
        this.files = files
        filesById = files.associateBy { it.documentId }
        // The first file wins when an app lists two files with the same name.
        filesByPath = files.reversed().associateBy { it.path }
    }

    /** The listed file with [documentId]. */
    fun file(documentId: String?): FolderNode? = documentId?.let(filesById::get)

    /** The listed file at [path], such as `guide/intro.md`. */
    fun fileAt(path: String): FolderNode? = filesByPath[path]

    /** The file to show first: a README or index file at the top of the folder, or else the first file. */
    val defaultFile: FolderNode?
        get() {
            val top = nodes.filter { !it.isFolder }
            for (wanted in listOf("readme", "index")) {
                top.firstOrNull { it.name.substringBeforeLast('.').lowercase() == wanted }?.let { return it }
            }
            return files.firstOrNull()
        }

    /** The rows to show when the folders whose paths are in [expanded] are open. */
    fun rows(expanded: Set<String>): List<FolderRow> {
        val rows = ArrayList<FolderRow>()
        fun add(nodes: List<FolderNode>, depth: Int) {
            for (node in nodes) {
                val open = node.isFolder && node.path in expanded
                rows.add(FolderRow(node, depth, open))
                if (open) add(node.children.orEmpty(), depth + 1)
            }
        }
        add(nodes, 0)
        return rows
    }

    override fun equals(other: Any?): Boolean =
        other is FolderListing && other.truncated == truncated && other.nodes == nodes

    override fun hashCode(): Int = nodes.hashCode() * 31 + truncated.hashCode()

    companion object {
        val Empty = FolderListing(emptyList(), truncated = false)

        /** How many files a listing holds at most. */
        const val LIMIT = 5000

        /** Folders the listing does not look into. */
        val skippedFolderNames: Set<String> = setOf("node_modules")

        private const val MAX_DEPTH = 64

        /**
         * Lists the Markdown files in the folder [rootId] of [source],
         * stopping after [limit] files. Throws when the folder itself cannot
         * be read; subfolders that cannot be read are left out. Blocks.
         */
        fun scan(source: FolderSource, rootId: String, limit: Int = LIMIT): FolderListing {
            var count = 0
            var truncated = false
            // Each item once, so that a folder that holds itself ends.
            val seen = HashSet<String>()
            seen.add(rootId)

            fun walk(entries: List<FolderEntry>, prefix: String, depth: Int): List<FolderNode> {
                val folders = ArrayList<FolderNode>()
                val files = ArrayList<FolderNode>()
                for (entry in entries.sortedWith(compareBy(NaturalOrder) { it.name })) {
                    if (truncated) break
                    if (entry.name.isEmpty() || entry.name.startsWith(".")) continue
                    val path = prefix + entry.name
                    if (entry.isFolder) {
                        if (entry.name in skippedFolderNames || depth + 1 >= MAX_DEPTH) continue
                        if (!seen.add(entry.documentId)) continue
                        val inner = try {
                            source.children(entry.documentId)
                        } catch (e: Exception) {
                            continue
                        }
                        val children = walk(inner, "$path/", depth + 1)
                        if (children.isNotEmpty()) folders.add(FolderNode(entry.name, path, entry.documentId, children))
                    } else if (MarkdownFiles.isMarkdown(entry.name, entry.mimeType)) {
                        if (!seen.add(entry.documentId)) continue
                        if (count >= limit) {
                            truncated = true
                            break
                        }
                        count += 1
                        files.add(FolderNode(entry.name, path, entry.documentId, null))
                    }
                }
                return folders + files
            }

            return FolderListing(walk(source.children(rootId), "", 0), truncated)
        }
    }
}

/**
 * Orders names as file managers do: ignoring case, and numbers by their
 * value, so `2.md` comes before `10.md`.
 */
object NaturalOrder : Comparator<String> {
    private val collator: Collator = Collator.getInstance().apply { strength = Collator.SECONDARY }

    override fun compare(a: String, b: String): Int {
        val left = chunks(a)
        val right = chunks(b)
        for (i in 0 until minOf(left.size, right.size)) {
            val x = left[i]
            val y = right[i]
            val order = if (x[0].isAsciiDigit() && y[0].isAsciiDigit()) compareNumbers(x, y) else synchronized(collator) { collator.compare(x, y) }
            if (order != 0) return order
        }
        if (left.size != right.size) return left.size.compareTo(right.size)
        return a.compareTo(b)
    }

    private fun Char.isAsciiDigit() = this in '0'..'9'

    /** Runs of digits and runs of other characters. */
    private fun chunks(text: String): List<String> {
        val chunks = ArrayList<String>()
        var start = 0
        for (i in 1..text.length) {
            if (i == text.length || text[i].isAsciiDigit() != text[i - 1].isAsciiDigit()) {
                if (i > start) chunks.add(text.substring(start, i))
                start = i
            }
        }
        return chunks
    }

    private fun compareNumbers(x: String, y: String): Int {
        val a = x.trimStart('0')
        val b = y.trimStart('0')
        if (a.length != b.length) return a.length.compareTo(b.length)
        val order = a.compareTo(b)
        // 01 after 1.
        return if (order != 0) order else x.length.compareTo(y.length)
    }
}
