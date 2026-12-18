package agency.kumi.sumi.app.reader

import android.content.SharedPreferences
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/**
 * Remembers where the reader was in each file: the id of the block at the
 * top of the screen.
 *
 * Block ids come from the block's position in the file, so after the file
 * changes the saved id may be gone; [nearest] then finds the block that now
 * starts closest after it.
 */
class ReadingPositions(private val prefs: SharedPreferences, private val limit: Int = 200) {
    /** The saved block for the file [key]. */
    fun position(key: String): ULong? = entries().firstOrNull { it.first == key }?.second

    /** Saves [block] for the file [key], or forgets the file when [block] is `null`. */
    fun setPosition(key: String, block: ULong?) {
        val list = entries().filter { it.first != key }.toMutableList()
        if (block != null) list.add(0, key to block)
        val array = JSONArray()
        // Ids are 64-bit unsigned, so they are stored as strings.
        for ((path, id) in list.take(limit)) array.put(JSONObject().put("key", path).put("block", id.toString()))
        prefs.edit().putString(KEY, array.toString()).apply()
    }

    private fun entries(): List<Pair<String, ULong>> {
        val stored = prefs.getString(KEY, null) ?: return emptyList()
        return try {
            val array = JSONArray(stored)
            (0 until array.length()).mapNotNull { i ->
                val entry = array.optJSONObject(i) ?: return@mapNotNull null
                val block = entry.optString("block").toULongOrNull() ?: return@mapNotNull null
                entry.optString("key").takeIf { it.isNotEmpty() }?.let { it to block }
            }
        } catch (e: JSONException) {
            emptyList()
        }
    }

    companion object {
        private const val KEY = "readingPositions"

        /** The first of [ids] (in document order) at or after [saved], or the last one when every block starts before it. */
        fun nearest(saved: ULong, ids: List<ULong>): ULong? = ids.firstOrNull { it >= saved } ?: ids.lastOrNull()
    }
}
