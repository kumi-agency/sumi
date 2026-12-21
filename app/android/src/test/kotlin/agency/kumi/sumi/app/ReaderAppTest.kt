package agency.kumi.sumi.app

import agency.kumi.sumi.app.pro.FakeBillingGateway
import agency.kumi.sumi.app.pro.ProStore
import agency.kumi.sumi.app.reader.FileLinkResult
import agency.kumi.sumi.app.reader.LinkTarget
import agency.kumi.sumi.app.reader.OpenRequest
import agency.kumi.sumi.app.reader.RecentFile
import agency.kumi.sumi.app.reader.RecentFiles
import agency.kumi.sumi.app.ui.pickerTypes
import agency.kumi.sumi.compose.SumiTheme
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Looper
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.ComposeTimeoutException
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.lifecycle.ViewModelProvider
import androidx.test.core.app.ActivityScenario
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.io.File
import java.time.Duration

/** The app as a whole: opening files and folders in its ways, the outline and recent files. */
@RunWith(AndroidJUnit4::class)
class ReaderAppTest {
    @get:Rule
    val compose = createEmptyComposeRule()

    @get:Rule
    val folder = TemporaryFolder()

    private val context: Context get() = ApplicationProvider.getApplicationContext()
    private val recents: RecentFiles
        get() = RecentFiles(context.getSharedPreferences(ReaderViewModel.PREFS, Context.MODE_PRIVATE))

    /** A store in memory instead of Google Play, which Robolectric does not have. */
    @Before
    fun useAStoreInMemory() {
        ProStore.reset()
        ProStore.buildUnlockedOverride = null
        ProStore.gatewayFactory = { FakeBillingGateway() }
    }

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

    // Folders

    private val recentFolders: RecentFiles
        get() = RecentFiles(
            context.getSharedPreferences(ReaderViewModel.PREFS, Context.MODE_PRIVATE),
            key = RecentFiles.FOLDERS,
        )

    /** A folder "Notes" with a README, a guide in a subfolder, an image and a file that is not Markdown. */
    private fun makeFolder(): File {
        val top = folder.newFolder("Notes")
        File(top, "README.md").writeText("# Readme\n\nWelcome to the notes.\n")
        File(top, "guide").mkdirs()
        File(top, "guide/intro.md").writeText(
            buildString {
                append("# Intro\n\nIntro text.\n\n")
                repeat(80) { append("Filler paragraph $it.\n\n") }
                append("## Setup\n\nSetup text.\n")
            },
        )
        File(top, "images").mkdirs()
        File(top, "images/dot.png").writeBytes(byteArrayOf(1, 2, 3))
        File(top, "todo.txt").writeText("Not Markdown.")
        TestDocumentsProvider.register(context, top)
        return top
    }

    /** Taps Open folder on the home screen and picks the folder of [TestDocumentsProvider]. */
    private fun pickFolder(scenario: ActivityScenario<MainActivity>) {
        compose.onNodeWithText(string(R.string.open_folder), useUnmergedTree = true).performClick()
        scenario.onActivity { activity ->
            val shadow = shadowOf(activity)
            val request = shadow.nextStartedActivityForResult
            assertEquals(Intent.ACTION_OPEN_DOCUMENT_TREE, request.intent.action)
            shadow.receiveResult(request.intent, Activity.RESULT_OK, Intent().setData(TestDocumentsProvider.treeUri))
        }
    }

    /** [waitFor], saying what the app was doing when [text] does not show. */
    private fun waitFor(scenario: ActivityScenario<MainActivity>, text: String) {
        try {
            waitFor(text)
        } catch (e: AssertionError) {
            val model = viewModel(scenario)
            val message = model.message?.let { context.resources.getResourceEntryName(it.text) }
            throw AssertionError(
                "${e.message}; message $message, loading ${model.isLoading}, document ${model.document?.title}, " +
                    "folder file ${model.folderFile}",
                e,
            )
        }
    }

    private fun viewModel(scenario: ActivityScenario<MainActivity>): ReaderViewModel {
        var model: ReaderViewModel? = null
        scenario.onActivity { model = ViewModelProvider(it)[ReaderViewModel::class.java] }
        return model!!
    }

    private fun followLink(scenario: ActivityScenario<MainActivity>, path: String, fragment: String? = null): FileLinkResult {
        val model = viewModel(scenario)
        var result: FileLinkResult? = null
        scenario.onActivity { result = model.openLinkedFile(LinkTarget.File(path, fragment)) }
        return result!!
    }

    /**
     * Types in the folder's search field and lets the search wait out its
     * pause after typing: Robolectric's clock only moves when told to.
     */
    private fun typeSearch(text: String) {
        compose.onNodeWithTag("search-field").performTextInput(text)
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(300))
    }

    @Test
    fun exportsTheDocumentAsHtmlWithPro() {
        ProStore.buildUnlockedOverride = true
        val uri = file("guide.md", "# Guide\n\nHello **world**.\n\n```kotlin\nval x = 1\n```\n")
        val out = folder.newFile("out.html")
        ActivityScenario.launch<MainActivity>(viewIntent(uri)).use { scenario ->
            waitFor("Hello world.")
            compose.onNodeWithContentDescription(string(R.string.more_options)).performClick()
            compose.onNodeWithText(string(R.string.export_html)).performClick()
            scenario.onActivity { activity ->
                val shadow = shadowOf(activity)
                val request = shadow.nextStartedActivityForResult
                assertEquals(Intent.ACTION_CREATE_DOCUMENT, request.intent.action)
                assertEquals("guide.html", request.intent.getStringExtra(Intent.EXTRA_TITLE))
                shadow.receiveResult(request.intent, Activity.RESULT_OK, Intent().setData(Uri.fromFile(out)))
            }
            waitFor(string(R.string.export_done))
            val html = out.readText()
            assertTrue(html, html.contains("<title>guide</title>"))
            assertTrue(html, html.contains("<h1 id=\"guide\">Guide</h1>"))
            assertTrue(html, html.contains("<strong>world</strong>"))
            assertTrue(html, html.contains("<span class=\"tok-keyword\">val</span>"))
        }
    }

    @Test
    fun exportingOffersProWithoutPro() {
        ActivityScenario.launch<MainActivity>(viewIntent(file("guide.md", "# Guide\n\nHello.\n"))).use { scenario ->
            waitFor("Hello.")
            compose.onNodeWithContentDescription(string(R.string.more_options)).performClick()
            compose.onNodeWithText(string(R.string.export_print)).performClick()
            waitForTag("pro-back")
            scenario.onActivity { activity -> assertEquals(null, shadowOf(activity).nextStartedActivityForResult) }
        }
    }

    @Test
    fun searchesTheFolderWithPro() {
        ProStore.buildUnlockedOverride = true
        makeFolder()
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            pickFolder(scenario)
            waitFor(scenario, "README.md")
            compose.onNodeWithTag("search-folder").performClick()
            typeSearch("setup")
            waitForTag("search-results")
            waitFor("guide/intro.md")
            compose.onNodeWithTag("search-summary").assertTextEquals("2 matches in 1 file")

            // A hit opens its file there, not at the top.
            compose.onNodeWithText("Setup text.").performClick()
            // The hit's line is in the results too: wait for the reader.
            waitForTag("document")
            waitFor(scenario, "Setup text.")
            compose.onNodeWithText("Intro text.").assertDoesNotExist()

            // Back returns to the results, and closing the search to the files.
            compose.onNodeWithContentDescription(string(R.string.back)).performClick()
            waitForTag("search-results")
            compose.onNodeWithContentDescription(string(R.string.search_close)).performClick()
            waitForTag("file-tree")

            compose.onNodeWithTag("search-folder").performClick()
            typeSearch("nowhere")
            waitForTag("search-empty")
        }
    }

    @Test
    fun searchingTheFolderShowsWhatProAddsWithoutPro() {
        makeFolder()
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            pickFolder(scenario)
            waitFor(scenario, "README.md")
            compose.onNodeWithTag("search-folder").performClick()
            compose.onNodeWithTag("search-field").performTextInput("setup")
            waitForTag("search-locked")
            compose.onNodeWithTag("search-results").assertDoesNotExist()
            compose.onNodeWithTag("search-show-pro").performClick()
            waitForTag("pro-back")
        }
    }

    @Test
    fun opensAFolderAndReadsItsFiles() {
        makeFolder()
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            pickFolder(scenario)
            waitFor(scenario, "README.md")
            compose.onNodeWithText("Notes").assertIsDisplayed()
            compose.onNodeWithText("todo.txt").assertDoesNotExist()
            compose.onNodeWithText("images").assertDoesNotExist()
            compose.onNodeWithText("intro.md").assertDoesNotExist()

            compose.onNodeWithText("guide").performClick()
            waitFor(scenario, "intro.md")
            compose.onNodeWithText("intro.md").performClick()
            waitFor(scenario, "Intro text.")

            // Links to other Markdown files of the folder open them, at their heading.
            assertEquals(FileLinkResult.OPENED, followLink(scenario, "../README.md"))
            waitFor(scenario, "Welcome to the notes.")
            assertEquals(FileLinkResult.OPENED, followLink(scenario, "guide/intro.md", "setup"))
            waitFor(scenario, "Setup text.")
            compose.onNodeWithText("Setup text.").assertIsDisplayed()
            compose.onNodeWithText("Intro text.").assertDoesNotExist()
            assertEquals(FileLinkResult.SAME_FILE, followLink(scenario, "intro.md", "intro"))
            assertEquals(FileLinkResult.NOT_FOUND, followLink(scenario, "missing.md"))
            assertEquals(FileLinkResult.NOT_FOUND, followLink(scenario, "../../outside.md"))
            assertEquals(FileLinkResult.NOT_MARKDOWN, followLink(scenario, "../todo.txt"))

            // Images next to a file are found in the folder.
            val model = viewModel(scenario)
            scenario.onActivity {
                val images = model.localImages(model.document!!)!!
                assertEquals(TestDocumentsProvider.documentUri("images/dot.png"), images.uri("../images/dot.png"))
            }

            // Back goes to the list, with the file read last marked, then home.
            compose.onNodeWithContentDescription(string(R.string.back)).performClick()
            waitForTag("file-tree")
            compose.onNodeWithTag("folder-row-guide/intro.md").assertIsSelected()
            compose.onNodeWithContentDescription(string(R.string.close_folder)).performClick()
            waitFor(string(R.string.recent_folders))
            assertEquals(listOf(TestDocumentsProvider.treeUri.toString()), recentFolders.list().map { it.uri })
            // Files of a folder are not recent files of their own.
            assertTrue(recents.list().isEmpty())

            compose.onNodeWithText("Notes").performClick()
            waitForTag("folder-row-guide/intro.md")
            compose.onNodeWithTag("folder-row-guide/intro.md").assertIsSelected()
        }
    }

    @Test
    fun anotherFileReplacesTheOneBeingRead() {
        val second = file("second.md", "# Second\n\nSecond text.\n")
        ActivityScenario.launch<MainActivity>(viewIntent(file("first.md", "# First\n\nFirst text.\n"))).use { scenario ->
            waitFor("First text.")
            val model = viewModel(scenario)
            scenario.onActivity { model.open(agency.kumi.sumi.app.reader.OpenRequest.Document(second), fromOtherApp = true) }
            waitFor(scenario, "Second text.")
        }
    }

    @Test
    @Config(qualifiers = "w1300dp-h800dp")
    fun veryWideScreensShowTheFilesTheOutlineAndTheText() {
        makeFolder()
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            pickFolder(scenario)
            waitFor(scenario, "Welcome to the notes.")
            compose.onNodeWithText("guide").performClick()
            waitFor(scenario, "intro.md")
            compose.onNodeWithText("intro.md").performClick()
            waitFor(scenario, "Intro text.")
            compose.onNodeWithTag("outline-0").assertIsDisplayed()
            compose.onNodeWithContentDescription(string(R.string.contents)).assertDoesNotExist()
        }
    }

    @Test
    fun aFileOfTheFolderOpensAfterGoingBackToTheList() {
        makeFolder()
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            pickFolder(scenario)
            waitFor(scenario, "README.md")
            compose.onNodeWithText("README.md").performClick()
            waitFor(scenario, "Welcome to the notes.")
            compose.onNodeWithContentDescription(string(R.string.back)).performClick()
            waitForTag("file-tree")
            compose.onNodeWithText("guide").performClick()
            waitFor(scenario, "intro.md")
            compose.onNodeWithText("intro.md").performClick()
            waitFor(scenario, "Intro text.")
        }
    }

    @Test
    fun filesOpenedOnTheirOwnDoNotFollowLinksToOtherFiles() {
        ActivityScenario.launch<MainActivity>(viewIntent(file("alone.md", "# Alone\n\nAlone text.\n"))).use { scenario ->
            waitFor(scenario, "Alone text.")
            assertEquals(FileLinkResult.UNSUPPORTED, followLink(scenario, "other.md"))
        }
    }

    @Test
    @Config(qualifiers = "w1000dp-h700dp")
    fun wideScreensShowTheFileListBesideTheFile() {
        makeFolder()
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            pickFolder(scenario)
            // The README is shown at once.
            waitFor(scenario, "Welcome to the notes.")
            compose.onNodeWithTag("folder-row-README.md").assertIsSelected()
            compose.onNodeWithText("guide").performClick()
            waitFor(scenario, "intro.md")
            compose.onNodeWithText("intro.md").performClick()
            waitFor(scenario, "Intro text.")
            compose.onNodeWithTag("folder-row-guide/intro.md").assertIsSelected()
            compose.onNodeWithTag("file-tree").assertIsDisplayed()
        }
    }

    @Test
    fun aRecentFolderThatIsGoneIsDropped() {
        val top = makeFolder()
        recentFolders.add(RecentFile(TestDocumentsProvider.treeUri.toString(), "Notes", System.currentTimeMillis()))
        top.deleteRecursively()
        ActivityScenario.launch(MainActivity::class.java).use {
            compose.onNodeWithText("Notes").performClick()
            waitFor(string(R.string.error_folder_not_found))
            compose.onNodeWithText("Notes").assertDoesNotExist()
            assertTrue(recentFolders.list().isEmpty())
        }
    }
}
