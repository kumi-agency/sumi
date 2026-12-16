package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.StyledText
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkInteractionListener
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.isSpecified

/**
 * Converts a [StyledText] from the Rust core into an [AnnotatedString].
 *
 * Span offsets are UTF-16 code units, the same units `AnnotatedString`
 * uses, so ranges map one to one. Nested spans (for example a bold link
 * containing inline code) are combined. Links are clickable; with
 * [onLinkTap] set, a tap calls it instead of opening the URL.
 */
fun StyledText.toAnnotatedString(
    theme: SumiTheme,
    base: TextStyle = theme.textStyle,
    onLinkTap: ((String) -> Unit)? = null,
): AnnotatedString = buildAnnotatedString {
    append(raw)
    for (run in styleRuns(this@toAnnotatedString)) {
        if (run.isPlain) continue
        val decorations = buildList {
            if (run.strike) add(TextDecoration.LineThrough)
        }
        addStyle(
            SpanStyle(
                color = when {
                    run.link != null -> theme.linkColor
                    run.dim -> theme.secondaryTextColor
                    else -> Color.Unspecified
                },
                fontWeight = if (run.bold) FontWeight.Bold else null,
                fontStyle = if (run.italic) FontStyle.Italic else null,
                fontFamily = if (run.code) theme.codeTextStyle.fontFamily else null,
                fontSize = if (run.code && base.fontSize.isSpecified) {
                    base.fontSize * theme.inlineCodeScale
                } else {
                    TextUnit.Unspecified
                },
                background = if (run.code) theme.codeBackgroundColor else Color.Unspecified,
                textDecoration = if (decorations.isEmpty()) null else TextDecoration.combine(decorations),
            ),
            run.start,
            run.end,
        )
        val url = run.link ?: continue
        val listener = onLinkTap?.let { tap -> LinkInteractionListener { tap(url) } }
        addLink(LinkAnnotation.Url(url, linkInteractionListener = listener), run.start, run.end)
    }
}

/**
 * A table as aligned monospaced rows, the v0.1 table layout. Adaptive
 * columns come in v0.2.
 */
internal fun tableText(
    header: List<StyledText>,
    rows: List<List<StyledText>>,
    theme: SumiTheme,
    onLinkTap: ((String) -> Unit)?,
): AnnotatedString {
    val all = listOf(header) + rows
    val columns = all.maxOfOrNull { it.size } ?: 0
    val widths = IntArray(columns)
    for (row in all) {
        row.forEachIndexed { i, cell -> widths[i] = maxOf(widths[i], cell.raw.codePointCount(0, cell.raw.length)) }
    }
    val code = theme.codeTextStyle
    return buildAnnotatedString {
        all.forEachIndexed { r, row ->
            if (r > 0) append('\n')
            for (i in 0 until columns) {
                if (i > 0) append("  ")
                val cell = row.getOrNull(i) ?: StyledText("", emptyList())
                val start = length
                append(cell.toAnnotatedString(theme, code, onLinkTap))
                if (r == 0) addStyle(SpanStyle(fontWeight = FontWeight.Bold), start, length)
                val pad = widths[i] - cell.raw.codePointCount(0, cell.raw.length)
                if (pad > 0 && i < columns - 1) append(" ".repeat(pad))
            }
        }
    }
}
