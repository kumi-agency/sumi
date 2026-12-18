package agency.kumi.sumi.app

import agency.kumi.sumi.app.reader.DocumentFind
import agency.kumi.sumi.app.reader.FindPosition
import agency.kumi.sumi.compose.SumiFindResult
import agency.kumi.sumi.compose.SumiMatch
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith

/** Moving between the matches of a find. */
@RunWith(AndroidJUnit4::class)
class DocumentFindTest {
    private fun match(row: Int, cell: Int = 0, start: Int = 0) = SumiMatch(row.toULong(), row, cell, start, start + 1)

    @Test
    fun startsAtTheFirstMatchFromAPlace() {
        val matches = listOf(match(1), match(3, 0, 2), match(3, 1, 0), match(5))
        fun first(from: FindPosition) = DocumentFind.firstAtOrAfter(matches, from)
        assertEquals(-1, DocumentFind.firstAtOrAfter(emptyList(), FindPosition(0)))
        assertEquals(0, first(FindPosition(0)))
        assertEquals(1, first(FindPosition(2)))
        assertEquals(1, first(FindPosition(3, 0, 2)))
        assertEquals(2, first(FindPosition(3, 0, 3)))
        assertEquals(3, first(FindPosition(4)))
        // After the last match, back to the first.
        assertEquals(0, first(FindPosition(6)))
    }

    @Test
    fun movesBetweenMatchesAndScrollsForNewQueriesOnly() {
        val find = DocumentFind(open = true)
        val result = SumiFindResult(listOf(match(1), match(2), match(3)), complete = true)
        find.updateQuery("a")
        find.show("a", result, FindPosition(2))
        assertEquals(1, find.currentIndex)
        assertEquals(1L, find.revealId)

        find.next()
        assertEquals(2, find.currentIndex)
        find.next()
        assertEquals(0, find.currentIndex)
        find.previous()
        assertEquals(2, find.currentIndex)
        assertEquals(4L, find.revealId)
        assertEquals(match(3), find.highlights()?.current)

        // The same query again, as when the file is read again, stays put.
        find.show("a", result, FindPosition(find.current!!))
        assertEquals(2, find.currentIndex)
        assertEquals(4L, find.revealId)

        find.show("ab", SumiFindResult.Empty, FindPosition(0))
        assertEquals(-1, find.currentIndex)
        assertNull(find.highlights())
        find.next()
        assertEquals(-1, find.currentIndex)

        find.close()
        assertFalse(find.isOpen)
        assertEquals("", find.query)
    }
}
