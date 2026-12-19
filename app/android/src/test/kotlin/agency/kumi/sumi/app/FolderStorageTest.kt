package agency.kumi.sumi.app

import agency.kumi.sumi.app.reader.DocumentLoader
import agency.kumi.sumi.app.reader.DocumentLoader.Failure
import agency.kumi.sumi.app.reader.DocumentLoader.LoadException
import agency.kumi.sumi.app.reader.FolderLoader
import agency.kumi.sumi.app.reader.FolderSelections
import agency.kumi.sumi.app.reader.RecentFile
import agency.kumi.sumi.app.reader.RecentFiles
import agency.kumi.sumi.app.reader.SafFolderSource
import android.content.Context
import android.content.SharedPreferences
import android.provider.DocumentsContract
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import java.io.File

/** Folders through a document provider, the file read last in each and recent folders, on Robolectric. */
@RunWith(AndroidJUnit4::class)
class FolderStorageTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val context: Context get() = ApplicationProvider.getApplicationContext()
    private val prefs: SharedPreferences get() = context.getSharedPreferences("test", Context.MODE_PRIVATE)

    private fun makeFolder(): File {
        val top = temporary.newFolder("Notes")
        File(top, "README.md").writeText("# Readme\n")
        File(top, "guide").mkdirs()
        File(top, "guide/intro.md").writeText("# Intro\n")
        File(top, "images").mkdirs()
        File(top, "images/dot.png").writeBytes(byteArrayOf(1, 2, 3))
        File(top, "todo.txt").writeText("x")
        TestDocumentsProvider.register(context, top)
        return top
    }

    @Test
    fun listsAFolderOfADocumentProvider() {
        makeFolder()
        val source = SafFolderSource(context.contentResolver, TestDocumentsProvider.treeUri)
        val top = source.children(TestDocumentsProvider.ROOT).sortedBy { it.name }
        assertEquals(listOf("README.md", "guide", "images", "todo.txt"), top.map { it.name })
        assertEquals(listOf(false, true, true, false), top.map { it.isFolder })
        assertEquals("root/guide", top[1].documentId)

        val folder = FolderLoader(context.contentResolver).load(TestDocumentsProvider.treeUri, "Untitled")
        assertEquals("Notes", folder.name)
        assertEquals(listOf("guide/intro.md", "README.md"), folder.listing.files.map { it.path })
        val readme = folder.listing.fileAt("README.md")!!
        assertEquals(TestDocumentsProvider.documentUri("README.md"), folder.documentUri(readme))
        assertEquals("root/README.md", DocumentsContract.getDocumentId(folder.documentUri(readme)))
        // Images live in folders the list leaves out.
        assertEquals(TestDocumentsProvider.documentUri("images/dot.png"), folder.documentUri("images/dot.png"))
        assertNull(folder.documentUri("images/none.png"))
    }

    @Test
    fun readsFilesOfTheFolderOneAfterAnother() {
        makeFolder()
        val folder = FolderLoader(context.contentResolver).load(TestDocumentsProvider.treeUri, "Untitled")
        val loader = DocumentLoader(context.contentResolver)
        for (path in listOf("README.md", "guide/intro.md", "README.md")) {
            val uri = folder.documentUri(folder.listing.fileAt(path)!!)
            assertTrue(path, loader.load(uri).text.startsWith("# "))
        }
    }

    @Test
    fun aFolderThatIsGoneCannotBeLoaded() {
        makeFolder().deleteRecursively()
        try {
            FolderLoader(context.contentResolver).load(TestDocumentsProvider.treeUri, "Untitled")
            fail("the folder is gone")
        } catch (e: LoadException) {
            assertEquals(Failure.NOT_FOUND, e.failure)
        }
    }

    @Test
    fun remembersTheFileReadLastInEachFolder() {
        val selections = FolderSelections(prefs, limit = 2)
        assertNull(selections.file("content://a"))
        selections.setFile("content://a", "a/1.md")
        selections.setFile("content://b", "b/1.md")
        selections.setFile("content://a", "a/2.md")
        assertEquals("a/2.md", selections.file("content://a"))
        assertEquals("b/1.md", selections.file("content://b"))
        selections.setFile("content://c", "c/1.md")
        // The folder read longest ago is forgotten first.
        assertNull(selections.file("content://b"))
        selections.setFile("content://a", null)
        assertNull(selections.file("content://a"))
        assertEquals("c/1.md", selections.file("content://c"))
    }

    @Test
    fun recentFoldersAreKeptApartFromRecentFiles() {
        val files = RecentFiles(prefs)
        val folders = RecentFiles(prefs, limit = 10, key = RecentFiles.FOLDERS)
        files.add(RecentFile("content://file", "a.md", 1))
        folders.add(RecentFile("content://tree", "Notes", 2))
        assertEquals(listOf("content://file"), files.list().map { it.uri })
        assertEquals(listOf("content://tree"), folders.list().map { it.uri })
        assertTrue(folders.contains("content://tree"))
    }
}
