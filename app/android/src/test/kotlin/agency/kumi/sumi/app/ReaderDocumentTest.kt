package agency.kumi.sumi.app

import agency.kumi.sumi.app.reader.OutlineEntry
import agency.kumi.sumi.app.reader.ReaderDocument
import agency.kumi.sumi.compose.SumiItemKind
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Parsing a document for the reader, against the native library built for the host. */
class ReaderDocumentTest {
    private val markdown = """
        # Guide

        Intro text, see [setup](#set-up).

        - one
        - two

        ## Set up

        ![Diagram](https://example.com/d.png)

        > ## Quoted heading

        ## Set up
    """.trimIndent()

    @Test
    fun outlineRowsAreRowsOfTheDocument() {
        val document = ReaderDocument.from("content://x/guide.md", "guide.md", markdown)
        assertEquals(listOf("Guide", "Set up", "Quoted heading", "Set up"), document.outline.map(OutlineEntry::title))
        assertEquals(listOf(1, 2, 2, 2), document.outline.map(OutlineEntry::level))
        for (entry in document.outline) {
            assertTrue(document.items[entry.row].kind is SumiItemKind.Heading)
        }
        assertEquals(document.outline.map { it.row }, document.headingRows)
    }

    @Test
    fun paragraphsWithOnlyAnImageAreImageRows() {
        val document = ReaderDocument.from(null, "Shared", markdown)
        val image = document.items.single { it.kind is SumiItemKind.Image }.kind as SumiItemKind.Image
        assertEquals("https://example.com/d.png", image.image.url)
        assertEquals("Diagram", image.image.alt)
    }

    @Test
    fun fragmentsFindHeadings() {
        val document = ReaderDocument.from(null, "Shared", markdown)
        assertEquals(document.outline[1].row, document.rowForFragment("set-up"))
        assertEquals(document.outline[3].row, document.rowForFragment("set-up-1"))
        assertEquals(document.outline[2].row, document.rowForFragment("Quoted%20heading"))
        assertNull(document.rowForFragment("nowhere"))
    }

    @Test
    fun startsWhereTheFileWasLeft() {
        val first = ReaderDocument.from("k", "guide.md", markdown)
        assertEquals(0, first.initialRow)
        val row = first.outline[1].row
        val saved = first.blockAt(row)!!
        assertEquals(row, ReaderDocument.from("k", "guide.md", markdown, saved).initialRow)
        // After an edit above, the block that now starts after the saved one.
        val edited = ReaderDocument.from("k", "guide.md", "Added.\n\n$markdown", saved)
        assertTrue(edited.items[edited.initialRow].id >= saved)
        // Past the end: the last row.
        val shorter = ReaderDocument.from("k", "guide.md", "# Guide\n", saved)
        assertEquals(0, shorter.initialRow)
    }

    @Test
    fun aLinkStartsAtItsHeading() {
        val first = ReaderDocument.from("k", "guide.md", markdown)
        val saved = first.blockAt(first.outline[1].row)!!
        val linked = ReaderDocument.from("k", "guide.md", markdown, saved, path = "docs/guide.md", fragment = "quoted-heading")
        assertEquals(first.outline[2].row, linked.initialRow)
        assertEquals("docs/guide.md", linked.path)
        // A fragment with no heading falls back to where the file was left.
        assertEquals(first.outline[1].row, ReaderDocument.from("k", "guide.md", markdown, saved, fragment = "nowhere").initialRow)
        assertNull(first.path)
    }

    @Test
    fun sharedTextIsADocumentOfItsOwn() {
        val a = ReaderDocument.from(null, "Shared", "x")
        val b = ReaderDocument.from(null, "Shared", "x")
        assertTrue(a.identity !== b.identity)
        assertEquals("k", ReaderDocument.from("k", "t", "x").identity)
    }
}
