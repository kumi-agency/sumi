package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.StyledText
import agency.kumi.sumi.ffi.highlightCode
import androidx.compose.foundation.text.appendInlineContent
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.isUnspecified
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.LinkInteractionListener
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
 * Replaces each of [images] in [text] with inline content whose id is
 * `sumi-image-<n>`, keeping the alternative text for accessibility.
 */
internal fun AnnotatedString.withInlineImages(images: List<InlineImage>): AnnotatedString {
    if (images.isEmpty()) return this
    val source = this
    return buildAnnotatedString {
        var position = 0
        for ((n, image) in images.withIndex()) {
            append(source.subSequence(position, image.start))
            appendInlineContent(inlineImageId(n), source.text.substring(image.start, image.end))
            position = image.end
        }
        append(source.subSequence(position, source.length))
    }
}

internal fun inlineImageId(n: Int): String = "sumi-image-$n"

/**
 * [code] with its tokens colored by [colors]. Plain text when [language] is
 * unknown or [colors] is `null`.
 */
internal fun highlightedCode(code: String, language: String?, colors: SumiSyntaxColors?): AnnotatedString {
    if (colors == null || language.isNullOrBlank()) return AnnotatedString(code)
    return buildAnnotatedString {
        append(code)
        for (token in highlightCode(code, language)) {
            val color = colors.color(token.kind)
            val start = token.utf16Start.toInt()
            val end = token.utf16End.toInt()
            if (color.isUnspecified || end > code.length) continue
            addStyle(SpanStyle(color = color), start, end)
        }
    }
}
