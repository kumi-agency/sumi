package agency.kumi.sumi.app.reader

import agency.kumi.sumi.compose.SumiFindHighlights
import agency.kumi.sumi.compose.SumiFindResult
import agency.kumi.sumi.compose.SumiMatch
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.setValue

/** A place in a document's text: a row, a table cell in it and an offset. */
data class FindPosition(val row: Int, val cell: Int = 0, val offset: Int = 0) : Comparable<FindPosition> {
    constructor(match: SumiMatch) : this(match.row, match.cell, match.start)

    override fun compareTo(other: FindPosition): Int =
        compareValuesBy(this, other, FindPosition::row, FindPosition::cell, FindPosition::offset)
}

/**
 * The find in the document being read: whether its bar is open, what it
 * looks for, the matches and the one it is on.
 *
 * Moving to another match, or finding new text, asks the document to scroll
 * the current match into view by changing [revealId].
 */
@Stable
class DocumentFind(open: Boolean = false, query: String = "") {
    var isOpen: Boolean by mutableStateOf(open)
        private set

    var query: String by mutableStateOf(query)
        private set

    var result: SumiFindResult by mutableStateOf(SumiFindResult.Empty)
        private set

    /** The index of the current match in [result], or -1 when there is none. */
    var currentIndex: Int by mutableIntStateOf(-1)
        private set

    /** Changes each time the current match should be scrolled into view. */
    var revealId: Long by mutableLongStateOf(0L)
        private set

    /** Changes each time the find field should take the focus. */
    var focusRequests: Int by mutableIntStateOf(0)
        private set

    /** The query whose result is shown, so that a new result for the same query does not scroll. */
    private var shownQuery: String? = null

    val current: SumiMatch? get() = result.matches.getOrNull(currentIndex)

    val matchCount: Int get() = result.matches.size

    /** Opens the bar, or puts the focus back in its field. */
    fun open() {
        isOpen = true
        focusRequests += 1
    }

    /** Closes the bar and forgets the query. */
    fun close() {
        isOpen = false
        query = ""
        result = SumiFindResult.Empty
        currentIndex = -1
        shownQuery = null
    }

    fun updateQuery(text: String) {
        query = text
    }

    /**
     * Shows [result], the matches of [query], on the first match at or after
     * [from], or on the first match when there is none after it. A result
     * for a new query scrolls to that match; one for the same query, as when
     * the file was read again, does not.
     */
    fun show(query: String, result: SumiFindResult, from: FindPosition) {
        this.result = result
        currentIndex = firstAtOrAfter(result.matches, from)
        if (query != shownQuery && currentIndex >= 0) revealId += 1
        shownQuery = query
    }

    /** Moves to the next match, after the last one to the first. */
    fun next() = step(1)

    /** Moves to the previous match, before the first one to the last. */
    fun previous() = step(-1)

    private fun step(by: Int) {
        val count = matchCount
        if (count == 0) return
        currentIndex = if (currentIndex < 0) 0 else Math.floorMod(currentIndex + by, count)
        revealId += 1
    }

    /** The matches for the document to highlight, or `null` when there are none. */
    fun highlights(): SumiFindHighlights? =
        if (isOpen && matchCount > 0) SumiFindHighlights(result.matches, current, revealId) else null

    companion object {
        /** Keeps whether the bar is open and its query across configuration changes. */
        val Saver: Saver<DocumentFind, Any> = listSaver(
            save = { listOf(it.isOpen, it.query) },
            restore = { DocumentFind(it[0] as Boolean, it[1] as String) },
        )

        /**
         * The index of the first of [matches] at or after [from]; 0 when they
         * are all before it, -1 when there are none. [matches] are in
         * document order.
         */
        fun firstAtOrAfter(matches: List<SumiMatch>, from: FindPosition): Int {
            if (matches.isEmpty()) return -1
            var low = 0
            var high = matches.size
            while (low < high) {
                val middle = (low + high) / 2
                if (FindPosition(matches[middle]) < from) low = middle + 1 else high = middle
            }
            return if (low == matches.size) 0 else low
        }
    }
}
