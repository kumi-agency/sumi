package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.parse
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SumiFindIndexTest {
    private fun items(markdown: String, blockImages: Boolean = false) = sumiItems(parse(markdown).blocks, blockImages)

    /** The text each match covers, as shown by its row or cell. */
    private fun matchedTexts(items: List<SumiItem>, matches: List<SumiMatch>): List<String> = matches.map { match ->
        val text = searchableTexts(items[match.row]).first { it.first == match.cell }.second
        text.substring(match.start, match.end)
    }

    @Test
    fun findsInEveryKindOfBlockIgnoringCase() {
        val markdown = """
            # Apple heading

            An apple a day.

            - apple in a list

            > quoted APPLE

            ```
            val Apple = 1
            ```

            | Fruit | Note |
            |---|---|
            | pear | apple pie |

            ---
        """.trimIndent()
        val items = items(markdown)
        val result = SumiFindIndex(items).find("aPPle")
        assertTrue(result.complete)
        assertEquals(listOf("Apple", "apple", "apple", "APPLE", "Apple", "apple"), matchedTexts(items, result.matches))
        assertEquals(
            listOf("Apple heading", "An apple a day.", "apple in a list", "quoted APPLE", "val Apple = 1"),
            result.matches.dropLast(1).map { items[it.row].text.raw },
        )
        // Cells count row by row from the header: Fruit, Note, pear, apple pie.
        val cell = result.matches.last()
        assertTrue(items[cell.row].kind is SumiItemKind.Table)
        assertEquals(Triple(3, 0, 5), Triple(cell.cell, cell.start, cell.end))
        assertEquals(items[cell.row].id, cell.itemId)
    }

    @Test
    fun matchesDoNotOverlapAndCountUtf16() {
        val items = items("👩‍👩‍👧 aaaa")
        val matches = SumiFindIndex(items).find("aa").matches
        assertEquals(listOf(9 to 11, 11 to 13), matches.map { it.start to it.end })
    }

    @Test
    fun matchesStayInOneBlockOrCell() {
        val index = SumiFindIndex(items("foo\n\nbar\n\n| ab | cd |\n|---|---|\n| ef | gh |\n"))
        assertTrue(index.find("foobar").matches.isEmpty())
        assertTrue(index.find("bc").matches.isEmpty())
        assertTrue(index.find("fg").matches.isEmpty())
        assertEquals(1, index.find("gh").matches.size)
    }

    @Test
    fun foldsCaseBeyondAscii() {
        val index = SumiFindIndex(items("ÄRGER und Straße"))
        assertEquals(1, index.find("ärger").matches.size)
        assertEquals(1, index.find("STRAßE").matches.size)
    }

    @Test
    fun stopsAtTheLimit() {
        val index = SumiFindIndex(items("a a a a a"))
        val limited = index.find("a", limit = 3)
        assertEquals(3, limited.matches.size)
        assertFalse(limited.complete)
        val exact = index.find("a", limit = 5)
        assertEquals(5, exact.matches.size)
        assertTrue(exact.complete)
    }

    @Test
    fun emptyQueriesAndRulesFindNothing() {
        val index = SumiFindIndex(items("text\n\n---\n"))
        assertEquals(SumiFindResult.Empty, index.find(""))
        assertTrue(index.find("-").matches.isEmpty())
    }

    @Test
    fun theTextOfShownImagesIsNotSearched() {
        val markdown = "![apple](a.png)\n\nan ![apple](b.png) apple\n"
        // Without an image slot, images show their alternative text.
        assertEquals(3, SumiFindIndex(items(markdown)).find("apple").matches.size)
        val shown = items(markdown, blockImages = true)
        val matches = SumiFindIndex(shown, images = true).find("apple").matches
        assertEquals(1, matches.size)
        assertEquals("an apple apple".length - "apple".length, matches[0].start)
    }
}
