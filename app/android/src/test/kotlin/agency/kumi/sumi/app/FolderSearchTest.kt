package agency.kumi.sumi.app

import agency.kumi.sumi.app.reader.FolderSearch
import agency.kumi.sumi.app.reader.ReaderDocument
import agency.kumi.sumi.app.reader.SearchHit
import agency.kumi.sumi.app.reader.SearchPiece
import agency.kumi.sumi.ffi.parse
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

// Diagrams keep their labels in an Android cache, which needs Robolectric.
@RunWith(AndroidJUnit4::class)
class FolderSearchTest {
    private fun piece(text: String, block: Long = 1, heading: String? = null) = SearchPiece(block.toULong(), text, heading)

    private fun SearchHit.matched(): String = snippet.substring(matchStart, matchEnd)

    @Test
    fun findsWordsIgnoringCase() {
        val pieces = listOf(piece("The Cafe opens at nine.", 1, "Hours"), piece("A CAFE in the park.", 2, "Places"), piece("Nothing.", 3))
        val (hits, count) = FolderSearch.search("cafe", pieces)
        assertEquals(2, count)
        assertEquals(listOf(1uL, 2uL), hits.map { it.blockId })
        assertEquals(listOf("Hours", "Places"), hits.map { it.heading })
        assertEquals(listOf("Cafe", "CAFE"), hits.map { it.matched() })
    }

    @Test
    fun findsEveryMatchInAPieceAndCountsPastTheListedHits() {
        val (hits, count) = FolderSearch.search("ab", listOf(piece("ab ab ab ab")), hitLimit = 2, countLimit = 3)
        assertEquals(2, hits.size)
        assertEquals(3, count)
    }

    @Test
    fun ignoresQueriesThatAreTooShort() {
        assertNull(FolderSearch.normalized(" a "))
        assertEquals("go", FolderSearch.normalized("  go "))
        assertEquals(0, FolderSearch.search("a", listOf(piece("a a"))).second)
    }

    @Test
    fun aMatchDoesNotRunFromOnePieceIntoTheNext() {
        assertEquals(0, FolderSearch.search("endstart", listOf(piece("the end"), piece("start"))).second)
    }

    @Test
    fun cutsLongTextAtWordsAroundTheMatch() {
        val text = "lorem ipsum ".repeat(20) + "needle" + " dolor sit".repeat(20)
        val hit = FolderSearch.search("needle", listOf(piece(text))).first.single()
        assertTrue(hit.snippet, hit.snippet.startsWith("…") && hit.snippet.endsWith("…"))
        assertEquals("needle", hit.matched())
        val words = hit.snippet.trim('…').split(' ')
        assertTrue(hit.snippet, words.all { it in setOf("lorem", "ipsum", "needle", "dolor", "sit") })
    }

    @Test
    fun keepsToTheLineOfTheMatchInCode() {
        val hit = FolderSearch.search("needle", listOf(piece("let a = 1\nlet needle = 2\nlet b = 3"))).first.single()
        assertEquals("let needle = 2", hit.snippet)
        assertEquals("needle", hit.matched())
    }

    @Test
    fun showsShortTextWhole() {
        val hit = FolderSearch.search("two", listOf(piece("one two three"))).first.single()
        assertEquals("one two three", hit.snippet)
        assertEquals(4, hit.matchStart)
    }

    @Test
    fun searchesTheLabelsOfDiagrams() {
        val document = parse(
            "```mermaid\nflowchart LR\n  A[Kettle] --> B[Teapot]\n```\n\n```mermaid\nbroken kettle\n```\n",
            ReaderDocument.parseOptions,
        )
        val pieces = FolderSearch.pieces(document)
        assertEquals(listOf("Kettle", "broken kettle"), FolderSearch.search("kettle", pieces).first.map { it.snippet })
        assertEquals(0, FolderSearch.search("flowchart", pieces).second)
    }

    @Test
    fun searchesHeadingsParagraphsCodeAndTableCellsUnderTheirHeadings() {
        val document = parse(
            "# Guide\n\nIntro words.\n\n## Setup\n\n- item words\n\n```\ncode words\n```\n\n| A | B |\n|---|---|\n| cell words | x |\n\n> quoted words\n",
            ReaderDocument.parseOptions,
        )
        val pieces = FolderSearch.pieces(document)
        val found = FolderSearch.search("words", pieces).first
        assertEquals(
            listOf("Intro words.", "item words", "code words", "cell words", "quoted words"),
            found.map { it.snippet },
        )
        assertEquals(listOf("Guide", "Setup", "Setup", "Setup", "Setup"), found.map { it.heading })
        // Each hit points at a block of the document.
        val ids = document.blocks.map { it.id }.toSet()
        assertTrue(found.all { it.blockId in ids })
    }
}
