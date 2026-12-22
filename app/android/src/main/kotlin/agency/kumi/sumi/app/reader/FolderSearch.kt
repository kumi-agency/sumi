package agency.kumi.sumi.app.reader

import agency.kumi.sumi.compose.sumiDiagramLabels
import agency.kumi.sumi.ffi.BlockKind
import agency.kumi.sumi.ffi.Document

/** The searchable text of one block of a file: a paragraph, heading, code block or table cell. */
data class SearchPiece(val blockId: ULong, val text: String, val heading: String?)

/** One place where the words were found. [matchStart] and [matchEnd] are in [snippet], in UTF-16 units. */
data class SearchHit(
    val blockId: ULong,
    val heading: String?,
    val snippet: String,
    val matchStart: Int,
    val matchEnd: Int,
)

/** The hits in one file; [matchCount] is more than the hits listed when they were cut. */
data class FileSearchResult(val node: FolderNode, val hits: List<SearchHit>, val matchCount: Int)

/**
 * Finds words in the text of a folder's files, as find in a document does:
 * ignoring case, within one block or table cell at a time.
 */
object FolderSearch {
    /** The hits listed for one file at most; the rest are counted. */
    const val HITS_PER_FILE = 20

    /** The matches counted at most in all files together, so that a common word in a large folder stops early. */
    const val TOTAL_LIMIT = 2000

    /** The shortest query searched for. */
    const val MINIMUM_QUERY_LENGTH = 2

    /** The query as searched, spaces at the ends trimmed; `null` when it is too short. */
    fun normalized(query: String): String? = query.trim().takeIf { it.length >= MINIMUM_QUERY_LENGTH }

    /** Every match of [query] in [pieces], in order: the hits to list and the number of matches. */
    fun search(
        query: String,
        pieces: List<SearchPiece>,
        hitLimit: Int = HITS_PER_FILE,
        countLimit: Int = TOTAL_LIMIT,
    ): Pair<List<SearchHit>, Int> {
        val needle = normalized(query) ?: return emptyList<SearchHit>() to 0
        val hits = ArrayList<SearchHit>()
        var count = 0
        for (piece in pieces) {
            var from = 0
            while (count < countLimit) {
                val found = piece.text.indexOf(needle, from, ignoreCase = true)
                if (found < 0) break
                if (hits.size < hitLimit) hits += hit(piece, found, found + needle.length)
                count++
                from = found + needle.length
            }
            if (count >= countLimit) break
        }
        return hits to count
    }

    private fun hit(piece: SearchPiece, start: Int, end: Int): SearchHit {
        val (snippet, matchStart) = snippet(piece.text, start, end)
        return SearchHit(piece.blockId, piece.heading, snippet, matchStart, matchStart + (end - start))
    }

    /**
     * Up to [before] characters before the match and [after] after it, on
     * one line, cut at spaces where there are some, with an ellipsis where
     * text was cut. Returns the snippet and where the match starts in it.
     */
    fun snippet(text: String, start: Int, end: Int, before: Int = 40, after: Int = 80): Pair<String, Int> {
        var from = maxOf(0, start - before)
        var to = minOf(text.length, end + after)
        // Stay on the match's line.
        val lineStart = text.lastIndexOfAny(charArrayOf('\n', '\r'), start - 1).takeIf { it >= from }
        if (lineStart != null) from = lineStart + 1
        val lineEnd = text.indexOfAny(charArrayOf('\n', '\r'), end).takeIf { it in 0 until to }
        if (lineEnd != null) to = lineEnd
        // Cut at a space, so that words stay whole.
        if (from > 0 && lineStart == null) {
            val space = text.indexOf(' ', from)
            if (space in from until start) from = space + 1
        }
        if (to < text.length && lineEnd == null) {
            val space = text.lastIndexOf(' ', to - 1)
            if (space >= end) to = space
        }
        // Do not cut a character made of two UTF-16 units in half.
        if (from > 0 && text[from].isLowSurrogate()) from--
        if (to < text.length && to > 0 && text[to - 1].isHighSurrogate()) to--

        val leading = if (from > 0 && lineStart == null) "…" else ""
        val trailing = if (to < text.length && lineEnd == null) "…" else ""
        return (leading + text.substring(from, to) + trailing) to (leading.length + start - from)
    }

    /** The text of each block of [document] that shows text, with the heading it is under. */
    fun pieces(document: Document): List<SearchPiece> {
        val pieces = ArrayList<SearchPiece>()
        var heading: String? = null
        fun add(raw: String, blockId: ULong) {
            // An inline formula is one object replacement character in the text; it is not searched.
            val text = raw.replace('\uFFFC', ' ')
            if (text.isNotBlank()) pieces += SearchPiece(blockId, text, heading)
        }
        for (block in document.blocks) {
            when (val kind = block.kind) {
                is BlockKind.Heading -> {
                    heading = block.text.raw.replace("\uFFFC", "").trim()
                    add(block.text.raw, block.id)
                }
                is BlockKind.Paragraph, is BlockKind.CodeBlock -> add(block.text.raw, block.id)
                // Its labels, or its source where it is shown as code.
                is BlockKind.Diagram ->
                    (sumiDiagramLabels(block.text.raw) ?: listOf(block.text.raw)).forEach { add(it, block.id) }
                is BlockKind.Table -> (kind.header + kind.rows.flatMap { it.cells }).forEach { add(it.raw, block.id) }
                else -> Unit
            }
        }
        return pieces
    }
}
