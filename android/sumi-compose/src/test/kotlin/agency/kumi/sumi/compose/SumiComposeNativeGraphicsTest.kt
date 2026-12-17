package agency.kumi.sumi.compose

import androidx.compose.foundation.layout.width
import androidx.compose.foundation.text.BasicText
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
import org.robolectric.annotation.GraphicsMode

// Tests that need Robolectric's native graphics. They have a class of their
// own because Robolectric runs each graphics mode in its own class loader,
// and a JVM can load libsumi_ffi into one class loader only; Gradle gives
// each test class its own JVM (forkEvery = 1).
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@RunWith(AndroidJUnit4::class)
class SumiComposeNativeGraphicsTest {
    @get:Rule
    val compose = createComposeRule()

    @Test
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
