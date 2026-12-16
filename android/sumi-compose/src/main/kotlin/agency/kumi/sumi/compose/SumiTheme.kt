package agency.kumi.sumi.compose

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.isSpecified
import androidx.compose.ui.unit.sp

/**
 * Text styles, colors and spacing used by the Sumi composables.
 *
 * Start from [Light], [Dark] or [defaultSumiTheme] and change what you need
 * with `copy`. Sizes are in `sp`, so they follow the system font scale.
 */
@Immutable
data class SumiTheme(
    /** Style of paragraphs and list items. */
    val textStyle: TextStyle,
    /** Style of code blocks. Inline code uses the same family. */
    val codeTextStyle: TextStyle,
    /** Size of heading levels 1 to 6, relative to [textStyle]. */
    val headingScale: List<Float> = listOf(1.75f, 1.45f, 1.25f, 1.1f, 1.0f, 0.9f),
    /** Inline code size relative to the surrounding text. */
    val inlineCodeScale: Float = 0.92f,
    val textColor: Color,
    val secondaryTextColor: Color,
    val linkColor: Color,
    val codeBackgroundColor: Color,
    val quoteBarColor: Color,
    val ruleColor: Color,
    /** Space between blocks. */
    val blockSpacing: Dp = 8.dp,
    /** Extra space above headings. */
    val headingSpacing: Dp = 8.dp,
    /** Indentation per list or quote level. */
    val indentWidth: Dp = 22.dp,
    /** Width of a block quote bar. */
    val quoteBarWidth: Dp = 3.dp,
    /** Padding inside code blocks. */
    val codePadding: Dp = 10.dp,
    /** Corner radius of code blocks. */
    val codeCornerRadius: Dp = 6.dp,
    /** Color of table borders; [ruleColor] when unspecified. */
    val tableBorderColor: Color = Color.Unspecified,
    /** Background of a table's header row; [codeBackgroundColor] when unspecified. */
    val tableHeaderBackgroundColor: Color = Color.Unspecified,
    /** Horizontal padding inside table cells. */
    val tableCellPaddingHorizontal: Dp = 10.dp,
    /** Vertical padding inside table cells. */
    val tableCellPaddingVertical: Dp = 6.dp,
    /** Widest a table column grows before its text wraps, padding not included. */
    val tableMaxColumnWidth: Dp = 280.dp,
) {
    /** The bold style of a heading level (1 to 6). */
    fun headingStyle(level: Int): TextStyle {
        val scale = headingScale.getOrElse(level.coerceIn(1, headingScale.size) - 1) { 1f }
        return textStyle.copy(
            fontSize = if (textStyle.fontSize.isSpecified) textStyle.fontSize * scale else textStyle.fontSize,
            lineHeight = if (textStyle.lineHeight.isSpecified) textStyle.lineHeight * scale else textStyle.lineHeight,
            fontWeight = FontWeight.Bold,
        )
    }

    companion object {
        private val body = TextStyle(fontSize = 16.sp, lineHeight = 24.sp)
        private val code = TextStyle(fontFamily = FontFamily.Monospace, fontSize = 14.sp, lineHeight = 20.sp)

        /** A theme for light backgrounds. */
        val Light = SumiTheme(
            textStyle = body,
            codeTextStyle = code,
            textColor = Color(0xFF1C1B1F),
            secondaryTextColor = Color(0xFF5F6368),
            linkColor = Color(0xFF1A66D2),
            codeBackgroundColor = Color(0x14000000),
            quoteBarColor = Color(0x33000000),
            ruleColor = Color(0x1F000000),
        )

        /** A theme for dark backgrounds. */
        val Dark = SumiTheme(
            textStyle = body,
            codeTextStyle = code,
            textColor = Color(0xFFE6E1E5),
            secondaryTextColor = Color(0xFFA8A8AD),
            linkColor = Color(0xFF8AB4F8),
            codeBackgroundColor = Color(0x1FFFFFFF),
            quoteBarColor = Color(0x4DFFFFFF),
            ruleColor = Color(0x29FFFFFF),
        )
    }
}

/** [SumiTheme.Dark] when the system is in dark mode, otherwise [SumiTheme.Light]. */
@Composable
fun defaultSumiTheme(): SumiTheme = if (isSystemInDarkTheme()) SumiTheme.Dark else SumiTheme.Light
