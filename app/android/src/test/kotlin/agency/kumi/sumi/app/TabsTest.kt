package agency.kumi.sumi.app

import agency.kumi.sumi.app.pro.FakeBillingGateway
import agency.kumi.sumi.app.pro.ProStore
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ComposeTimeoutException
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.lifecycle.ViewModelProvider
import androidx.test.core.app.ActivityScenario
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.Shadows.shadowOf

/** Tabs and windows (SumiApp Pro): files open in tabs, and a file opens in a window of its own. */
@RunWith(AndroidJUnit4::class)
class TabsTest {
    @get:Rule
    val compose = createEmptyComposeRule()

    @get:Rule
    val folder = TemporaryFolder()

    private val context: Context get() = ApplicationProvider.getApplicationContext()

    @Before
    fun useAStoreInMemory() {
        ProStore.reset()
        ProStore.buildUnlockedOverride = null
        ProStore.gatewayFactory = { FakeBillingGateway() }
    }

    private fun string(id: Int, vararg args: Any): String = context.getString(id, *args)

    private fun file(name: String, text: String): Uri = Uri.fromFile(folder.newFile(name).apply { writeText(text) })

    private fun waitFor(text: String) {
        compose.waitUntil(10_000) { compose.onAllNodes(hasText(text)).fetchSemanticsNodes().isNotEmpty() }
    }

    private fun waitForTag(tag: String) {
        compose.waitUntil(10_000) { compose.onAllNodes(hasTestTag(tag)).fetchSemanticsNodes().isNotEmpty() }
    }

    /** Waits for the reader to show the file [title], saying what it shows instead if it does not. */
    private fun waitForDocument(scenario: ActivityScenario<MainActivity>, title: String) {
        val model = model(scenario)
        try {
            compose.waitUntil(10_000) {
                // The file is read on another thread and its document is set
                // from the main looper, which runs only while idling here.
                compose.waitForIdle()
                model.document?.title == title && !model.isLoading
            }
        } catch (e: ComposeTimeoutException) {
            throw AssertionError(
                "wanted $title; document ${model.document?.title}, loading ${model.isLoading}, " +
                    "tabs ${model.tabs.map { it.title }}, message ${model.message}",
                e,
            )
        }
    }

    private fun model(scenario: ActivityScenario<MainActivity>): ReaderViewModel {
        var model: ReaderViewModel? = null
        scenario.onActivity { model = ViewModelProvider(it)[ReaderViewModel::class.java] }
        return model!!
    }

    private fun launchWith(uri: Uri): ActivityScenario<MainActivity> =
        ActivityScenario.launch(Intent(Intent.ACTION_VIEW, uri, context, MainActivity::class.java))

    @Test
    fun filesOpenInTabsWithPro() {
        ProStore.buildUnlockedOverride = true
        val first = file("first.md", "# First\n\nThe first file.\n")
        val second = file("second.md", "# Second\n\nThe second file.\n")
        launchWith(first).use { scenario ->
            waitFor("The first file.")
            compose.onNodeWithTag("tabs").assertDoesNotExist()
            scenario.onActivity { model(scenario).openPicked(second) }
            waitFor("The second file.")
            waitForTag("tabs")
            assertEquals(listOf("first.md", "second.md"), model(scenario).tabs.map { it.title })

            compose.onNodeWithTag("tab-first.md").performSemanticsAction(SemanticsActions.OnClick)
            waitForDocument(scenario, "first.md")
            waitFor("The first file.")
            assertEquals(2, model(scenario).tabs.size)

            // Opening a file that has a tab shows that tab.
            scenario.onActivity { model(scenario).openPicked(second) }
            waitFor("The second file.")
            assertEquals(2, model(scenario).tabs.size)

            compose.onNodeWithTag("tab-close-second.md", useUnmergedTree = true).performSemanticsAction(SemanticsActions.OnClick)
            waitForDocument(scenario, "first.md")
            waitFor("The first file.")
            compose.onNodeWithTag("tabs").assertDoesNotExist()
            assertEquals(listOf("first.md"), model(scenario).tabs.map { it.title })
        }
    }

    @Test
    fun withoutProAFileTakesThePlaceOfTheOneBefore() {
        val first = file("first.md", "# First\n\nThe first file.\n")
        val second = file("second.md", "# Second\n\nThe second file.\n")
        launchWith(first).use { scenario ->
            waitFor("The first file.")
            scenario.onActivity { model(scenario).openPicked(second) }
            waitFor("The second file.")
            compose.onNodeWithTag("tabs").assertDoesNotExist()
            assertTrue(model(scenario).tabs.isEmpty())
        }
    }

    @Test
    fun opensAFileInANewWindowWithPro() {
        ProStore.buildUnlockedOverride = true
        val uri = file("guide.md", "# Guide\n\nSome text.\n")
        launchWith(uri).use { scenario ->
            waitFor("Some text.")
            compose.onNodeWithContentDescription(string(R.string.more_options)).performClick()
            compose.onNodeWithText(string(R.string.open_new_window)).performClick()
            scenario.onActivity { activity ->
                val started = shadowOf(activity).nextStartedActivity
                assertEquals(Intent.ACTION_VIEW, started.action)
                assertEquals(uri, started.data)
                assertTrue((started.flags and Intent.FLAG_ACTIVITY_MULTIPLE_TASK) != 0)
                assertTrue((started.flags and Intent.FLAG_ACTIVITY_LAUNCH_ADJACENT) != 0)
            }
        }
    }

    @Test
    fun aNewWindowOffersProWithoutPro() {
        launchWith(file("guide.md", "# Guide\n\nSome text.\n")).use { scenario ->
            waitFor("Some text.")
            compose.onNodeWithContentDescription(string(R.string.more_options)).performClick()
            compose.onNodeWithText(string(R.string.open_new_window)).performClick()
            waitForTag("pro-back")
            scenario.onActivity { activity -> assertEquals(null, shadowOf(activity).nextStartedActivity) }
        }
    }
}
