package agency.kumi.sumi.app.ui

import agency.kumi.sumi.app.R
import agency.kumi.sumi.app.reader.CustomTheme
import agency.kumi.sumi.compose.SumiTheme
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Slider
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * The user's themes (SumiApp Pro): pick the one documents use, make a new
 * one, change, share or delete one, or add one from a `.sumitheme` file.
 * Without Pro the screen says what themes do and offers Pro.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ThemesScreen(
    library: ThemeLibrary,
    proUnlocked: Boolean,
    onShowPro: () -> Unit,
    onBack: () -> Unit,
) {
    var editing by remember { mutableStateOf<CustomTheme?>(null) }
    editing?.let { theme ->
        BackHandler { editing = null }
        ThemeEditor(
            initial = theme,
            onCancel = { editing = null },
            onSave = { saved ->
                library.save(saved)
                library.select(saved.id)
                editing = null
            },
        )
        return
    }

    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val snackbar = remember { SnackbarHostState() }
    fun tell(text: Int) {
        scope.launch { snackbar.showSnackbar(context.getString(text)) }
    }

    val importer = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri: Uri? ->
        if (uri == null) return@rememberLauncherForActivityResult
        scope.launch {
            val text = withContext(Dispatchers.IO) {
                runCatching {
                    context.contentResolver.openInputStream(uri)?.use { it.readBytes().decodeToString() }
                }.getOrNull()
            }
            if (text == null) {
                tell(R.string.themes_read_failed)
                return@launch
            }
            try {
                library.select(library.import(text).id)
            } catch (e: CustomTheme.ReadError.NewerVersion) {
                tell(R.string.themes_newer_version)
            } catch (e: CustomTheme.ReadError) {
                tell(R.string.themes_not_a_theme)
            }
        }
    }
    var sharing by remember { mutableStateOf<CustomTheme?>(null) }
    val exporter = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { uri: Uri? ->
        val theme = sharing
        sharing = null
        if (uri == null || theme == null) return@rememberLauncherForActivityResult
        scope.launch {
            val written = withContext(Dispatchers.IO) {
                runCatching {
                    context.contentResolver.openOutputStream(uri, "wt")?.use { it.write(theme.toJson().encodeToByteArray()) }
                }.getOrNull() != null
            }
            tell(if (written) R.string.export_done else R.string.export_failed)
        }
    }

    fun whenUnlocked(action: () -> Unit) = if (proUnlocked) action() else onShowPro()

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(stringResource(R.string.themes_title)) },
                navigationIcon = {
                    IconButton(onClick = onBack, modifier = Modifier.testTag("themes-back")) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = stringResource(R.string.back))
                    }
                },
                actions = {
                    TextButton(
                        onClick = { whenUnlocked { importer.launch(arrayOf("application/json", "application/octet-stream", "text/*")) } },
                        modifier = Modifier.testTag("theme-import"),
                    ) {
                        Text(stringResource(R.string.themes_import))
                    }
                    IconButton(
                        onClick = { whenUnlocked { editing = library.newTheme() } },
                        modifier = Modifier.testTag("theme-new"),
                    ) {
                        Icon(Icons.Filled.Add, contentDescription = stringResource(R.string.themes_new))
                    }
                },
            )
        },
        snackbarHost = { SnackbarHost(snackbar) },
    ) { padding ->
        LazyColumn(Modifier.fillMaxSize().padding(padding).testTag("themes")) {
            if (!proUnlocked) {
                item {
                    Card(Modifier.fillMaxWidth().padding(16.dp)) {
                        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text(stringResource(R.string.pro_feature_themes), style = MaterialTheme.typography.titleMedium)
                            Text(stringResource(R.string.pro_feature_themes_detail))
                            Button(onClick = onShowPro, modifier = Modifier.testTag("themes-show-pro")) {
                                Text(stringResource(R.string.search_show_pro))
                            }
                        }
                    }
                }
            }
            item {
                ThemeRow(
                    theme = null,
                    name = stringResource(R.string.themes_standard),
                    detail = stringResource(R.string.themes_standard_detail),
                    selected = library.selectedId == null,
                    onSelect = { library.select(null) },
                    menu = null,
                )
            }
            items(library.themes, key = { it.id }) { theme ->
                ThemeRow(
                    theme = theme,
                    name = theme.name,
                    detail = describe(theme),
                    selected = library.selectedId == theme.id,
                    onSelect = { whenUnlocked { library.select(theme.id) } },
                    menu = { close ->
                        DropdownMenuItem(
                            text = { Text(stringResource(R.string.themes_edit)) },
                            onClick = {
                                close()
                                whenUnlocked { editing = theme }
                            },
                        )
                        DropdownMenuItem(
                            text = { Text(stringResource(R.string.themes_export)) },
                            onClick = {
                                close()
                                sharing = theme
                                exporter.launch(theme.fileName)
                            },
                        )
                        DropdownMenuItem(
                            text = { Text(stringResource(R.string.themes_delete)) },
                            onClick = {
                                close()
                                library.delete(theme.id)
                            },
                        )
                    },
                )
            }
        }
    }
}

@Composable
private fun describe(theme: CustomTheme): String {
    val font = stringResource(fontName(theme.font))
    val spacing = stringResource(R.string.themes_spacing_value, theme.lineSpacing)
    return theme.lineWidth?.let { stringResource(R.string.themes_detail_width, font, spacing, it) }
        ?: stringResource(R.string.themes_detail, font, spacing)
}

private fun fontName(font: CustomTheme.Font): Int = when (font) {
    CustomTheme.Font.SYSTEM -> R.string.themes_font_system
    CustomTheme.Font.SERIF -> R.string.themes_font_serif
    CustomTheme.Font.ROUNDED -> R.string.themes_font_rounded
    CustomTheme.Font.MONOSPACED -> R.string.themes_font_monospaced
}

@Composable
private fun ThemeRow(
    theme: CustomTheme?,
    name: String,
    detail: String,
    selected: Boolean,
    onSelect: () -> Unit,
    menu: (@Composable (close: () -> Unit) -> Unit)?,
) {
    Row(
        Modifier
            .fillMaxWidth()
            .selectable(selected = selected, onClick = onSelect, role = Role.RadioButton)
            .padding(horizontal = 16.dp, vertical = 10.dp)
            .testTag(if (theme == null) "theme-standard" else "theme-$name"),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        RadioButton(selected = selected, onClick = null)
        ThemeSwatch(theme)
        Column(Modifier.weight(1f)) {
            Text(name, style = MaterialTheme.typography.bodyLarge)
            Text(detail, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        if (menu != null) {
            var open by remember { mutableStateOf(false) }
            Box {
                IconButton(onClick = { open = true }, modifier = Modifier.testTag("theme-menu-$name")) {
                    Icon(Icons.Filled.MoreVert, contentDescription = stringResource(R.string.more_options))
                }
                DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
                    menu { open = false }
                }
            }
        }
    }
    HorizontalDivider()
}

/** "Aa" in a theme's text color and font on its page. */
@Composable
private fun ThemeSwatch(theme: CustomTheme?) {
    val dark = androidx.compose.foundation.isSystemInDarkTheme()
    val colors = theme?.let { it.colors(dark) ?: it.light }
    val shape = RoundedCornerShape(6.dp)
    Box(
        Modifier
            .size(width = 40.dp, height = 30.dp)
            .background(colors?.let { themeColor(it.background) } ?: MaterialTheme.colorScheme.surfaceVariant, shape)
            .border(1.dp, MaterialTheme.colorScheme.outlineVariant, shape),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            "Aa",
            color = colors?.let { themeColor(it.text) } ?: MaterialTheme.colorScheme.onSurface,
            fontFamily = theme?.let { familyOf(it.font) },
        )
    }
}

private fun familyOf(font: CustomTheme.Font): FontFamily = when (font) {
    CustomTheme.Font.SYSTEM, CustomTheme.Font.ROUNDED -> FontFamily.Default
    CustomTheme.Font.SERIF -> FontFamily.Serif
    CustomTheme.Font.MONOSPACED -> FontFamily.Monospace
}

/** Makes or changes a theme. Colors are typed as #RRGGBB, each with a sample beside it. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ThemeEditor(initial: CustomTheme, onCancel: () -> Unit, onSave: (CustomTheme) -> Unit) {
    var theme by remember(initial.id) { mutableStateOf(initial) }
    val valid = (theme.light.all + (theme.dark?.all ?: emptyList())).all { CustomTheme.rgb(it) != null }
    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(theme.name.ifBlank { stringResource(R.string.themes_title) }) },
                navigationIcon = {
                    IconButton(onClick = onCancel, modifier = Modifier.testTag("theme-cancel")) {
                        Icon(Icons.Filled.Close, contentDescription = stringResource(R.string.themes_cancel))
                    }
                },
                actions = {
                    TextButton(
                        onClick = { onSave(theme.copy(name = theme.name.trim().ifEmpty { "My Theme" })) },
                        enabled = valid,
                        modifier = Modifier.testTag("theme-save"),
                    ) {
                        Text(stringResource(R.string.themes_save))
                    }
                },
            )
        },
    ) { padding ->
        Column(
            Modifier.fillMaxSize().padding(padding).verticalScroll(rememberScrollState()),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Column(
                Modifier.widthIn(max = 560.dp).fillMaxWidth().padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                OutlinedTextField(
                    value = theme.name,
                    onValueChange = { theme = theme.copy(name = it) },
                    label = { Text(stringResource(R.string.themes_name)) },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth().testTag("theme-name"),
                )
                Text(stringResource(R.string.themes_font), style = MaterialTheme.typography.titleSmall)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    for (font in CustomTheme.Font.entries) {
                        FilterChip(
                            selected = theme.font == font,
                            onClick = { theme = theme.copy(font = font) },
                            label = { Text(stringResource(fontName(font)), fontFamily = familyOf(font)) },
                        )
                    }
                }
                Text(
                    stringResource(R.string.themes_line_spacing, theme.lineSpacing),
                    style = MaterialTheme.typography.titleSmall,
                )
                Slider(
                    value = theme.lineSpacing.toFloat(),
                    onValueChange = { theme = theme.copy(lineSpacing = (Math.round(it * 10) / 10.0)) },
                    valueRange = CustomTheme.lineSpacingRange.start.toFloat()..CustomTheme.lineSpacingRange.endInclusive.toFloat(),
                    steps = 13,
                )
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(R.string.themes_limit_width), Modifier.weight(1f))
                    Switch(
                        checked = theme.lineWidth != null,
                        onCheckedChange = { theme = theme.copy(lineWidth = if (it) 80 else null) },
                    )
                }
                theme.lineWidth?.let { width ->
                    Text(stringResource(R.string.themes_line_width, width))
                    Slider(
                        value = width.toFloat(),
                        onValueChange = { theme = theme.copy(lineWidth = (Math.round(it / 4) * 4)) },
                        valueRange = CustomTheme.lineWidthRange.first.toFloat()..CustomTheme.lineWidthRange.last.toFloat(),
                        steps = 24,
                    )
                }

                Text(stringResource(R.string.themes_colors), style = MaterialTheme.typography.titleMedium)
                ColorFields(theme.light) { theme = theme.copy(light = it) }

                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(R.string.themes_dark_colors), Modifier.weight(1f))
                    Switch(
                        checked = theme.dark != null,
                        onCheckedChange = { theme = theme.copy(dark = if (it) CustomTheme.sepia().dark else null) },
                    )
                }
                val dark = theme.dark
                if (dark != null) {
                    ColorFields(dark) { theme = theme.copy(dark = it) }
                } else {
                    Text(
                        stringResource(R.string.themes_dark_default),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }

                Text(stringResource(R.string.themes_preview), style = MaterialTheme.typography.titleMedium)
                ThemePreview(theme)
            }
        }
    }
}

@Composable
private fun ColorFields(colors: CustomTheme.Colors, onChange: (CustomTheme.Colors) -> Unit) {
    ColorField(stringResource(R.string.themes_color_text), colors.text) { onChange(colors.copy(text = it)) }
    ColorField(stringResource(R.string.themes_color_background), colors.background) { onChange(colors.copy(background = it)) }
    ColorField(stringResource(R.string.themes_color_links), colors.accent) { onChange(colors.copy(accent = it)) }
    ColorField(stringResource(R.string.themes_color_code), colors.code) { onChange(colors.copy(code = it)) }
}

@Composable
private fun ColorField(label: String, value: String, onChange: (String) -> Unit) {
    val valid = CustomTheme.rgb(value) != null
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Box(
            Modifier
                .size(32.dp)
                .background(if (valid) themeColor(value) else Color.Transparent, RoundedCornerShape(6.dp))
                .border(1.dp, MaterialTheme.colorScheme.outline, RoundedCornerShape(6.dp)),
        )
        OutlinedTextField(
            value = value,
            onValueChange = { text -> onChange(text.trim().uppercase().let { if (it.startsWith("#")) it else "#$it" }.take(7)) },
            label = { Text(label) },
            isError = !valid,
            supportingText = { if (!valid) Text(stringResource(R.string.themes_color_hint)) },
            singleLine = true,
            modifier = Modifier.weight(1f),
        )
    }
}

/** A few lines in a theme's light colors, to see a change as it is made. */
@Composable
private fun ThemePreview(theme: CustomTheme) {
    // The preview shows the light colors whatever the system's mode.
    val look = remember(theme) { SumiTheme.Light.withCustom(theme, dark = false) }
    Column(
        Modifier
            .fillMaxWidth()
            .background(themeColor(theme.light.background), RoundedCornerShape(8.dp))
            .padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(
            stringResource(R.string.themes_preview_heading),
            style = look.headingStyle(3),
            color = look.textColor,
        )
        Text(stringResource(R.string.themes_preview_text), style = look.textStyle, color = look.textColor)
        Text(stringResource(R.string.themes_preview_link), style = look.textStyle, color = look.linkColor)
        Box(
            Modifier
                .fillMaxWidth()
                .background(look.codeBackgroundColor, RoundedCornerShape(4.dp))
                .padding(8.dp),
        ) {
            Text("let answer = 42", style = look.codeTextStyle, color = look.textColor, fontWeight = FontWeight.Normal)
        }
        Spacer(Modifier.width(0.dp))
    }
}
