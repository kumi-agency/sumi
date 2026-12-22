package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.ParseOptions
import agency.kumi.sumi.ffi.SoftBreak
import agency.kumi.sumi.ffi.parse
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performTouchInput
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class SumiDiagramTest {
    @get:Rule
    val compose = createComposeRule()

    private val options = ParseOptions(softBreak = SoftBreak.SPACE, diagrams = true)
    private val source = "flowchart LR\n  A[开始] --> B{Ready?}"
    private val markdown = "```mermaid\n$source\n```\n"

    @Test
    fun diagramsAreRowsOfTheirOwn() {
        assertEquals(SumiItemKind.Diagram(source), sumiItems(parse(markdown, options).blocks)[0].kind)
        // Without the option they are code.
        assertEquals(SumiItemKind.Code("mermaid"), sumiItems(parse(markdown).blocks)[0].kind)
    }

    @Test
    fun labelsAreFound() {
        val found = SumiFindIndex(sumiItems(parse(markdown, options).blocks)).find("ready").matches
        assertEquals(1, found.size)
        assertEquals(0, found[0].start)
        assertEquals(5, found[0].end)
        val layout = SumiDiagram.layout(source, SumiDiagram.palette(SumiTheme.Dark)).getOrThrow()
        val bounds = SumiDiagram.bounds(layout, found[0])!!
        assertTrue("$bounds", bounds.left >= 0f && bounds.right <= layout.width && bounds.bottom <= layout.height)
        // One that cannot be drawn is searched as the code it is shown as.
        val broken = sumiItems(parse("```mermaid\nnope\n```\n", options).blocks)
        assertEquals(listOf(0 to "nope"), searchableTexts(broken[0]))
    }

    @Test
    fun colorsFollowTheTheme() {
        val light = SumiDiagram.layout(source, SumiDiagram.palette(SumiTheme.Light)).getOrThrow()
        val dark = SumiDiagram.layout(source, SumiDiagram.palette(SumiTheme.Dark)).getOrThrow()
        assertNotEquals(light.background, dark.background)
        assertEquals("opaque", 0xFFu, dark.background and 0xFFu)
        assertEquals(0xFF112233.toInt(), SumiDiagram.argb(0x112233FFu))
    }

    @Test
    fun aDiagramIsDescribedAndALongPressCopiesItsSource() {
        val copied = mutableListOf<Pair<String, String?>>()
        compose.setContent {
            SumiDocument(parse(markdown, options).blocks, onCodeCopy = { code, language -> copied += code to language })
        }
        compose.onNodeWithTag("sumi-diagram").assertExists()
        compose.onNodeWithContentDescription("Flowchart", substring = true).assertExists()
        compose.onNodeWithTag("sumi-diagram-scroll").performTouchInput { longClick() }
        compose.runOnIdle { assertEquals(listOf<Pair<String, String?>>(source to "mermaid"), copied) }
        val actions = compose.onNodeWithTag("sumi-diagram").fetchSemanticsNode().config[SemanticsActions.CustomActions]
        compose.runOnIdle { actions.single().action() }
        assertEquals(2, copied.size)
    }

    @Test
    fun aDiagramWithAMistakeIsShownAsCode() {
        compose.setContent { SumiDocument(parse("```mermaid\nnope\n```\n", options).blocks) }
        compose.onNodeWithTag("sumi-diagram").assertDoesNotExist()
        compose.onNodeWithTag("sumi-code").assertExists()
        compose.onNodeWithTag("sumi-code-copy").assertExists()
    }

    @Test
    fun aLongDiagramIsLaidOutInTheBackground() {
        val long = "flowchart TD\n" + (1..80).joinToString("\n") { "  A$it[Step $it] --> A${it + 1}" }
        compose.setContent { SumiDocument(parse("```mermaid\n$long\n```\n", options).blocks) }
        compose.waitUntil(10_000) {
            runCatching { compose.onNodeWithTag("sumi-diagram").fetchSemanticsNode() }.isSuccess
        }
    }
}
