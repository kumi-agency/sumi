package agency.kumi.sumi.app.reader

import android.content.SharedPreferences
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/** A file in the list of recent files. */
data class RecentFile(
    /** The content URI the file was opened with. */
    val uri: String,
    /** The file's name, as its app reported it when it was opened. */
    val name: String,
    /** When it was last opened, in milliseconds since the epoch. */
    val openedAt: Long,
)

/** The files opened lately, most recent first. */
class RecentFiles(private val prefs: SharedPreferences, private val limit: Int = 30) {
    /** The recent files, most recent first. */
    fun list(): List<RecentFile> {
        val stored = prefs.getString(KEY, null) ?: return emptyList()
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
        prefs.edit().putString(KEY, array.toString()).apply()
    }

    private companion object {
        const val KEY = "recentFiles"
    }
}
