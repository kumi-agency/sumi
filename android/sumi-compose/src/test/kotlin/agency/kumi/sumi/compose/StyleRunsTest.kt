package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.parse
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class StyleRunsTest {
    private fun runAt(runs: List<StyleRun>, raw: String, needle: String, fromEnd: Boolean = false): StyleRun {
        val index = if (fromEnd) raw.lastIndexOf(needle) else raw.indexOf(needle)
        assertTrue("$needle not found", index >= 0)
        return runs.first { it.start <= index && index < it.end }
    }

    @Test
    fun nestedSpansWithCjkAndEmoji() {
        val markdown = "中文 👩‍👩‍👧 **bold [link `code`](https://example.com/x)** and *it* ~~old~~"
        val text = parse(markdown).blocks[0].text
        val raw = text.raw
        val runs = styleRuns(text)

        // Runs cover the text without gaps, in UTF-16 units.
        assertEquals(0, runs.first().start)
        assertEquals(raw.length, runs.last().end)
        runs.zipWithNext().forEach { (a, b) -> assertEquals(a.end, b.start) }

        assertTrue(runAt(runs, raw, "中文").isPlain)
        val bold = runAt(runs, raw, "bold")
        assertTrue(bold.bold && bold.link == null)
        assertEquals("bold ", raw.substring(bold.start, bold.end))
        val link = runAt(runs, raw, "link")
        assertTrue(link.bold)
        assertEquals("https://example.com/x", link.link)
        val code = runAt(runs, raw, "code")
        assertTrue(code.bold && code.code)
        assertEquals("https://example.com/x", code.link)
        assertEquals("code", raw.substring(code.start, code.end))
        val italic = runAt(runs, raw, "it")
        assertTrue(italic.italic && !italic.bold)
        // Search from the end: "bold" also contains "old".
        assertTrue(runAt(runs, raw, "old", fromEnd = true).strike)
    }

    @Test
    fun imagesAndHtmlAreDimmed() {
        val text = parse("see ![alt text](a.png) and <b>x</b>").blocks[0].text
        val runs = styleRuns(text)
        val image = runAt(runs, text.raw, "alt")
        assertTrue(image.dim && image.italic)
        assertTrue(runAt(runs, text.raw, "<b>").dim)
    }

    @Test
    fun plainTextHasNoRuns() {
        assertTrue(styleRuns(parse("just text").blocks[0].text).isEmpty())
    }
}
