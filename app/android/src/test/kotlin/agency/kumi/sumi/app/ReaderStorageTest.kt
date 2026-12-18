package agency.kumi.sumi.app

import agency.kumi.sumi.app.reader.DocumentLoader
import agency.kumi.sumi.app.reader.DocumentLoader.Failure
import agency.kumi.sumi.app.reader.DocumentLoader.LoadException
import agency.kumi.sumi.app.reader.OpenRequest
import agency.kumi.sumi.app.reader.ReadingPositions
import agency.kumi.sumi.app.reader.RecentFile
import agency.kumi.sumi.app.reader.RecentFiles
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import java.io.File

/** Recent files, reading positions, intents and reading files, on Robolectric. */
@RunWith(AndroidJUnit4::class)
class ReaderStorageTest {
    @get:Rule
    val folder = TemporaryFolder()

    private val context: Context get() = ApplicationProvider.getApplicationContext()
    private val prefs: SharedPreferences get() = context.getSharedPreferences("test", Context.MODE_PRIVATE)

    @Test
    fun recentFilesKeepTheNewestFirstWithoutRepeats() {
        val recents = RecentFiles(prefs, limit = 2)
        assertTrue(recents.add(RecentFile("content://a", "a.md", 1)).isEmpty())
        assertTrue(recents.add(RecentFile("content://b", "b.md", 2)).isEmpty())
        assertTrue(recents.add(RecentFile("content://a", "a.md", 3)).isEmpty())
        assertEquals(listOf("content://a", "content://b"), recents.list().map { it.uri })
        assertEquals(3L, recents.list().first().openedAt)

        val dropped = recents.add(RecentFile("content://c", "c.md", 4))
        assertEquals(listOf("content://b"), dropped.map { it.uri })
        assertEquals(listOf("content://c", "content://a"), recents.list().map { it.uri })

        recents.remove("content://c")
        assertEquals(listOf("content://a"), recents.list().map { it.uri })
        assertTrue(recents.contains("content://a"))
        assertFalse(recents.contains("content://c"))
    }

    @Test
    fun recentFilesSurviveBadData() {
        prefs.edit().putString("recentFiles", "not json").commit()
        assertTrue(RecentFiles(prefs).list().isEmpty())
    }

    @Test
    fun readingPositionsRememberTheLatestFiles() {
        val positions = ReadingPositions(prefs, limit = 2)
        positions.setPosition("a", 0xFFFF_FFFF_FFFF_FF00uL)
        positions.setPosition("b", 2uL)
        assertEquals(0xFFFF_FFFF_FFFF_FF00uL, positions.position("a"))
        positions.setPosition("c", 3uL)
        assertNull(positions.position("a"))
        assertEquals(2uL, positions.position("b"))
        positions.setPosition("b", null)
        assertNull(positions.position("b"))
        assertEquals(3uL, positions.position("c"))
    }

    @Test
    fun intentsBecomeRequests() {
        val uri = Uri.parse("content://files/doc.md")
        assertEquals(OpenRequest.Document(uri), OpenRequest.from(Intent(Intent.ACTION_VIEW, uri)))
        val sharedFile = Intent(Intent.ACTION_SEND).setType("text/markdown").putExtra(Intent.EXTRA_STREAM, uri)
        assertEquals(OpenRequest.Document(uri), OpenRequest.from(sharedFile))
        val sharedText = Intent(Intent.ACTION_SEND).setType("text/plain")
            .putExtra(Intent.EXTRA_TEXT, "# Hi")
            .putExtra(Intent.EXTRA_SUBJECT, "Notes")
        assertEquals(OpenRequest.Text("# Hi", "Notes"), OpenRequest.from(sharedText))
        assertNull(OpenRequest.from(Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_TEXT, "  ")))
        assertNull(OpenRequest.from(Intent(Intent.ACTION_MAIN)))
        assertNull(OpenRequest.from(Intent(Intent.ACTION_VIEW)))
        assertNull(OpenRequest.from(null))
    }

    @Test
    fun loaderReadsAFileAndItsName() {
        val file = folder.newFile("Read me.md").apply { writeBytes(byteArrayOf(0xEF.toByte(), 0xBB.toByte(), 0xBF.toByte()) + "# Hi".toByteArray()) }
        val loaded = DocumentLoader(context.contentResolver).load(Uri.fromFile(file))
        assertEquals("Read me.md", loaded.name)
        assertEquals("# Hi", loaded.text)
    }

    @Test
    fun loaderSaysWhyAFileCannotBeRead() {
        val loader = DocumentLoader(context.contentResolver, limit = 8)
        assertFailure(Failure.NOT_FOUND) { loader.load(Uri.fromFile(File(folder.root, "gone.md"))) }
        val large = folder.newFile("large.md").apply { writeText("123456789") }
        assertFailure(Failure.TOO_LARGE) { loader.load(Uri.fromFile(large)) }
        val binary = folder.newFile("image.png").apply { writeBytes(byteArrayOf(1, 0, 2)) }
        assertFailure(Failure.NOT_TEXT) { loader.load(Uri.fromFile(binary)) }
    }

    private fun assertFailure(expected: Failure, block: () -> Unit) {
        try {
            block()
            fail("expected $expected")
        } catch (e: LoadException) {
            assertEquals(expected, e.failure)
        }
    }
}
