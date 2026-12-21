package agency.kumi.sumi.app.reader

import agency.kumi.sumi.ffi.parse as parseMarkdown
import android.content.ContentResolver
import android.net.Uri
import android.provider.DocumentsContract.Document
import java.util.concurrent.ConcurrentHashMap

/**
 * Searches the files of an open folder. Each file is read and parsed once
 * and kept until its modification time or size changes, so that typing a
 * longer query does not read the folder again. Blocks: call it off the main
 * thread.
 */
class FolderSearcher(private val resolver: ContentResolver) {
    private class Entry(val stamp: List<Long?>, val pieces: List<SearchPiece>)

    private val loader = DocumentLoader(resolver)
    // Searches run off the main thread while the folder can be closed on it.
    private val cache = ConcurrentHashMap<String, Entry>()

    /**
     * Searches every file of [folder] for [query], in the order of its list,
     * until [TOTAL_LIMIT][FolderSearch.TOTAL_LIMIT] matches. Stops early,
     * returning what it has, when [isActive] turns false.
     */
    fun search(query: String, folder: OpenFolder, isActive: () -> Boolean = { true }): Pair<List<FileSearchResult>, Int> {
        val results = ArrayList<FileSearchResult>()
        var count = 0
        for (node in folder.listing.files) {
            if (!isActive()) break
            val left = FolderSearch.TOTAL_LIMIT - count
            if (left <= 0) break
            val (hits, matches) = FolderSearch.search(query, pieces(folder.documentUri(node)), countLimit = left)
            if (matches == 0) continue
            count += matches
            results += FileSearchResult(node, hits, matches)
        }
        return results to count
    }

    /** Forgets the files read, when their folder is closed. */
    fun clear() {
        cache.clear()
    }

    private fun pieces(uri: Uri): List<SearchPiece> {
        val key = uri.toString()
        val stamp = stamp(uri)
        cache[key]?.let { if (it.stamp == stamp && stamp.any { value -> value != null }) return it.pieces }
        val pieces = try {
            FolderSearch.pieces(parseMarkdown(loader.load(uri).text, SEARCH_OPTIONS))
        } catch (e: DocumentLoader.LoadException) {
            emptyList()
        }
        cache[key] = Entry(stamp, pieces)
        return pieces
    }

    /** The file's modification time and size, as its app reports them. */
    private fun stamp(uri: Uri): List<Long?> = try {
        resolver.query(uri, arrayOf(Document.COLUMN_LAST_MODIFIED, Document.COLUMN_SIZE), null, null, null)?.use { cursor ->
            if (!cursor.moveToFirst()) return@use null
            listOf(Document.COLUMN_LAST_MODIFIED, Document.COLUMN_SIZE).map { name ->
                val column = cursor.getColumnIndex(name)
                if (column < 0 || cursor.isNull(column)) null else cursor.getLong(column)
            }
        } ?: listOf(null, null)
    } catch (e: RuntimeException) {
        listOf(null, null)
    }

    companion object {
        /** The reader's options, so that block ids match the document shown; search needs no highlighting. */
        private val SEARCH_OPTIONS = ReaderDocument.parseOptions.copy(highlightCode = false)
    }
}
