package agency.kumi.sumi.app.ui

import agency.kumi.sumi.app.reader.CustomTheme
import agency.kumi.sumi.compose.SumiTheme
import agency.kumi.sumi.compose.defaultSumiTheme
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.isSpecified
import kotlin.math.roundToInt

/** How documents look: SumiApp's own theme, or the user's [custom] one (SumiApp Pro). */
@Composable
fun readerTheme(custom: CustomTheme?): SumiTheme {
    val base = defaultSumiTheme()
    val dark = isSystemInDarkTheme()
    return remember(base, custom, dark) { if (custom == null) base else base.withCustom(custom, dark) }
}

/** The page behind documents for [custom], or `null` for the app's own. */
@Composable
fun readerBackground(custom: CustomTheme?): Color? {
    val dark = isSystemInDarkTheme()
    return custom?.colors(dark)?.let { themeColor(it.background) }
}

/** The widest that documents may run: [custom]'s line length, or a comfortable width on tablets. */
fun readerMaxWidth(custom: CustomTheme?, theme: SumiTheme): Dp {
    val width = custom?.lineWidth ?: return 760.dp
    val size = if (theme.textStyle.fontSize.isSpecified) theme.textStyle.fontSize.value else 16f
    // A character is about half the text size wide; plus the side padding.
    return (width * size * 0.5f + 40f).dp
}

/** [custom]'s font, line spacing and colors on this theme. Without dark colors, dark mode keeps this theme's. */
internal fun SumiTheme.withCustom(custom: CustomTheme, dark: Boolean): SumiTheme {
    val family = when (custom.font) {
        CustomTheme.Font.SYSTEM, CustomTheme.Font.ROUNDED -> FontFamily.Default
        CustomTheme.Font.SERIF -> FontFamily.Serif
        CustomTheme.Font.MONOSPACED -> FontFamily.Monospace
    }
    val styled = copy(
        textStyle = textStyle.copy(
            fontFamily = family,
            lineHeight = if (textStyle.fontSize.isSpecified) textStyle.fontSize * custom.lineSpacing.toFloat() else textStyle.lineHeight,
        ),
    )
    val colors = custom.colors(dark) ?: return styled
    val text = themeColor(colors.text)
    val code = themeColor(colors.code)
    val rule = text.copy(alpha = 0.2f)
    return styled.copy(
        textColor = text,
        secondaryTextColor = text.copy(alpha = 0.7f),
        linkColor = themeColor(colors.accent),
        codeBackgroundColor = code,
        quoteBarColor = text.copy(alpha = 0.3f),
        ruleColor = rule,
        tableBorderColor = rule,
        tableHeaderBackgroundColor = code,
    )
}

/** The colors for light or dark mode; `null` in dark mode for a theme without dark colors. */
internal fun CustomTheme.colors(dark: Boolean): CustomTheme.Colors? = if (dark) this.dark else light

/** A `#RRGGBB` color; transparent when it is not one. */
fun themeColor(hex: String): Color = CustomTheme.rgb(hex)?.let { Color(0xFF000000.toInt() or it) } ?: Color.Transparent

/** A color as `#RRGGBB`. */
fun Color.themeHex(): String {
    val argb = ((red * 255).roundToInt() shl 16) or ((green * 255).roundToInt() shl 8) or (blue * 255).roundToInt()
    return "#%06X".format(argb and 0xFFFFFF)
}
