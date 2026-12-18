package agency.kumi.sumi.app.reader

/** Follows which section of a document is being read. */
object Outline {
    /**
     * The heading whose section contains row [top]: the last of
     * [headingRows] (rows of the headings in document order, ascending) at or
     * before [top]. `null` before the first heading.
     */
    fun currentHeading(headingRows: List<Int>, top: Int): Int? {
        var low = 0
        var high = headingRows.size
        while (low < high) {
            val mid = (low + high) / 2
            if (headingRows[mid] <= top) low = mid + 1 else high = mid
        }
        return if (low == 0) null else low - 1
    }
}
