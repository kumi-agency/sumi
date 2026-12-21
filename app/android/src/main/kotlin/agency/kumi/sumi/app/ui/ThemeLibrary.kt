package agency.kumi.sumi.app.ui

import agency.kumi.sumi.app.reader.CustomTheme
import android.content.Context
import android.content.SharedPreferences
import androidx.annotation.VisibleForTesting
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.staticCompositionLocalOf

/**
 * The user's own themes (SumiApp Pro) and the one in use, kept in shared
 * preferences and read by the screens as Compose state.
 */
class ThemeLibrary(private val prefs: SharedPreferences) {
    var themes: List<CustomTheme> by mutableStateOf(CustomTheme.listFromJson(prefs.getString(THEMES, null)))
        private set

    /** The theme chosen; `null` for SumiApp's own look. */
    var selectedId: String? by mutableStateOf(prefs.getString(SELECTED, null))
        private set

    val selected: CustomTheme? get() = themes.firstOrNull { it.id == selectedId }

    /** The theme documents use: the chosen one with Pro, none without. Themes stay saved without Pro. */
    fun active(proUnlocked: Boolean): CustomTheme? = if (proUnlocked) selected else null

    fun select(id: String?) {
        selectedId = id?.takeIf { wanted -> themes.any { it.id == wanted } }
        prefs.edit().putString(SELECTED, selectedId).apply()
    }

    /** Adds a theme, or saves the changes to one. */
    fun save(theme: CustomTheme) {
        val index = themes.indexOfFirst { it.id == theme.id }
        store(if (index >= 0) themes.toMutableList().also { it[index] = theme } else themes + theme)
    }

    fun delete(id: String) {
        store(themes.filterNot { it.id == id })
        if (selectedId == id) select(null)
    }

    /** Adds the theme in a `.sumitheme` file; throws [CustomTheme.ReadError] for other files. */
    fun import(text: String): CustomTheme = CustomTheme.read(text).also { save(it) }

    /** A new theme to start from, with a name no other theme has. */
    fun newTheme(): CustomTheme {
        val names = themes.map { it.name }.toSet()
        var name = "My Theme"
        var number = 2
        while (name in names) name = "My Theme ${number++}"
        return CustomTheme.sepia(name)
    }

    private fun store(list: List<CustomTheme>) {
        themes = list
        prefs.edit().putString(THEMES, CustomTheme.listToJson(list)).apply()
    }

    companion object {
        private const val PREFS = "custom_themes"
        private const val THEMES = "themes"
        private const val SELECTED = "selected"

        @Volatile
        private var instance: ThemeLibrary? = null

        fun get(context: Context): ThemeLibrary = instance ?: synchronized(this) {
            instance ?: ThemeLibrary(
                context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE),
            ).also { instance = it }
        }

        /** Forgets the library, so that the next [get] reads the preferences again (tests). */
        @VisibleForTesting
        fun reset() {
            instance = null
        }
    }
}

/** The user's theme that documents use, or `null` for SumiApp's own look. */
val LocalCustomTheme = compositionLocalOf<CustomTheme?> { null }

/** Opens the themes from the reader's menu; `null` hides the menu item. */
val LocalOpenThemes = staticCompositionLocalOf<(() -> Unit)?> { null }
