package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.parse
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** Find highlights and scrolling to the current match. */
@RunWith(AndroidJUnit4::class)
class SumiFindTest {
    @get:Rule
    val compose = createComposeRule()

    private val theme = SumiTheme.Light

    private fun matches(markdown: String, query: String): List<SumiMatch> =
        SumiFindIndex(sumiItems(parse(markdown).blocks)).find(query).matches

    private fun shownText(text: String): AnnotatedString =
        compose.onNodeWithText(text, useUnmergedTree = true).fetchSemanticsNode().config[SemanticsProperties.Text].first()

    private fun shownTextWithTag(tag: String): AnnotatedString =
        compose.onNodeWithTag(tag, useUnmergedTree = true).fetchSemanticsNode().config[SemanticsProperties.Text].first()

    /** The highlighted ranges of [text], with their backgrounds. */
    private fun highlights(text: AnnotatedString): List<Triple<Int, Int, Color>> = text.spanStyles
        .filter { it.item.background == theme.findMatchColor || it.item.background == theme.findCurrentMatchColor }
        .map { Triple(it.start, it.end, it.item.background) }

    @Test
    fun highlightsMatchesInTextCodeAndTables() {
        val markdown = "An apple, an apple.\n\n```\nval apple = 1\n```\n\n| a | b |\n|---|---|\n| x | apple pie |\n"
        val found = matches(markdown, "apple")
        assertEquals(4, found.size)
        compose.setContent {
            SumiColumn(markdown, theme = theme, findHighlights = SumiFindHighlights(found, current = found[2]))
        }
        assertEquals(
            listOf(Triple(3, 8, theme.findMatchColor), Triple(13, 18, theme.findMatchColor)),
            highlights(shownText("An apple, an apple.")),
        )
        assertEquals(listOf(Triple(4, 9, theme.findCurrentMatchColor)), highlights(shownTextWithTag("sumi-code-text")))
        assertEquals(listOf(Triple(0, 5, theme.findMatchColor)), highlights(shownText("apple pie")))
        assertEquals(emptyList<Triple<Int, Int, Color>>(), highlights(shownText("x")))
    }

    @Test
    fun scrollsToTheCurrentMatchOnce() {
        val markdown = (0 until 100).joinToString("\n\n") { if (it == 90) "Paragraph $it needle" else "Paragraph $it" }
        val blocks = parse(markdown).blocks
        val found = SumiFindIndex(sumiItems(blocks)).find("needle").matches
        lateinit var state: LazyListState
        compose.setContent {
            state = rememberLazyListState()
            SumiDocument(
                blocks,
                modifier = Modifier.height(300.dp),
                theme = theme,
                state = state,
                findHighlights = SumiFindHighlights(found, current = found[0], revealId = 1),
            )
        }
        compose.onNodeWithText("Paragraph 90 needle").assertIsDisplayed()

        // Scrolling away does not bring the match back.
        compose.runOnIdle { runBlocking { state.scrollToItem(0) } }
        compose.waitForIdle()
        compose.onNodeWithText("Paragraph 0").assertIsDisplayed()
        compose.onNodeWithText("Paragraph 90 needle").assertDoesNotExist()
    }
}
