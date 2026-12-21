package agency.kumi.sumi.app

import android.Manifest
import android.content.Context
import android.content.pm.ProviderInfo
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.CancellationSignal
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import android.provider.DocumentsContract.Root
import android.provider.DocumentsProvider
import org.robolectric.Robolectric
import org.robolectric.Shadows.shadowOf
import java.io.File
import java.io.FileInputStream
import java.io.FileNotFoundException

/**
 * A document provider over a folder on disk, as the system's folder picker
 * hands the app: the folder is the tree `root`, and an item's id is `root/`
 * and its path.
 */
class TestDocumentsProvider : DocumentsProvider() {
    override fun onCreate(): Boolean = true

    override fun queryRoots(projection: Array<out String>?): Cursor = MatrixCursor(projection ?: arrayOf(Root.COLUMN_ROOT_ID))

    override fun queryDocument(documentId: String, projection: Array<out String>?): Cursor {
        val file = file(documentId)
        if (!file.exists()) throw FileNotFoundException(documentId)
        return MatrixCursor(projection ?: COLUMNS).apply { add(this, documentId, file) }
    }

    override fun queryChildDocuments(parentDocumentId: String, projection: Array<out String>?, sortOrder: String?): Cursor {
        val folder = file(parentDocumentId)
        if (!folder.isDirectory) throw FileNotFoundException(parentDocumentId)
        val cursor = MatrixCursor(projection ?: COLUMNS)
        for (child in folder.listFiles().orEmpty()) add(cursor, "$parentDocumentId/${child.name}", child)
        return cursor
    }

    override fun openDocument(documentId: String, mode: String, signal: CancellationSignal?): ParcelFileDescriptor =
        ParcelFileDescriptor.open(file(documentId), ParcelFileDescriptor.MODE_READ_ONLY)

    override fun isChildDocument(parentDocumentId: String, documentId: String): Boolean =
        documentId.startsWith("$parentDocumentId/")

    private fun add(cursor: MatrixCursor, id: String, file: File) {
        cursor.newRow()
            .add(Document.COLUMN_DOCUMENT_ID, id)
            .add(Document.COLUMN_DISPLAY_NAME, if (id == ROOT) top.name else file.name)
            .add(Document.COLUMN_MIME_TYPE, if (file.isDirectory) Document.MIME_TYPE_DIR else "application/octet-stream")
            .add(Document.COLUMN_SIZE, file.length())
            .add(Document.COLUMN_LAST_MODIFIED, file.lastModified())
            .add(Document.COLUMN_FLAGS, 0)
    }

    companion object {
        const val AUTHORITY = "agency.kumi.sumi.app.test.documents"
        const val ROOT = "root"
        private val COLUMNS = arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE)

        private lateinit var top: File

        private fun file(documentId: String): File =
            if (documentId == ROOT) top else File(top, documentId.removePrefix("$ROOT/"))

        /** The tree URI of the folder, as the folder picker returns it. */
        val treeUri: Uri get() = DocumentsContract.buildTreeDocumentUri(AUTHORITY, ROOT)

        /** The content URI of the file at [path] in the folder, as the app reads it. */
        fun documentUri(path: String): Uri = DocumentsContract.buildDocumentUriUsingTree(treeUri, "$ROOT/$path")

        /**
         * Serves [folder] as a folder tree. Files under it are also
         * registered with Robolectric's content resolver, which may not
         * open provider files itself.
         */
        fun register(context: Context, folder: File) {
            top = folder
            val info = ProviderInfo().apply {
                authority = AUTHORITY
                exported = true
                grantUriPermissions = true
                readPermission = Manifest.permission.MANAGE_DOCUMENTS
                writePermission = Manifest.permission.MANAGE_DOCUMENTS
            }
            Robolectric.buildContentProvider(TestDocumentsProvider::class.java).create(info)
            val resolver = shadowOf(context.contentResolver)
            folder.walkTopDown().filter { it.isFile }.forEach { file ->
                resolver.registerInputStreamSupplier(documentUri(file.relativeTo(folder).invariantSeparatorsPath)) {
                    FileInputStream(file)
                }
            }
        }
    }
}
