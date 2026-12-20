package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.ParseOptions
import agency.kumi.sumi.ffi.SoftBreak
import agency.kumi.sumi.ffi.parse
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import android.content.Context
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class SumiMathTest {
    @get:Rule
    val compose = createComposeRule()

    private val options = ParseOptions(softBreak = SoftBreak.SPACE, math = true)

    private val markdown = "$$\n\\frac{a}{b}\n$$\n\nArea \$\\pi r^2\$ and \$\\badmacro\$.\n\n| x |\n|---|\n| \$y^2\$ |\n"

    @Test
    fun mathBlocksAreRowsOfTheirOwn() {
        val items = sumiItems(parse(markdown, options).blocks)
        assertEquals(SumiItemKind.Math("\\frac{a}{b}"), items[0].kind)
        assertTrue(searchableTexts(items[0]).isEmpty())
        val formulas = inlineFormulas(items[1].text)
        assertEquals(listOf(5, 11), formulas.map { it.offset })
        assertEquals(listOf("\\pi r^2", "\\badmacro"), formulas.map { it.latex })
        // Without the option, dollar signs are text.
        assertEquals(SumiItemKind.Paragraph, sumiItems(parse(markdown).blocks)[0].kind)
    }

    @Test
    fun theFontsAreInTheAssets() {
        val assets = ApplicationProvider.getApplicationContext<Context>().assets
        assertTrue(SumiMath.fontsAvailable(assets))
    }

    @Test
    fun formulasAreDrawnAndInvalidOnesShowTheirSource() {
        compose.setContent { SumiDocument(parse(markdown, options).blocks) }
        compose.onNodeWithTag("sumi-math").assertExists()
        compose.onNodeWithContentDescription("\\frac{a}{b}").assertExists()
        compose.onNodeWithContentDescription("\\pi r^2", useUnmergedTree = true).assertExists()
        compose.onNodeWithContentDescription("y^2", useUnmergedTree = true).assertExists()
        compose.onNodeWithText("\$\\badmacro\$", substring = true).assertExists()
    }
}
