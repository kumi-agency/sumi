package agency.kumi.sumi.app.reader

import android.content.SharedPreferences
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/** A file in the list of recent files, or a folder in the list of recent folders. */
data class RecentFile(
    /** The content URI the file was opened with (a tree URI for a folder). */
    val uri: String,
    /** The file's name, as its app reported it when it was opened. */
    val name: String,
    /** When it was last opened, in milliseconds since the epoch. */
    val openedAt: Long,
)

/** The files (or, with another [key], folders) opened lately, most recent first. */
class RecentFiles(
    private val prefs: SharedPreferences,
    private val limit: Int = 30,
    private val key: String = FILES,
) {
    /** The recent files, most recent first. */
    fun list(): List<RecentFile> {
        val stored = prefs.getString(key, null) ?: return emptyList()
        return try {
            val array = JSONArray(stored)
            (0 until array.length()).mapNotNull { i ->
                val entry = array.optJSONObject(i) ?: return@mapNotNull null
                val uri = entry.optString("uri").takeIf { it.isNotEmpty() } ?: return@mapNotNull null
                RecentFile(uri, entry.optString("name"), entry.optLong("openedAt"))
            }
        } catch (e: JSONException) {
            emptyList()
        }
    }

    /**
     * Puts [file] first, replacing an entry with the same URI. Returns the
     * entries that no longer fit, so that the caller can let go of them.
     */
    fun add(file: RecentFile): List<RecentFile> {
        val all = listOf(file) + list().filter { it.uri != file.uri }
        write(all.take(limit))
        return all.drop(limit)
    }

    /** Forgets the file with [uri]. */
    fun remove(uri: String) {
        write(list().filter { it.uri != uri })
    }

    /** Whether [uri] is in the list. */
    fun contains(uri: String): Boolean = list().any { it.uri == uri }

    private fun write(files: List<RecentFile>) {
        val array = JSONArray()
        for (file in files) {
            array.put(JSONObject().put("uri", file.uri).put("name", file.name).put("openedAt", file.openedAt))
        }
        prefs.edit().putString(key, array.toString()).apply()
    }

    companion object {
        /** Where recent files are kept. */
        const val FILES = "recentFiles"

        /** Where recent folders are kept. */
        const val FOLDERS = "recentFolders"
    }
}
