package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.parse
import androidx.compose.foundation.layout.width
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.GraphicsMode

// Scrolling sideways needs real text widths, so these tests use Robolectric's
// native graphics, in a class of their own (see SumiComposeNativeGraphicsTest).
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@RunWith(AndroidJUnit4::class)
class SumiFindNativeGraphicsTest {
    @get:Rule
    val compose = createComposeRule()

    private fun show(markdown: String) {
        val found = SumiFindIndex(sumiItems(parse(markdown).blocks)).find("needle").matches
        check(found.size == 1)
        compose.setContent {
            SumiColumn(
                markdown,
                modifier = Modifier.width(200.dp),
                findHighlights = SumiFindHighlights(found, current = found[0], revealId = 1),
            )
        }
        compose.waitForIdle()
    }

    private fun scrolledSideways(tag: String): Float =
        compose.onNodeWithTag(tag, useUnmergedTree = true).fetchSemanticsNode()
            .config[SemanticsProperties.HorizontalScrollAxisRange].value()

    @Test
    fun scrollsSidewaysToAMatchInACodeBlock() {
        show("```\n" + "x".repeat(200) + " needle\n```\n")
        val scrolled = scrolledSideways("sumi-code-text")
        assertTrue("scrolled $scrolled", scrolled > 0f)
    }

    @Test
    fun scrollsSidewaysToAMatchInATable() {
        val table = buildString {
            append("| " + (1..8).joinToString(" | ") { "HeaderNumber$it" } + " |\n")
            append("|" + "---|".repeat(8) + "\n")
            append("| " + (1..8).joinToString(" | ") { if (it == 8) "needle" else "ValueNumber$it" } + " |\n")
        }
        show(table)
        val scrolled = scrolledSideways("sumi-table-cells")
        assertTrue("scrolled $scrolled", scrolled > 0f)
    }
}
