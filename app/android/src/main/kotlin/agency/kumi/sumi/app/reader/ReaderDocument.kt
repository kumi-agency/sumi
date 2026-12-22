package agency.kumi.sumi.app.reader

import agency.kumi.sumi.compose.SumiFindIndex
import agency.kumi.sumi.compose.SumiItem
import agency.kumi.sumi.compose.sumiItems
import agency.kumi.sumi.ffi.Block
import agency.kumi.sumi.ffi.ParseOptions
import agency.kumi.sumi.ffi.SoftBreak
import agency.kumi.sumi.ffi.parse as parseMarkdown

/** A heading in the outline, with the row of the document it is on. */
data class OutlineEntry(val level: Int, val title: String, val row: Int)

/**
 * A parsed document as the reader shows it.
 *
 * The rows are the rows `SumiDocument` lays out for [blocks] when it is
 * given an image slot, so a row index here is an item index of its list.
 */
class ReaderDocument private constructor(
    /** The content URI of the file, or `null` for shared text. */
    val key: String?,
    val title: String,
    val markdown: String,
    val blocks: List<Block>,
    val items: List<SumiItem>,
    /** The headings, in document order. */
    val outline: List<OutlineEntry>,
    private val anchorTitles: List<String>,
    private val anchorRows: List<Int?>,
    /** The row to show first: where the file was last read, or the heading a link led to. */
    val initialRow: Int,
    /**
     * Where the file is in the folder being read, such as `guide/intro.md`;
     * `null` for a file opened on its own.
     */
    val path: String?,
    /**
     * Set when the document was opened at a place asked for, such as a
     * search result: the reader scrolls to [initialRow] each time this
     * changes, also when the file was already shown.
     */
    val jump: Any? = null,
) {
    /** Stays the same when a file is reloaded; shared text is a document of its own. */
    val identity: Any get() = key ?: this

    /**
     * The text a find searches, built the first time it is needed; build it
     * off the main thread, as finding is.
     */
    val findIndex: SumiFindIndex by lazy { SumiFindIndex(items, images = true) }

    /** The rows of [outline], ascending. */
    val headingRows: List<Int> = outline.map { it.row }

    /** The id of the block on [row]. */
    fun blockAt(row: Int): ULong? = items.getOrNull(row)?.id

    /** The row of the heading a `#fragment` link points to. */
    fun rowForFragment(fragment: String): Int? = HeadingAnchor.index(fragment, anchorTitles)?.let { anchorRows[it] }

    companion object {
        /** Soft breaks as spaces, like a web page, and highlighted code, as in the macOS app. */
        val parseOptions = ParseOptions(softBreak = SoftBreak.SPACE, highlightCode = true, math = true, diagrams = true)

        /**
         * Parses [markdown]. [savedBlock] is where the file was last read;
         * [fragment], from a link, is the heading to show first instead.
         * [path] is where the file is in an opened folder. [block], from a
         * search result, is the block to show first.
         */
        fun from(
            key: String?,
            title: String,
            markdown: String,
            savedBlock: ULong? = null,
            path: String? = null,
            fragment: String? = null,
            block: ULong? = null,
        ): ReaderDocument {
            val document = parseMarkdown(markdown, parseOptions)
            val items = sumiItems(document.blocks, blockImages = true)
            val rows = HashMap<ULong, Int>(items.size * 2)
            items.forEachIndexed { row, item -> rows[item.id] = row }
            val outline = document.toc.mapNotNull { entry ->
                rows[entry.blockId]?.let { OutlineEntry(entry.level.toInt(), entry.text, it) }
            }
            val anchorTitles = document.toc.map { it.text }
            val anchorRows = document.toc.map { rows[it.blockId] }
            val linkedRow = fragment?.let { HeadingAnchor.index(it, anchorTitles) }?.let { anchorRows[it] }
            val ids = items.map(SumiItem::id)
            val searchedRow = block?.let { ReadingPositions.nearest(it, ids) }?.let { rows[it] }
            val initialRow = linkedRow
                ?: searchedRow
                ?: savedBlock
                    ?.let { ReadingPositions.nearest(it, ids) }
                    ?.let { rows[it] }
                ?: 0
            return ReaderDocument(
                key = key,
                title = title,
                markdown = markdown,
                blocks = document.blocks,
                items = items,
                outline = outline,
                anchorTitles = anchorTitles,
                anchorRows = anchorRows,
                initialRow = initialRow,
                path = path,
                jump = if (linkedRow != null || searchedRow != null) Any() else null,
            )
        }
    }
}
