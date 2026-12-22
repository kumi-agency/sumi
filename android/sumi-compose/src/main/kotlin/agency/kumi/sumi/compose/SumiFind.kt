package agency.kumi.sumi.compose

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first

/**
 * A match of a find: a range of the text of one row, one table cell or one
 * label of a diagram.
 */
@Immutable
data class SumiMatch(
    /** The id of the item the match is in. */
    val itemId: ULong,
    /** The row of the item in the list the [SumiFindIndex] was built from. */
    val row: Int,
    /**
     * The cell of a table, counted row by row from the header row, or the
     * label of a diagram, in the order they are drawn; 0 for other rows.
     */
    val cell: Int,
    /** Where the match starts in the text of its row or cell, in UTF-16 code units. */
    val start: Int,
    /** Where the match ends, exclusive. */
    val end: Int,
)

/** The matches of a find, in document order. */
@Immutable
data class SumiFindResult(
    val matches: List<SumiMatch>,
    /** `false` when the find stopped at its limit, so there are more matches. */
    val complete: Boolean,
) {
    companion object {
        val Empty = SumiFindResult(emptyList(), complete = true)
    }
}

/**
 * The text of a rendered document that a find searches.
 *
 * It holds the text of each paragraph, heading, list item, code block and
 * raw HTML block, and of each table cell and diagram label, as the rows show it. Each of
 * these is searched on its own, so a match never runs from one block or
 * cell into the next. Rules and images have no text; with [images], the
 * alternative text of images inside a line is not searched either, because
 * the image is shown in its place.
 *
 * Matching ignores case. Building the index and finding read the whole
 * text, so for long documents do both off the main thread.
 *
 * @param items the rows of the document, as given by [sumiItems].
 * @param images whether the document is shown with an image slot
 *   (`imageContent`); build [items] with the same setting.
 */
class SumiFindIndex(items: List<SumiItem>, images: Boolean = false) {
    private class Piece(
        val itemId: ULong,
        val row: Int,
        val cell: Int,
        /** The text with each character case folded, so offsets are the text's own. */
        val folded: String,
        /** Ranges that are not searched, as start and end pairs, in order. */
        val skipped: IntArray,
    )

    private val pieces: List<Piece>

    init {
        val pieces = ArrayList<Piece>(items.size)
        for ((row, item) in items.withIndex()) {
            for ((cell, text) in searchableTexts(item)) {
                if (text.isEmpty()) continue
                val inLine = item.kind == SumiItemKind.Paragraph || item.kind is SumiItemKind.Heading
                val skipped = if (images && inLine) {
                    inlineImages(item.text).flatMap { listOf(it.start, it.end) }.toIntArray()
                } else {
                    IntArray(0)
                }
                pieces.add(Piece(item.id, row, cell, fold(text), skipped))
            }
        }
        this.pieces = pieces
    }

    /** Whether there is any text to search. */
    val isEmpty: Boolean get() = pieces.isEmpty()

    /**
     * The matches of [query], in document order, up to [limit] of them.
     * Matches do not overlap. An empty query has no matches.
     */
    fun find(query: String, limit: Int = DEFAULT_LIMIT): SumiFindResult {
        if (query.isEmpty() || limit <= 0) return SumiFindResult.Empty
        val needle = fold(query)
        val matches = ArrayList<SumiMatch>()
        for (piece in pieces) {
            var from = 0
            while (true) {
                val start = piece.folded.indexOf(needle, from)
                if (start < 0) break
                val end = start + needle.length
                if (piece.overlapsSkipped(start, end)) {
                    from = start + 1
                    continue
                }
                if (matches.size == limit) return SumiFindResult(matches, complete = false)
                matches.add(SumiMatch(piece.itemId, piece.row, piece.cell, start, end))
                from = end
            }
        }
        return SumiFindResult(matches, complete = true)
    }

    private fun Piece.overlapsSkipped(start: Int, end: Int): Boolean {
        var i = 0
        while (i < skipped.size) {
            if (start < skipped[i + 1] && end > skipped[i]) return true
            i += 2
        }
        return false
    }

    companion object {
        /** The most matches [find] returns by default. */
        const val DEFAULT_LIMIT = 10_000

        /**
         * Each character upper cased, then lower cased, as `regionMatches`
         * with `ignoreCase` compares them. The length stays the same, so
         * offsets in the folded text are offsets in the text.
         */
        internal fun fold(text: String): String {
            val chars = CharArray(text.length)
            for (i in text.indices) chars[i] = text[i].uppercaseChar().lowercaseChar()
            return String(chars)
        }
    }
}

/**
 * The texts of [item] that a find searches, with their cell numbers: one for
 * a row of text or code, one per cell for a table, one per label for a
 * diagram, none for rules and images.
 */
internal fun searchableTexts(item: SumiItem): List<Pair<Int, String>> = when (val kind = item.kind) {
    SumiItemKind.Paragraph, is SumiItemKind.Heading, SumiItemKind.Html, is SumiItemKind.Code ->
        listOf(0 to item.text.raw)
    is SumiItemKind.Table -> {
        val columns = kind.columnCount
        (listOf(kind.header) + kind.rows).flatMapIndexed { r, row ->
            List(columns) { c -> (r * columns + c) to (row.getOrNull(c)?.raw ?: "") }
        }
    }
    is SumiItemKind.Diagram ->
        SumiDiagram.labels(kind.source)?.mapIndexed { i, label -> i to label } ?: listOf(0 to kind.source)
    SumiItemKind.Rule, is SumiItemKind.Image, is SumiItemKind.Math -> emptyList()
}

/**
 * The matches of a find, for [SumiDocument] and [SumiColumn] to highlight.
 *
 * @property matches the matches, as found by [SumiFindIndex.find].
 * @property current the match the find is on, drawn in its own color.
 * @property revealId set it to a new value other than 0 to scroll [current]
 *   into view, sideways too inside code blocks and tables; each value
 *   scrolls once. 0 does not scroll.
 */
@Immutable
class SumiFindHighlights(
    val matches: List<SumiMatch>,
    val current: SumiMatch? = null,
    val revealId: Long = 0,
) {
    internal val byItem: Map<ULong, List<SumiMatch>> = matches.groupBy { it.itemId }
}

/** Which revealed match was scrolled to last, shared by the rows of a document. */
internal class RevealTracker {
    var handled: Long = 0
}

/** The current match of a row, to scroll into view once. */
@Immutable
internal data class Reveal(
    val match: SumiMatch,
    val id: Long,
    /** Room to keep above and below the match, such as the document's content padding. */
    val top: Dp,
    val bottom: Dp,
    val tracker: RevealTracker,
) {
    /** Whether this reveal still has to scroll. */
    val pending: Boolean get() = id != 0L && tracker.handled != id
}

/** The find highlights of one row. */
@Immutable
internal data class RowFind(
    val matches: List<SumiMatch>,
    val current: SumiMatch?,
    val reveal: Reveal?,
) {
    fun matchesIn(cell: Int): List<SumiMatch> = matches.filter { it.cell == cell }
}

/** The find highlights of [item], or `null` when it has none. */
internal fun SumiFindHighlights?.forItem(item: SumiItem, revealTop: Dp, revealBottom: Dp, tracker: RevealTracker): RowFind? {
    if (this == null) return null
    val matches = byItem[item.id] ?: return null
    val current = current?.takeIf { it.itemId == item.id }
    val reveal = current?.takeIf { revealId != 0L }?.let { Reveal(it, revealId, revealTop, revealBottom, tracker) }
    return RowFind(matches, current, reveal)
}

/** Room left beside a match scrolled into view. */
internal val revealMargin: Dp = 24.dp

/**
 * This text with [matches] highlighted in the find colors of [theme], and
 * [current] in the color of the current match. Matches are drawn over the
 * text's own colors and backgrounds, such as those of links and inline code.
 */
internal fun AnnotatedString.withFindMatches(
    matches: List<SumiMatch>,
    current: SumiMatch?,
    theme: SumiTheme,
): AnnotatedString {
    if (matches.isEmpty()) return this
    val match = SpanStyle(color = theme.findMatchTextColor, background = theme.findMatchColor)
    val currentMatch = SpanStyle(color = theme.findMatchTextColor, background = theme.findCurrentMatchColor)
    val builder = AnnotatedString.Builder(this)
    for (m in matches) {
        val start = m.start.coerceIn(0, length)
        val end = m.end.coerceIn(start, length)
        if (end > start) builder.addStyle(if (m == current) currentMatch else match, start, end)
    }
    return builder.toAnnotatedString()
}

/**
 * Scrolls a match of a text into view: the text's modifier gets
 * [modifier], and its layouts go to [onTextLayout].
 */
@OptIn(ExperimentalFoundationApi::class)
internal class MatchRevealer {
    private val requester = BringIntoViewRequester()
    private var layout: TextLayoutResult? by mutableStateOf(null)

    val modifier: Modifier = Modifier.bringIntoViewRequester(requester)
    val onTextLayout: (TextLayoutResult) -> Unit = { layout = it }

    /** Waits for the text to be laid out, then scrolls [reveal]'s match into view, once. */
    suspend fun reveal(reveal: Reveal, density: Float) {
        if (!reveal.pending) return
        val text = snapshotFlow { layout }.filterNotNull().first()
        reveal.tracker.handled = reveal.id
        val length = text.layoutInput.text.length
        val start = reveal.match.start.coerceIn(0, length)
        val end = reveal.match.end.coerceIn(start, length)
        if (end <= start) return
        val box = text.getPathForRange(start, end).getBounds()
        val margin = revealMargin.value * density
        requester.bringIntoView(
            Rect(
                left = box.left - margin,
                top = box.top - margin - reveal.top.value * density,
                right = box.right + margin,
                bottom = box.bottom + margin + reveal.bottom.value * density,
            ),
        )
    }
}

/**
 * A [MatchRevealer] for a text that holds [reveal]'s match, or `null` when
 * it holds none. The match is scrolled into view once the text is laid out.
 */
@Composable
internal fun rememberMatchRevealer(reveal: Reveal?): MatchRevealer? =
    if (reveal != null) {
        val revealer = remember { MatchRevealer() }
        val density = LocalDensity.current.density
        LaunchedEffect(reveal.id, reveal.match) { revealer.reveal(reveal, density) }
        revealer
    } else {
        null
    }
