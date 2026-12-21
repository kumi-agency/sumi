package agency.kumi.sumi.app.reader

import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import java.util.UUID

/**
 * A theme of the user's own (SumiApp Pro): the font, the line spacing, how
 * wide lines may run, and the colors for light and dark mode. Saved as a
 * small JSON file (`.sumitheme`) that SumiApp reads the same way on every
 * platform, so a theme made on a Mac also works here.
 */
data class CustomTheme(
    val id: String = UUID.randomUUID().toString(),
    val name: String,
    val font: Font = Font.SYSTEM,
    /** The distance from one line to the next, as a multiple of the text size. */
    val lineSpacing: Double = 1.5,
    /** The most characters a line holds, roughly; `null` for the width of the screen. */
    val lineWidth: Int? = 80,
    val light: Colors,
    /** The colors in dark mode; `null` uses the reader's own dark colors. */
    val dark: Colors? = null,
) {
    /** The kind of type for body text: the system's font of that kind. */
    enum class Font(val key: String) {
        SYSTEM("system"),
        SERIF("serif"),
        ROUNDED("rounded"),
        MONOSPACED("monospaced"),
        ;

        companion object {
            fun of(key: String?): Font? = entries.firstOrNull { it.key == key }
        }
    }

    /** Colors as `#RRGGBB` text. */
    data class Colors(
        val text: String,
        val background: String,
        /** Links. */
        val accent: String,
        /** The background of code blocks and inline code. */
        val code: String,
    ) {
        val all: List<String> get() = listOf(text, background, accent, code)

        internal fun toJson(): JSONObject = JSONObject()
            .put("text", text)
            .put("background", background)
            .put("accent", accent)
            .put("code", code)

        internal companion object {
            fun fromJson(json: JSONObject): Colors = Colors(
                text = json.getString("text"),
                background = json.getString("background"),
                accent = json.getString("accent"),
                code = json.getString("code"),
            )
        }
    }

    /** Why a file is not a theme SumiApp can use. */
    sealed class ReadError(message: String) : Exception(message) {
        /** The file is not JSON, or not a SumiApp theme. */
        class NotATheme : ReadError("not a SumiApp theme")

        /** A theme from a newer SumiApp. */
        class NewerVersion(val version: Int) : ReadError("theme version $version")

        /** A color that is not `#RRGGBB`. */
        class BadColor(val color: String) : ReadError("bad color $color")
    }

    /** The space line spacing adds between lines, as a multiple of the text size: fonts are about 1.2 apart. */
    val extraLineSpacing: Double get() = (lineSpacing - 1.2).coerceAtLeast(0.0)

    /** The theme as a file, readable by people too. */
    fun toJson(): String {
        val json = JSONObject()
            .put("format", FORMAT)
            .put("version", VERSION)
            .put("id", id)
            .put("name", name)
            .put("font", font.key)
            .put("lineSpacing", lineSpacing)
            .put("light", light.toJson())
        lineWidth?.let { json.put("lineWidth", it) }
        dark?.let { json.put("dark", it.toJson()) }
        return json.toString(2)
    }

    /** A file name for the theme: its name, without characters that file systems refuse. */
    val fileName: String
        get() {
            val cleaned = name.filterNot { it in "/\\:?%*|\"<>" }
            return cleaned.ifEmpty { "Theme" } + "." + FILE_EXTENSION
        }

    companion object {
        const val FORMAT = "sumi-theme"
        const val VERSION = 1
        const val FILE_EXTENSION = "sumitheme"
        val lineSpacingRange = 1.0..2.4
        val lineWidthRange = 40..140

        /** Warm paper colors, a serif font and short lines: the starting point of a new theme. */
        fun sepia(name: String = "Sepia") = CustomTheme(
            name = name,
            font = Font.SERIF,
            lineSpacing = 1.6,
            lineWidth = 72,
            light = Colors(text = "#433422", background = "#F4ECD8", accent = "#8A4B08", code = "#EADFC4"),
            dark = Colors(text = "#E8DCC2", background = "#2B2621", accent = "#E0A458", code = "#3A332C"),
        )

        /**
         * Reads a theme file. Values out of range are brought into range, and
         * the theme gets a new id, so that importing a file twice makes two
         * themes.
         */
        fun read(text: String): CustomTheme = fromJson(text).copy(id = UUID.randomUUID().toString())

        /** Reads a theme as saved, keeping its id. */
        internal fun fromJson(text: String): CustomTheme {
            val json = try {
                JSONObject(text)
            } catch (e: JSONException) {
                throw ReadError.NotATheme()
            }
            if (json.optString("format") != FORMAT) throw ReadError.NotATheme()
            val version = json.optInt("version", VERSION)
            if (version > VERSION) throw ReadError.NewerVersion(version)
            val theme = try {
                CustomTheme(
                    id = json.optString("id").ifEmpty { UUID.randomUUID().toString() },
                    name = json.optString("name").trim().ifEmpty { "Imported Theme" },
                    font = Font.of(json.optString("font", "system")) ?: throw ReadError.NotATheme(),
                    lineSpacing = json.optDouble("lineSpacing", 1.5).let { if (it.isNaN()) 1.5 else it }
                        .coerceIn(lineSpacingRange),
                    lineWidth = if (json.isNull("lineWidth")) null else json.getInt("lineWidth").coerceIn(lineWidthRange),
                    light = Colors.fromJson(json.getJSONObject("light")),
                    dark = if (json.isNull("dark")) null else Colors.fromJson(json.getJSONObject("dark")),
                )
            } catch (e: JSONException) {
                throw ReadError.NotATheme()
            }
            for (color in theme.light.all + (theme.dark?.all ?: emptyList())) {
                if (rgb(color) == null) throw ReadError.BadColor(color)
            }
            return theme
        }

        /** A `#RRGGBB` color as 0xRRGGBB, or `null` when it is not one. */
        fun rgb(hex: String): Int? {
            val text = hex.trim()
            if (!text.startsWith("#") || text.length != 7) return null
            val digits = text.substring(1)
            if (!digits.all { it in '0'..'9' || it.lowercaseChar() in 'a'..'f' }) return null
            return digits.toInt(16)
        }

        /** Themes as saved together. */
        fun listToJson(themes: List<CustomTheme>): String =
            JSONArray(themes.map { JSONObject(it.toJson()) }).toString()

        /** Themes saved with [listToJson]; ones that no longer read are left out. */
        fun listFromJson(text: String?): List<CustomTheme> {
            if (text.isNullOrEmpty()) return emptyList()
            val array = try {
                JSONArray(text)
            } catch (e: JSONException) {
                return emptyList()
            }
            return (0 until array.length()).mapNotNull { index ->
                try {
                    fromJson(array.getJSONObject(index).toString())
                } catch (e: Exception) {
                    null
                }
            }
        }
    }
}
