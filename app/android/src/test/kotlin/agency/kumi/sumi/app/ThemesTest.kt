package agency.kumi.sumi.app

import agency.kumi.sumi.app.pro.FakeBillingGateway
import agency.kumi.sumi.app.pro.ProStore
import agency.kumi.sumi.app.reader.CustomTheme
import agency.kumi.sumi.app.ui.ThemeLibrary
import agency.kumi.sumi.app.ui.themeColor
import agency.kumi.sumi.app.ui.themeHex
import agency.kumi.sumi.app.ui.withCustom
import agency.kumi.sumi.compose.SumiTheme
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.sp
import androidx.test.core.app.ActivityScenario
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith

/** Themes of the user's own (SumiApp Pro): the file, the library and the screen. */
@RunWith(AndroidJUnit4::class)
class ThemesTest {
    @get:Rule
    val compose = createEmptyComposeRule()

    @get:Rule
    val folder = TemporaryFolder()

    private val context: Context get() = ApplicationProvider.getApplicationContext()

    @Before
    fun startClean() {
        ProStore.reset()
        ProStore.buildUnlockedOverride = null
        ProStore.gatewayFactory = { FakeBillingGateway() }
        context.getSharedPreferences("custom_themes", Context.MODE_PRIVATE).edit().clear().commit()
        ThemeLibrary.reset()
    }

    private fun string(id: Int, vararg args: Any): String = context.getString(id, *args)

    @Test
    fun aThemeFileReadsBackAsANewThemeWithTheSameLook() {
        val theme = CustomTheme.sepia("Paper")
        val read = CustomTheme.read(theme.toJson())
        assertNotEquals(theme.id, read.id)
        assertEquals(theme, read.copy(id = theme.id))
        assertEquals("Paper.sumitheme", theme.fileName)
    }

    @Test
    fun readsAFileMadeOnAMac() {
        // As Swift's JSONEncoder writes it: no line width, no dark colors.
        val json = """
            {"font":"monospaced","format":"sumi-theme","id":"6F9619FF-8B86-D011-B42D-00C04FC964FF",
             "light":{"accent":"#0055FF","background":"#FFFFFF","code":"#EEEEEE","text":"#111111"},
             "lineSpacing":9,"name":"  Night  ","version":1}
        """.trimIndent()
        val theme = CustomTheme.read(json)
        assertEquals("Night", theme.name)
        assertEquals(CustomTheme.Font.MONOSPACED, theme.font)
        assertEquals(CustomTheme.lineSpacingRange.endInclusive, theme.lineSpacing, 0.0)
        assertNull(theme.lineWidth)
        assertNull(theme.dark)
    }

    @Test
    fun refusesOtherFiles() {
        fun refuses(text: String, check: (CustomTheme.ReadError) -> Boolean) {
            try {
                CustomTheme.read(text)
                fail("read $text")
            } catch (e: CustomTheme.ReadError) {
                assertTrue(e.toString(), check(e))
            }
        }
        refuses("not json") { it is CustomTheme.ReadError.NotATheme }
        refuses("""{"name": "x"}""") { it is CustomTheme.ReadError.NotATheme }
        refuses("""{"format": "sumi-theme", "version": 2}""") { (it as? CustomTheme.ReadError.NewerVersion)?.version == 2 }
        val bad = CustomTheme.sepia().let { it.copy(light = it.light.copy(accent = "blue")) }
        refuses(bad.toJson()) { (it as? CustomTheme.ReadError.BadColor)?.color == "blue" }
        assertNull(CustomTheme.rgb("#+12345"))
        assertEquals(0xFF8000, CustomTheme.rgb("#ff8000"))
    }

    @Test
    fun colorsFontAndSpacingOnTheDocument() {
        val custom = CustomTheme.sepia()
        val light = SumiTheme.Light.withCustom(custom, dark = false)
        assertEquals(FontFamily.Serif, light.textStyle.fontFamily)
        assertEquals((16 * 1.6f).sp, light.textStyle.lineHeight)
        assertEquals(custom.light.text, light.textColor.themeHex())
        assertEquals(custom.light.accent, light.linkColor.themeHex())
        val dark = SumiTheme.Dark.withCustom(custom, dark = true)
        assertEquals(custom.dark!!.text, dark.textColor.themeHex())

        // Without dark colors, dark mode keeps SumiApp's own.
        val noDark = SumiTheme.Dark.withCustom(custom.copy(dark = null), dark = true)
        assertEquals(SumiTheme.Dark.textColor, noDark.textColor)
        assertEquals(Color.Transparent, themeColor("blue"))
    }

    @Test
    fun theLibraryKeepsThemesAndTheOneInUse() {
        val library = ThemeLibrary.get(context)
        val theme = library.newTheme()
        library.save(theme)
        library.select(theme.id)
        assertNull("themes need Pro", library.active(proUnlocked = false))
        assertEquals(theme, library.active(proUnlocked = true))
        assertEquals("My Theme 2", library.newTheme().name)

        ThemeLibrary.reset()
        val again = ThemeLibrary.get(context)
        assertEquals(listOf(theme), again.themes)
        assertEquals(theme.id, again.selectedId)
        again.delete(theme.id)
        assertNull(again.selectedId)
    }

    private fun openThemes(scenario: ActivityScenario<MainActivity>) {
        compose.waitUntil(10_000) { compose.onAllNodes(hasText("Some text.")).fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithContentDescription(string(R.string.more_options)).performClick()
        compose.onNodeWithText(string(R.string.themes_menu)).performClick()
        compose.waitUntil(10_000) { compose.onAllNodes(hasTestTag("theme-standard")).fetchSemanticsNodes().isNotEmpty() }
    }

    private fun document(): Uri = Uri.fromFile(folder.newFile("guide.md").apply { writeText("# Guide\n\nSome text.\n") })

    private fun launch(): ActivityScenario<MainActivity> =
        ActivityScenario.launch(Intent(Intent.ACTION_VIEW, document(), context, MainActivity::class.java))

    @Test
    fun themesOfferProWithoutPro() {
        launch().use { scenario ->
            openThemes(scenario)
            compose.onNodeWithTag("themes-show-pro").assertExists()
            compose.onNodeWithTag("theme-new").performClick()
            compose.waitUntil(10_000) { compose.onAllNodes(hasTestTag("pro-back")).fetchSemanticsNodes().isNotEmpty() }
            // Back from Pro to the themes.
            compose.onNodeWithTag("pro-back").performClick()
            compose.onNodeWithTag("theme-standard").assertExists()
        }
    }

    @Test
    fun makesAThemeAndUsesIt() {
        ProStore.buildUnlockedOverride = true
        launch().use { scenario ->
            openThemes(scenario)
            compose.onNodeWithTag("themes-show-pro").assertDoesNotExist()
            compose.onNodeWithTag("theme-standard").assertIsSelected()
            compose.onNodeWithTag("theme-new").performClick()
            compose.onNodeWithTag("theme-save").performClick()
            compose.waitUntil(10_000) { compose.onAllNodes(hasTestTag("theme-My Theme")).fetchSemanticsNodes().isNotEmpty() }
            compose.onNodeWithTag("theme-My Theme").assertIsSelected()
            assertEquals("My Theme", ThemeLibrary.get(context).active(proUnlocked = true)?.name)

            compose.onNodeWithTag("themes-back").performClick()
            compose.onNodeWithText("Some text.").assertExists()
        }
    }
}
