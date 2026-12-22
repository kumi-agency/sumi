package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.ParseOptions
import agency.kumi.sumi.ffi.SoftBreak
import agency.kumi.sumi.ffi.parse
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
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

// Drawing needs real glyphs, so these tests use Robolectric's native graphics,
// in a class of their own (see SumiComposeNativeGraphicsTest).
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@RunWith(AndroidJUnit4::class)
class SumiDiagramNativeGraphicsTest {
    @get:Rule
    val compose = createComposeRule()

    private fun colors(source: String, theme: SumiTheme, find: RowFind? = null): Map<Int, Int> {
        val layout = SumiDiagram.layout(source, SumiDiagram.palette(theme)).getOrThrow()
        val scale = 2f
        val bitmap = Bitmap.createBitmap(
            (layout.width * scale).toInt() + 1,
            (layout.height * scale).toInt() + 1,
            Bitmap.Config.ARGB_8888,
        )
        val canvas = Canvas(bitmap)
        canvas.drawColor(SumiDiagram.argb(layout.background))
        SumiDiagram.draw(canvas, layout, scale, find, theme)
        val pixels = IntArray(bitmap.width * bitmap.height)
        bitmap.getPixels(pixels, 0, bitmap.width, 0, 0, bitmap.width, bitmap.height)
        return pixels.toList().groupingBy { it }.eachCount()
    }

    @Test
    fun shapesAndLabelsAreDrawnInTheThemesColors() {
        val source = "flowchart LR\n A[MMMM] --> B[NNNN]\n style A fill:#ff0000"
        for (theme in listOf(SumiTheme.Light, SumiTheme.Dark)) {
            val colors = colors(source, theme)
            assertTrue("the node's own color", (colors[Color.RED] ?: 0) > 1000)
            val text = colors.filterKeys { Color.luminance(it) < 0.1 }.values.sum()
            assertTrue("dark ink: $text", text > 100)
        }
    }

    @Test
    fun matchesAreHighlighted() {
        val items = sumiItems(
            parse("```mermaid\npie\n \"needle\" : 3\n \"other\" : 2\n```\n", ParseOptions(SoftBreak.SPACE, diagrams = true)).blocks,
        )
        val found = SumiFindIndex(items).find("needle").matches
        val source = (items[0].kind as SumiItemKind.Diagram).source
        val theme = SumiTheme.Light
        val current = Color.rgb(0xFF, 0x96, 0x32)
        assertTrue((colors(source, theme)[current] ?: 0) == 0)
        val marked = colors(source, theme, RowFind(found, found[0], null))[current] ?: 0
        assertTrue("highlighted: $marked", marked > 200)
    }

    @Test
    fun aWideDiagramScrollsToAMatch() {
        val wide = "flowchart LR\n" + (1..12).joinToString("\n") { "  A$it[Step number $it] --> A${it + 1}" } + "\n  A13[needle]"
        val blocks = parse("```mermaid\n$wide\n```\n", ParseOptions(SoftBreak.SPACE, diagrams = true)).blocks
        val found = SumiFindIndex(sumiItems(blocks)).find("needle").matches
        assertTrue("${found.size} matches", found.size == 1)
        compose.setContent {
            SumiColumn(
                blocks,
                modifier = Modifier.width(300.dp),
                findHighlights = SumiFindHighlights(found, current = found[0], revealId = 1),
            )
        }
        compose.waitForIdle()
        val scrolled = compose.onNodeWithTag("sumi-diagram-scroll", useUnmergedTree = true).fetchSemanticsNode()
            .config[SemanticsProperties.HorizontalScrollAxisRange].value()
        assertTrue("scrolled $scrolled", scrolled > 0f)
    }
}
