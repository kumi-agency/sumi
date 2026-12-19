package agency.kumi.sumi.app.reader

import agency.kumi.sumi.app.reader.DocumentLoader.Failure
import agency.kumi.sumi.app.reader.DocumentLoader.LoadException
import android.content.ContentResolver
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import java.io.FileNotFoundException

/** The items of a folder the user gave access to in the system's folder picker (a document tree). */
class SafFolderSource(private val resolver: ContentResolver, private val tree: Uri) : FolderSource {
    override fun children(documentId: String): List<FolderEntry> {
        val uri = DocumentsContract.buildChildDocumentsUriUsingTree(tree, documentId)
        // The form of query that document providers implement.
        val cursor = resolver.query(uri, PROJECTION, null, null) ?: throw FileNotFoundException(uri.toString())
        return cursor.use {
            val idColumn = it.getColumnIndex(Document.COLUMN_DOCUMENT_ID)
            val nameColumn = it.getColumnIndex(Document.COLUMN_DISPLAY_NAME)
            val typeColumn = it.getColumnIndex(Document.COLUMN_MIME_TYPE)
            if (idColumn < 0 || nameColumn < 0) return@use emptyList()
            val entries = ArrayList<FolderEntry>()
            while (it.moveToNext()) {
                val id = it.getString(idColumn) ?: continue
                val name = it.getString(nameColumn) ?: continue
                val type = if (typeColumn >= 0) it.getString(typeColumn) else null
                entries.add(FolderEntry(id, name, type == Document.MIME_TYPE_DIR, type))
            }
            entries
        }
    }

    private companion object {
        val PROJECTION = arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE)
    }
}

/** A folder open for reading: its name and the Markdown files in it. */
class OpenFolder(
    /** The folder's tree URI, from the folder picker. */
    val uri: Uri,
    val name: String,
    val listing: FolderListing,
    private val lookup: FolderLookup,
) {
    val key: String get() = uri.toString()

    /** The content URI of a listed file. */
    fun documentUri(node: FolderNode): Uri = DocumentsContract.buildDocumentUriUsingTree(uri, node.documentId)

    /** The content URI of the item at [path] in the folder, or `null` when there is none. Blocks. */
    fun documentUri(path: String): Uri? =
        lookup.documentId(path)?.let { DocumentsContract.buildDocumentUriUsingTree(uri, it) }
}

/** Lists folders through the content resolver. Blocks: call it off the main thread. */
class FolderLoader(private val resolver: ContentResolver) {
    /** Lists the folder [tree], a tree URI from the folder picker. Throws [LoadException]. */
    fun load(tree: Uri, untitled: String): OpenFolder {
        try {
            val rootId = DocumentsContract.getTreeDocumentId(tree)
            val source = SafFolderSource(resolver, tree)
            val listing = FolderListing.scan(source, rootId)
            val name = displayName(tree, rootId) ?: nameFromId(rootId) ?: untitled
            return OpenFolder(tree, name, listing, FolderLookup(source, rootId))
        } catch (e: SecurityException) {
            throw LoadException(Failure.NO_ACCESS, e)
        } catch (e: FileNotFoundException) {
            throw LoadException(Failure.NOT_FOUND, e)
        } catch (e: IllegalArgumentException) {
            // Not a folder, or a folder its app no longer knows.
            throw LoadException(Failure.NOT_FOUND, e)
        } catch (e: LoadException) {
            throw e
        } catch (e: Exception) {
            throw LoadException(Failure.UNREADABLE, e)
        }
    }

    private fun displayName(tree: Uri, rootId: String): String? = try {
        val uri = DocumentsContract.buildDocumentUriUsingTree(tree, rootId)
        resolver.query(uri, arrayOf(Document.COLUMN_DISPLAY_NAME), null, null)?.use { cursor ->
            val column = cursor.getColumnIndex(Document.COLUMN_DISPLAY_NAME)
            if (column >= 0 && cursor.moveToFirst()) cursor.getString(column) else null
        }?.takeIf { it.isNotBlank() }
    } catch (e: RuntimeException) {
        null
    }

    companion object {
        /** A name from a document id such as `primary:Documents/notes`, for apps that report none. */
        fun nameFromId(documentId: String): String? =
            documentId.substringAfterLast('/').substringAfterLast(':').takeIf { it.isNotBlank() }
    }
}
