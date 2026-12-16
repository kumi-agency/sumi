package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.parse
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.text.BasicText
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.Density
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.height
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

    @Test
    fun taskBoxesReportTheNewState() {
        val toggles = mutableListOf<Pair<Int, Boolean>>()
        compose.setContent {
            SumiColumn("- [ ] a\n- [x] b\n", onTaskToggle = { _, index, checked -> toggles.add(index to checked) })
        }
        val boxes = compose.onAllNodesWithTag("sumi-task")
        boxes.assertCountEquals(2)
        boxes[0].assertIsOff()
        boxes[1].assertIsOn().performClick()
        boxes[0].performClick()
        assertEquals(listOf(1 to false, 0 to true), toggles)
    }

    @Test
    fun readOnlyTaskBoxesAreNotToggleable() {
        compose.setContent { SumiColumn("- [x] done\n") }
        compose.onNodeWithTag("sumi-task")
            .assert(SemanticsMatcher.keyNotDefined(SemanticsProperties.ToggleableState))
            .assert(SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "Checked"))
    }

    @Test
    @GraphicsMode(GraphicsMode.Mode.NATIVE)
    fun imagesUseTheHostSlotAndReportTaps() {
        val taps = mutableListOf<Pair<String, String>>()
        compose.setContent {
            SumiColumn(
                "![cat](cat.png)\n\nan ![icon](icon.png) inline\n",
                onImageTap = { url, alt -> taps.add(url to alt) },
                imageContent = { image, modifier -> BasicText("[${image.alt}]", modifier) },
            )
        }
        compose.onNodeWithTag("sumi-image").assertExists().performClick()
        compose.onNodeWithText("[icon]", useUnmergedTree = true).performClick()
        assertEquals(listOf("cat.png" to "cat", "icon.png" to "icon"), taps)
    }

    @Test
    fun codeBlocksAreHighlighted() {
        val colors = SumiSyntaxColors.Light
        val text = highlightedCode("val x = \"s\" // c", "kotlin", colors)
        val styles = text.spanStyles.map { Triple(it.start, it.end, it.item.color) }
        assertEquals(
            listOf(Triple(0, 3, colors.keyword), Triple(8, 11, colors.string), Triple(12, 16, colors.comment)),
            styles,
        )
        assertTrue(highlightedCode("val x", "kotlin", null).spanStyles.isEmpty())
        assertTrue(highlightedCode("val x", "unknown", colors).spanStyles.isEmpty())
    }

    @Test
    @GraphicsMode(GraphicsMode.Mode.NATIVE)
    fun textFollowsTheFontScale() {
        var scale by mutableStateOf(1f)
        compose.setContent {
            val density = LocalDensity.current
            CompositionLocalProvider(LocalDensity provides Density(density.density, scale)) {
                SumiColumn("Scaled text", modifier = Modifier.testTag("doc"))
            }
        }
        val normal = compose.onNodeWithTag("doc").getUnclippedBoundsInRoot().height
        scale = 2f
        compose.waitForIdle()
        val large = compose.onNodeWithTag("doc").getUnclippedBoundsInRoot().height
        assertTrue("$normal -> $large", large > normal * 1.5f)
    }
}
