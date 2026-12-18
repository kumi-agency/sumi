package agency.kumi.sumi.app.reader

import android.content.ContentResolver
import android.net.Uri
import android.provider.OpenableColumns
import java.io.FileNotFoundException
import java.io.IOException

/** Reads documents through the content resolver. Blocks: call it off the main thread. */
class DocumentLoader(private val resolver: ContentResolver, private val limit: Int = MAX_BYTES) {
    /** A file's name (`null` when its app gives none) and its text. */
    class LoadedFile(val name: String?, val text: String)

    /** Why a file could not be opened. */
    enum class Failure { NOT_FOUND, NO_ACCESS, TOO_LARGE, NOT_TEXT, UNREADABLE }

    class LoadException(val failure: Failure, cause: Throwable? = null) : Exception(failure.name, cause)

    /** Reads and decodes the file [uri]. Throws [LoadException]. */
    fun load(uri: Uri): LoadedFile {
        val bytes = try {
            val stream = resolver.openInputStream(uri) ?: throw LoadException(Failure.NOT_FOUND)
            stream.use { it.readAtMost(limit) } ?: throw LoadException(Failure.TOO_LARGE)
        } catch (e: FileNotFoundException) {
            throw LoadException(Failure.NOT_FOUND, e)
        } catch (e: SecurityException) {
            throw LoadException(Failure.NO_ACCESS, e)
        } catch (e: IOException) {
            throw LoadException(Failure.UNREADABLE, e)
        }
        if (TextDecoding.looksBinary(bytes)) throw LoadException(Failure.NOT_TEXT)
        return LoadedFile(displayName(uri), TextDecoding.decode(bytes))
    }

    /** The name of the file [uri], from its app or else from the URI. */
    fun displayName(uri: Uri): String? {
        val queried = try {
            resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                val column = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (column >= 0 && cursor.moveToFirst()) cursor.getString(column) else null
            }
        } catch (e: RuntimeException) {
            // Some apps throw for columns they do not know.
            null
        }
        return queried?.takeIf { it.isNotBlank() }
            ?: uri.lastPathSegment?.substringAfterLast('/')?.takeIf { it.isNotBlank() }
    }

    companion object {
        /** The largest file the reader opens: 16 MB. */
        const val MAX_BYTES = 16 * 1024 * 1024
    }
}
