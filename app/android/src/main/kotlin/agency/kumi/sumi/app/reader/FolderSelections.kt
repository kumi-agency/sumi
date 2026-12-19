package agency.kumi.sumi.app.reader

import android.content.SharedPreferences
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/** Remembers which file was last read in each folder, by the file's document id. */
class FolderSelections(private val prefs: SharedPreferences, private val limit: Int = 50) {
    /** The file last read in the folder [folder] (its tree URI). */
    fun file(folder: String): String? = entries().firstOrNull { it.first == folder }?.second

    /** Saves [documentId] as the file read in [folder], or forgets the folder when it is `null`. */
    fun setFile(folder: String, documentId: String?) {
        val list = entries().filter { it.first != folder }.toMutableList()
        if (documentId != null) list.add(0, folder to documentId)
        val array = JSONArray()
        for ((key, file) in list.take(limit)) array.put(JSONObject().put("folder", key).put("file", file))
        prefs.edit().putString(KEY, array.toString()).apply()
    }

    private fun entries(): List<Pair<String, String>> {
        val stored = prefs.getString(KEY, null) ?: return emptyList()
        return try {
            val array = JSONArray(stored)
            (0 until array.length()).mapNotNull { i ->
                val entry = array.optJSONObject(i) ?: return@mapNotNull null
                val folder = entry.optString("folder").takeIf { it.isNotEmpty() } ?: return@mapNotNull null
                val file = entry.optString("file").takeIf { it.isNotEmpty() } ?: return@mapNotNull null
                folder to file
            }
        } catch (e: JSONException) {
            emptyList()
        }
    }

    private companion object {
        const val KEY = "folderSelections"
    }
}
