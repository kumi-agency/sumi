package agency.kumi.sumi.app

import agency.kumi.sumi.app.reader.DataUrl
import agency.kumi.sumi.app.reader.HeadingAnchor
import agency.kumi.sumi.app.reader.LinkTarget
import agency.kumi.sumi.app.reader.MarkdownFiles
import agency.kumi.sumi.app.reader.Outline
import agency.kumi.sumi.app.reader.PercentDecoding
import agency.kumi.sumi.app.reader.ReadingPositions
import agency.kumi.sumi.app.reader.TextDecoding
import agency.kumi.sumi.app.reader.readAtMost
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream

/** The reader's logic that needs neither Android nor the native library. */
class ReaderLogicTest {
    private fun bytes(vararg values: Int) = ByteArray(values.size) { values[it].toByte() }

    @Test
    fun decodesUtf8AndDropsItsByteOrderMark() {
        assertEquals("# 标题", TextDecoding.decode("# 标题".toByteArray()))
        assertEquals("a", TextDecoding.decode(bytes(0xEF, 0xBB, 0xBF, 0x61)))
        assertEquals("", TextDecoding.decode(ByteArray(0)))
    }

    @Test
    fun decodesUtf16WithByteOrderMarks() {
        assertEquals("hé", TextDecoding.decode(bytes(0xFF, 0xFE) + "hé".toByteArray(Charsets.UTF_16LE)))
        assertEquals("hé", TextDecoding.decode(bytes(0xFE, 0xFF) + "hé".toByteArray(Charsets.UTF_16BE)))
    }

    @Test
    fun readsInvalidUtf8AsWindows1252() {
        assertEquals("café “x”", TextDecoding.decode(bytes(0x63, 0x61, 0x66, 0xE9, 0x20, 0x93, 0x78, 0x94)))
    }

    @Test
    fun tellsBinaryFromText() {
        assertTrue(TextDecoding.looksBinary(bytes(0x89, 0x50, 0x4E, 0x47, 0x00, 0x01)))
        assertFalse(TextDecoding.looksBinary("# Title\n".toByteArray()))
        assertFalse(TextDecoding.looksBinary(bytes(0xFF, 0xFE) + "ab".toByteArray(Charsets.UTF_16LE)))
        // Only the start of a file is looked at.
        assertFalse(TextDecoding.looksBinary(ByteArray(9000) { 0x61.toByte() }.also { it[8999] = 0 }))
    }

    @Test
    fun recognizesMarkdownFiles() {
        assertTrue(MarkdownFiles.isMarkdown("README.md"))
        assertTrue(MarkdownFiles.isMarkdown("docs/Guide.MARKDOWN"))
        assertTrue(MarkdownFiles.isMarkdown("notes.mdown"))
        assertFalse(MarkdownFiles.isMarkdown("notes.txt"))
        assertFalse(MarkdownFiles.isMarkdown("md"))
        assertFalse(MarkdownFiles.isMarkdown(".md"))
        assertFalse(MarkdownFiles.isMarkdown("dir.md/file"))
    }

    @Test
    fun makesGitHubStyleAnchors() {
        assertEquals("getting-started", HeadingAnchor.slug("Getting Started!"))
        assertEquals("c--rust", HeadingAnchor.slug("C++ & Rust"))
        assertEquals("标题-一", HeadingAnchor.slug("标题 一"))
        assertEquals("snake_case-and-kebab-case", HeadingAnchor.slug("snake_case and kebab-case"))
        assertEquals(listOf("a", "a-1", "b", "a-2"), HeadingAnchor.anchors(listOf("A", "A", "B", "A")))
    }

    @Test
    fun findsTheHeadingOfAFragment() {
        val titles = listOf("Intro", "Getting Started", "Intro", "标题")
        assertEquals(1, HeadingAnchor.index("getting-started", titles))
        assertEquals(1, HeadingAnchor.index("Getting%20Started", titles))
        assertEquals(2, HeadingAnchor.index("intro-1", titles))
        assertEquals(3, HeadingAnchor.index("%E6%A0%87%E9%A2%98", titles))
        assertNull(HeadingAnchor.index("missing", titles))
    }

    @Test
    fun followsTheCurrentHeading() {
        val rows = listOf(2, 5, 9)
        assertNull(Outline.currentHeading(rows, 0))
        assertEquals(0, Outline.currentHeading(rows, 2))
        assertEquals(1, Outline.currentHeading(rows, 6))
        assertEquals(2, Outline.currentHeading(rows, 100))
        assertNull(Outline.currentHeading(emptyList(), 3))
    }

    @Test
    fun readsLinkTargets() {
        assertEquals(LinkTarget.Heading("intro"), LinkTarget.parse("#intro"))
        assertEquals(LinkTarget.External("https://example.com/a#b"), LinkTarget.parse(" https://example.com/a#b "))
        assertEquals(LinkTarget.External("mailto:someone@example.com"), LinkTarget.parse("mailto:someone@example.com"))
        assertEquals(LinkTarget.File("other.md", "part"), LinkTarget.parse("other.md#part"))
        assertEquals(LinkTarget.File("docs/a b.md", null), LinkTarget.parse("docs/a%20b.md?x=1"))
        assertEquals(LinkTarget.File("/tmp/a.md", null, fromFileUrl = true), LinkTarget.parse("file:///tmp/a.md"))
        assertTrue((LinkTarget.parse("../guide.markdown") as LinkTarget.File).isMarkdown)
        assertFalse((LinkTarget.parse("image.png") as LinkTarget.File).isMarkdown)
        assertNull(LinkTarget.parse(""))
        assertNull(LinkTarget.parse("#"))
        assertNull(LinkTarget.parse("?page=2"))
    }

    @Test
    fun decodesPercentEscapes() {
        assertEquals("a b+c", PercentDecoding.decode("a%20b+c"))
        assertEquals("100%", PercentDecoding.decode("100%"))
        assertEquals("%zz", PercentDecoding.decode("%zz"))
        assertNull(PercentDecoding.decode("%FF"))
    }

    @Test
    fun readsDataUrls() {
        val png = DataUrl.bytes("data:image/png;base64,iVBORw0K\nGgo=")!!
        assertArrayEquals(bytes(0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A), png)
        assertEquals("Hello World", String(DataUrl.bytes("data:,Hello%20World")!!))
        assertNull(DataUrl.bytes("https://example.com/a.png"))
        assertNull(DataUrl.bytes("data:image/png;base64"))
    }

    @Test
    fun findsTheNearestBlock() {
        val ids = listOf(10uL, 20uL, 30uL)
        assertEquals(20uL, ReadingPositions.nearest(20uL, ids))
        assertEquals(30uL, ReadingPositions.nearest(21uL, ids))
        assertEquals(30uL, ReadingPositions.nearest(99uL, ids))
        assertNull(ReadingPositions.nearest(1uL, emptyList()))
    }

    @Test
    fun readsAtMostALimit() {
        assertEquals(5, ByteArrayInputStream(ByteArray(5)).readAtMost(5)?.size)
        assertNull(ByteArrayInputStream(ByteArray(6)).readAtMost(5))
    }
}
