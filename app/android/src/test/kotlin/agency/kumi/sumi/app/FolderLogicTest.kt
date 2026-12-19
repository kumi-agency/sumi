package agency.kumi.sumi.app

import agency.kumi.sumi.app.reader.FolderEntry
import agency.kumi.sumi.app.reader.FolderListing
import agency.kumi.sumi.app.reader.FolderLoader
import agency.kumi.sumi.app.reader.FolderLookup
import agency.kumi.sumi.app.reader.FolderPaths
import agency.kumi.sumi.app.reader.FolderSource
import agency.kumi.sumi.app.reader.MarkdownFiles
import agency.kumi.sumi.app.reader.NaturalOrder
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.FileNotFoundException

/** Listing folders and paths inside them, with a folder made up in memory. */
class FolderLogicTest {
    /** A folder in memory: paths of files, with folders made from them. Ids are the paths, the top is "". */
    private class FakeFolder(vararg files: String, private val types: Map<String, String> = emptyMap()) : FolderSource {
        val paths = files.toList()
        val unreadable = HashSet<String>()
        val listed = ArrayList<String>()

        override fun children(documentId: String): List<FolderEntry> {
            listed.add(documentId)
            if (documentId in unreadable) throw SecurityException(documentId)
            val prefix = if (documentId.isEmpty()) "" else "$documentId/"
            if (documentId.isNotEmpty() && paths.none { it.startsWith(prefix) }) throw FileNotFoundException(documentId)
            return paths.filter { it.startsWith(prefix) }
                .map { it.removePrefix(prefix).substringBefore('/') to it.removePrefix(prefix).contains('/') }
                .distinct()
                .map { (name, isFolder) -> FolderEntry(prefix + name, name, isFolder, types[prefix + name]) }
                // Apps list items in any order.
                .shuffled(java.util.Random(7))
        }
    }

    private fun FolderListing.paths() = files.map { it.path }

    @Test
    fun listsMarkdownFilesFoldersFirstInNaturalOrder() {
        val folder = FakeFolder(
            "b.md", "A.md", "10 notes.md", "2 notes.md", "notes.txt", "image.png",
            "guide/intro.MD", "guide/deep/more.markdown",
            "empty/notes.txt", ".hidden/a.md", "guide/.draft.md", "node_modules/pkg/readme.md",
            "Zeta/z.md", "alpha/a.md",
        )
        val listing = FolderListing.scan(folder, "")
        assertEquals(
            listOf(
                "alpha/a.md", "guide/deep/more.markdown", "guide/intro.MD", "Zeta/z.md",
                "2 notes.md", "10 notes.md", "A.md", "b.md",
            ),
            listing.paths(),
        )
        assertEquals(listOf("alpha", "guide", "Zeta", "2 notes.md", "10 notes.md", "A.md", "b.md"), listing.nodes.map { it.name })
        assertFalse(listing.truncated)
        // Folders the listing leaves out are not looked into.
        assertFalse(".hidden" in folder.listed)
        assertFalse("node_modules" in folder.listed)
    }

    @Test
    fun markdownTypesCountWithoutAnExtension() {
        val folder = FakeFolder("Notes", "Other", types = mapOf("Notes" to "text/markdown", "Other" to "text/plain"))
        assertEquals(listOf("Notes"), FolderListing.scan(folder, "").paths())
        assertTrue(MarkdownFiles.isMarkdown("a.mdown", null))
        assertFalse(MarkdownFiles.isMarkdown("a.txt", "text/plain"))
    }

    @Test
    fun stopsAtTheLimit() {
        val folder = FakeFolder("a.md", "b.md", "c/d.md", "c/e.md")
        // Items are read in name order, folders and files alike.
        val listing = FolderListing.scan(folder, "", limit = 3)
        assertTrue(listing.truncated)
        assertEquals(listOf("c/d.md", "a.md", "b.md"), listing.paths())
    }

    @Test
    fun leavesOutSubfoldersThatCannotBeReadButNotTheTop() {
        val folder = FakeFolder("a.md", "locked/b.md")
        folder.unreadable.add("locked")
        assertEquals(listOf("a.md"), FolderListing.scan(folder, "").paths())
        folder.unreadable.add("")
        try {
            FolderListing.scan(folder, "")
            fail("the top of the folder cannot be read")
        } catch (e: SecurityException) {
            // Expected.
        }
    }

    @Test
    fun aFolderThatHoldsItselfEnds() {
        val loop = FolderSource { id ->
            listOf(FolderEntry("loop", "loop", isFolder = true), FolderEntry("$id/a.md", "a.md", isFolder = false))
        }
        val listing = FolderListing.scan(loop, "top")
        assertEquals(listOf("loop/a.md", "a.md"), listing.paths())
    }

    @Test
    fun findsFilesAndTheFirstToShow() {
        val listing = FolderListing.scan(FakeFolder("guide/a.md", "index.md", "Readme.md", "z.md"), "")
        assertEquals("Readme.md", listing.defaultFile?.path)
        assertEquals("guide/a.md", listing.file("guide/a.md")?.path)
        assertEquals("guide/a.md", listing.fileAt("guide/a.md")?.documentId)
        assertNull(listing.file("guide"))
        assertNull(listing.file(null))
        assertNull(listing.fileAt("guide"))
        assertEquals("index.md", FolderListing.scan(FakeFolder("guide/a.md", "index.md"), "").defaultFile?.path)
        assertEquals("guide/a.md", FolderListing.scan(FakeFolder("guide/a.md"), "").defaultFile?.path)
        assertNull(FolderListing.scan(FakeFolder("a.txt"), "").defaultFile)
    }

    @Test
    fun rowsShowOpenFoldersOnly() {
        val listing = FolderListing.scan(FakeFolder("a/b/c.md", "a/d.md", "e.md"), "")
        assertEquals(listOf("a" to 0, "e.md" to 0), listing.rows(emptySet()).map { it.node.path to it.depth })
        assertEquals(
            listOf("a" to 0, "a/b" to 1, "a/d.md" to 1, "e.md" to 0),
            listing.rows(setOf("a")).map { it.node.path to it.depth },
        )
        // A folder inside a closed one stays hidden.
        assertEquals(listOf("a", "e.md"), listing.rows(setOf("a/b")).map { it.node.path })
        assertTrue(listing.rows(setOf("a")).first().isExpanded)
    }

    @Test
    fun listingsCompareByTheirFiles() {
        assertEquals(FolderListing.scan(FakeFolder("a.md", "b/c.md"), ""), FolderListing.scan(FakeFolder("b/c.md", "a.md"), ""))
        assertFalse(FolderListing.scan(FakeFolder("a.md"), "") == FolderListing.scan(FakeFolder("b.md"), ""))
    }

    @Test
    fun naturalOrder() {
        val names = listOf("file10.md", "File2.md", "file1.md", "b.md", "a.md", "01.md", "1.md", "é.md", "e.md")
        assertEquals(
            listOf("1.md", "01.md", "a.md", "b.md", "e.md", "é.md", "file1.md", "File2.md", "file10.md"),
            names.sortedWith(NaturalOrder),
        )
        assertEquals(0, NaturalOrder.compare("a", "a"))
        assertTrue(NaturalOrder.compare("A", "a") != 0)
    }

    @Test
    fun resolvesLinksInsideTheFolder() {
        assertEquals("guide/b.md", FolderPaths.resolve("guide/a.md", "b.md"))
        assertEquals("guide/b.md", FolderPaths.resolve("guide/a.md", "./b.md"))
        assertEquals("README.md", FolderPaths.resolve("guide/a.md", "../README.md"))
        assertEquals("docs/x.md", FolderPaths.resolve("guide/deep/a.md", "/docs/x.md"))
        assertEquals("docs/x.md", FolderPaths.resolve("a.md", "docs//x.md"))
        assertEquals("images/a.png", FolderPaths.resolve("a.md", "images/a.png"))
        assertNull(FolderPaths.resolve("a.md", "../outside.md"))
        assertNull(FolderPaths.resolve("guide/a.md", "../../x.md"))
        assertNull(FolderPaths.resolve("guide/a.md", ".."))
        assertEquals(listOf("a", "a/b"), FolderPaths.ancestors("a/b/c.md"))
        assertTrue(FolderPaths.ancestors("c.md").isEmpty())
    }

    @Test
    fun looksUpItemsByPathOnce() {
        val folder = FakeFolder("images/a.png", "images/b.png", "doc.md")
        val lookup = FolderLookup(folder, "")
        assertEquals("images/a.png", lookup.documentId("images/a.png"))
        assertEquals("images/b.png", lookup.documentId("images/b.png"))
        assertNull(lookup.documentId("images/c.png"))
        assertNull(lookup.documentId("other/a.png"))
        assertEquals(listOf("", "images"), folder.listed)
    }

    @Test
    fun namesFoldersFromTheirIds() {
        assertEquals("notes", FolderLoader.nameFromId("primary:Documents/notes"))
        assertEquals("Download", FolderLoader.nameFromId("primary:Download"))
        assertNull(FolderLoader.nameFromId("primary:"))
    }
}
