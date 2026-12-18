package agency.kumi.sumi.app

import agency.kumi.sumi.app.reader.RecentFile
import agency.kumi.sumi.app.reader.RecentFiles
import agency.kumi.sumi.app.ui.pickerTypes
import agency.kumi.sumi.compose.SumiTheme
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.ComposeTimeoutException
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.test.core.app.ActivityScenario
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.io.File

/** The app as a whole: opening files in its ways, the outline and recent files. */
@RunWith(AndroidJUnit4::class)
class ReaderAppTest {
    @get:Rule
    val compose = createEmptyComposeRule()

    @get:Rule
    val folder = TemporaryFolder()

    private val context: Context get() = ApplicationProvider.getApplicationContext()
    private val recents: RecentFiles
        get() = RecentFiles(context.getSharedPreferences(ReaderViewModel.PREFS, Context.MODE_PRIVATE))

    private fun string(id: Int, vararg args: Any): String = context.getString(id, *args)

    private fun file(name: String, text: String): Uri = Uri.fromFile(folder.newFile(name).apply { writeText(text) })

    private fun viewIntent(uri: Uri) = Intent(Intent.ACTION_VIEW, uri, context, MainActivity::class.java)

    /** Waits for [text] to be shown: files are read and parsed off the main thread. */
    private fun waitFor(text: String) {
        try {
            compose.waitUntil(10_000) { compose.onAllNodes(hasText(text)).fetchSemanticsNodes().isNotEmpty() }
        } catch (e: ComposeTimeoutException) {
            val shown = compose.onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsProperties.Text))
                .fetchSemanticsNodes()
                .map { node -> node.config[SemanticsProperties.Text].joinToString() }
            throw AssertionError("\"$text\" was not shown; the screen shows $shown", e)
        }
    }

    private fun waitForTag(tag: String) {
        compose.waitUntil(10_000) { compose.onAllNodes(hasTestTag(tag)).fetchSemanticsNodes().isNotEmpty() }
    }

    private val longDocument = buildString {
        append("# Top\n\nFirst paragraph.\n\n")
        repeat(80) { append("Filler paragraph $it.\n\n") }
        append("## Far heading\n\nText under the far heading.\n")
    }

    @Test
    fun startsOnAnEmptyHomeScreen() {
        ActivityScenario.launch(MainActivity::class.java).use {
            compose.onNodeWithText(string(R.string.home_empty_title)).assertIsDisplayed()
        }
    }

    @Test
    fun opensAFileFromAnotherApp() {
        val uri = file("guide.md", "# Guide\n\nHello **world**.\n")
        ActivityScenario.launch<MainActivity>(viewIntent(uri)).use {
            waitFor("Hello world.")
            compose.onNodeWithText("guide.md").assertIsDisplayed()
            // Back returns to the other app, so there is no back arrow.
            compose.onNodeWithContentDescription(string(R.string.back)).assertDoesNotExist()
            assertEquals(listOf(uri.toString()), recents.list().map { it.uri })
        }
    }

    @Test
    fun showsSharedText() {
        val intent = Intent(Intent.ACTION_SEND)
            .setClass(context, MainActivity::class.java)
            .setType("text/plain")
            .putExtra(Intent.EXTRA_TEXT, "# Shared\n\nShared body.")
            .putExtra(Intent.EXTRA_SUBJECT, "Notes")
        ActivityScenario.launch<MainActivity>(intent).use {
            waitFor("Shared body.")
            compose.onNodeWithText("Notes").assertIsDisplayed()
            assertTrue(recents.list().isEmpty())
        }
    }

    @Test
    @Config(qualifiers = "w411dp-h891dp")
    fun outlineDrawerGoesToAHeading() {
        ActivityScenario.launch<MainActivity>(viewIntent(file("long.md", longDocument))).use {
            waitFor("First paragraph.")
            compose.onNodeWithText("Text under the far heading.").assertDoesNotExist()
            compose.onNodeWithContentDescription(string(R.string.contents)).performClick()
            waitForTag("outline-1")
            // Robolectric's touch input misses rows in the drawer sheet, so
            // this clicks through the row's semantics instead.
            compose.onNodeWithTag("outline-1").assertIsDisplayed().performSemanticsAction(SemanticsActions.OnClick)
            waitFor("Text under the far heading.")
            compose.onNodeWithText("Text under the far heading.").assertIsDisplayed()
        }
    }

    @Test
    @Config(qualifiers = "w1000dp-h700dp")
    fun wideScreensShowTheOutlineBesideTheText() {
        ActivityScenario.launch<MainActivity>(viewIntent(file("long.md", longDocument))).use {
            waitFor("First paragraph.")
            compose.onNodeWithTag("outline-0").assertIsDisplayed()
            compose.onNodeWithContentDescription(string(R.string.contents)).assertDoesNotExist()
            compose.onNodeWithTag("outline-1").performClick()
            waitFor("Text under the far heading.")
        }
    }

    private fun findCount(): String = compose.onNodeWithTag("find-count").fetchSemanticsNode()
        .config[SemanticsProperties.Text].joinToString()

    private fun waitForCount(count: String) {
        try {
            compose.waitUntil(10_000) {
                compose.onAllNodes(hasTestTag("find-count")).fetchSemanticsNodes().isNotEmpty() && findCount() == count
            }
        } catch (e: ComposeTimeoutException) {
            throw AssertionError("the find count is not $count", e)
        }
    }

    @Test
    fun findsInTheDocument() {
        ActivityScenario.launch<MainActivity>(viewIntent(file("long.md", longDocument))).use {
            waitFor("First paragraph.")
            compose.onNodeWithContentDescription(string(R.string.find)).performClick()
            compose.onNodeWithTag("find-field").performTextInput("FAR heading")
            // The heading and the paragraph under it; the heading is shown first.
            waitForCount("1/2")
            compose.onNodeWithText("Text under the far heading.").assertIsDisplayed()
            val heading = compose.onNode(hasText("Far heading") and hasAnyAncestor(hasTestTag("document")), useUnmergedTree = true)
                .fetchSemanticsNode().config[SemanticsProperties.Text].first()
            assertTrue(heading.spanStyles.any { it.item.background == SumiTheme.Light.findCurrentMatchColor })

            compose.onNodeWithContentDescription(string(R.string.find_next)).performClick()
            waitForCount("2/2")
            compose.onNodeWithContentDescription(string(R.string.find_next)).performClick()
            waitForCount("1/2")
            compose.onNodeWithContentDescription(string(R.string.find_previous)).performClick()
            waitForCount("2/2")

            compose.onNodeWithTag("find-field").performTextInput("x")
            waitForCount("0/0")

            compose.onNodeWithContentDescription(string(R.string.find_close)).performClick()
            compose.onNodeWithTag("find-field").assertDoesNotExist()
            compose.onNodeWithContentDescription(string(R.string.find)).assertIsDisplayed()
        }
    }

    @Test
    fun opensAPickedFileAndListsItAsRecent() {
        val uri = file("picked.md", "# Picked\n\nPicked body.\n")
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            compose.onNodeWithText(string(R.string.open_file), useUnmergedTree = true).performClick()
            scenario.onActivity { activity ->
                val shadow = shadowOf(activity)
                val request = shadow.nextStartedActivityForResult
                assertEquals(Intent.ACTION_OPEN_DOCUMENT, request.intent.action)
                assertArrayEquals(pickerTypes, request.intent.getStringArrayExtra(Intent.EXTRA_MIME_TYPES))
                shadow.receiveResult(request.intent, Activity.RESULT_OK, Intent().setData(uri))
            }
            waitFor("Picked body.")

            compose.onNodeWithContentDescription(string(R.string.back)).performClick()
            waitFor(string(R.string.recent_files))
            compose.onNodeWithText("picked.md").performClick()
            waitFor("Picked body.")
        }
    }

    @Test
    fun aRecentFileThatIsGoneIsDropped() {
        val gone = Uri.fromFile(File(folder.root, "gone.md"))
        recents.add(RecentFile(gone.toString(), "gone.md", System.currentTimeMillis()))
        ActivityScenario.launch(MainActivity::class.java).use {
            compose.onNodeWithText("gone.md").performClick()
            waitFor(string(R.string.error_not_found))
            compose.onNodeWithText("gone.md").assertDoesNotExist()
            assertTrue(recents.list().isEmpty())
        }
    }
}
