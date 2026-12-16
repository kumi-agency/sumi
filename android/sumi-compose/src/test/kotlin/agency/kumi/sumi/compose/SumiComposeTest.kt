package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.parse
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.width
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.unit.dp
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.GraphicsMode
import android.os.Looper

@RunWith(AndroidJUnit4::class)
class SumiComposeTest {
    @get:Rule
    val compose = createComposeRule()

    private val markdown = """
        # 标题 👩‍👩‍👧

        Some **bold [link `code`](https://example.com/x)** text.

        - one
        - two

        ```kotlin
        val x = 1
        ```
    """.trimIndent()

    @Test
    fun columnShowsEveryBlockAndCopiesCode() {
        var copied: Pair<String, String?>? = null
        compose.setContent {
            SumiColumn(markdown, onCodeCopy = { code, language -> copied = code to language })
        }
        compose.onNodeWithText("标题 👩‍👩‍👧").assertExists()
        compose.onNodeWithText("Some bold link code text.").assertExists()
        compose.onNodeWithText("two").assertExists()
        compose.onNodeWithTag("sumi-code-copy").performClick()
        assertEquals("val x = 1" to "kotlin", copied)
    }

    @Test
    fun lazyDocumentShowsBlocks() {
        compose.setContent {
            SumiDocument(parse(markdown).blocks, theme = SumiTheme.Dark)
        }
        compose.onNodeWithText("one").assertExists()
        compose.onAllNodesWithTag("sumi-code").assertCountEquals(1)
    }

    @Test
    fun streamStateUpdatesTheDocument() {
        lateinit var state: SumiStreamState
        compose.setContent {
            state = rememberSumiStreamState()
            Column { SumiColumn(state.blocks) }
        }
        compose.runOnIdle {
            markdown.chunked(4).forEach(state::push)
            state.finish()
        }
        val deadline = System.currentTimeMillis() + 10_000
        while (!state.isFinished) {
            check(System.currentTimeMillis() < deadline) { "stream did not finish" }
            shadowOf(Looper.getMainLooper()).idle()
            Thread.sleep(5)
        }
        compose.waitForIdle()
        assertEquals(parse(markdown, SumiStreamState.DEFAULT_OPTIONS).blocks, state.blocks)
        compose.onNodeWithText("val x = 1").assertExists()
    }

    @Test
    @GraphicsMode(GraphicsMode.Mode.NATIVE)
    fun tableShowsCellsAndScrollsWhenTooWide() {
        val wide = buildString {
            append("| " + (1..8).joinToString(" | ") { "HeaderNumber$it" } + " |\n")
            append("|" + "---|".repeat(8) + "\n")
            append("| " + (1..8).joinToString(" | ") { "ValueNumber$it" } + " |\n")
        }
        compose.setContent {
            SumiColumn("| A | B |\n|:-|-:|\n| left | right |\n\n$wide", modifier = Modifier.width(200.dp))
        }
        compose.onAllNodesWithTag("sumi-table").assertCountEquals(2)
        compose.onNodeWithText("right").assertExists()
        // The wide table keeps its columns and scrolls past the 200 dp column.
        val last = compose.onNodeWithText("HeaderNumber8").getUnclippedBoundsInRoot()
        assertTrue("last column starts at ${last.left}", last.left > 200.dp)
    }
}
