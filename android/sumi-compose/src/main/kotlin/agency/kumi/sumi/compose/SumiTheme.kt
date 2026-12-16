package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.CodeTokenKind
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
    /** Colors of syntax highlighting in code blocks, or `null` for plain code. */
    val syntaxColors: SumiSyntaxColors? = SumiSyntaxColors.Light,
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
            syntaxColors = SumiSyntaxColors.Dark,
        )
    }
}

/** [SumiTheme.Dark] when the system is in dark mode, otherwise [SumiTheme.Light]. */
@Composable
fun defaultSumiTheme(): SumiTheme = if (isSystemInDarkTheme()) SumiTheme.Dark else SumiTheme.Light

/**
 * Colors of the token kinds of highlighted code. A kind whose color is
 * [Color.Unspecified] is drawn in the code block's text color.
 */
@Immutable
data class SumiSyntaxColors(
    val keyword: Color = Color.Unspecified,
    val type: Color = Color.Unspecified,
    val constant: Color = Color.Unspecified,
    val string: Color = Color.Unspecified,
    val number: Color = Color.Unspecified,
    val comment: Color = Color.Unspecified,
    val function: Color = Color.Unspecified,
    val attribute: Color = Color.Unspecified,
    val variable: Color = Color.Unspecified,
    val property: Color = Color.Unspecified,
) {
    /** The color of a token kind. */
    fun color(kind: CodeTokenKind): Color = when (kind) {
        CodeTokenKind.KEYWORD -> keyword
        CodeTokenKind.TYPE -> type
        CodeTokenKind.CONSTANT -> constant
        CodeTokenKind.STRING -> string
        CodeTokenKind.NUMBER -> number
        CodeTokenKind.COMMENT -> comment
        CodeTokenKind.FUNCTION -> function
        CodeTokenKind.ATTRIBUTE -> attribute
        CodeTokenKind.VARIABLE -> variable
        CodeTokenKind.PROPERTY -> property
    }

    companion object {
        /** Colors for light backgrounds. */
        val Light = SumiSyntaxColors(
            keyword = Color(0xFFAD3DA4),
            type = Color(0xFF703DAA),
            constant = Color(0xFF3E2FB0),
            string = Color(0xFFC41A16),
            number = Color(0xFF1C00CF),
            comment = Color(0xFF6E7781),
            function = Color(0xFF326D74),
            attribute = Color(0xFF8A4C08),
            variable = Color(0xFF2E7D32),
            property = Color(0xFF326D74),
        )

        /** Colors for dark backgrounds. */
        val Dark = SumiSyntaxColors(
            keyword = Color(0xFFFF7AB2),
            type = Color(0xFFDABAFF),
            constant = Color(0xFFB281EB),
            string = Color(0xFFFF8170),
            number = Color(0xFFD9C97C),
            comment = Color(0xFF8B949E),
            function = Color(0xFF78C2B3),
            attribute = Color(0xFFFFA14F),
            variable = Color(0xFF8BD17C),
            property = Color(0xFF78C2B3),
        )
    }
}
