package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.CodeToken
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
internal fun highlightedCode(code: String, language: String?, colors: SumiSyntaxColors?): AnnotatedString =
    CodeHighlighter(language, colors).text(code, null)

/**
 * Colors the code of one code block. While the block streams, the colors of
 * the code that did not change are kept, so only new code is colored again.
 *
 * Not thread safe.
 */
internal class CodeHighlighter(private val language: String?, private val colors: SumiSyntaxColors?) {
    private var code = ""
    private var tokens: List<CodeToken> = emptyList()
    // The colored ranges, and the index of the token of each.
    private var ranges: List<AnnotatedString.Range<SpanStyle>> = emptyList()
    private var rangeTokens = IntArray(0)
    private val styles = HashMap<Color, SpanStyle>()

    /**
     * [code] with its [tokens] colored. Without tokens, the code is
     * highlighted from scratch.
     */
    fun text(code: String, tokens: List<CodeToken>?): AnnotatedString {
        if (colors == null || language.isNullOrBlank()) return AnnotatedString(code)
        val newTokens = tokens ?: highlightCode(code, language)
        // Tokens before the first one that changed keep their color, unless
        // they reach into the code that changed.
        val old = this.code
        val length = minOf(code.length, old.length)
        var keep = 0
        while (keep < length && code[keep] == old[keep]) keep++
        val oldTokens = this.tokens
        var same = 0
        while (same < oldTokens.size && same < newTokens.size && oldTokens[same] == newTokens[same]) same++
        var from = keep.toUInt()
        if (same < oldTokens.size) from = minOf(from, oldTokens[same].utf16Start)
        if (same < newTokens.size) from = minOf(from, newTokens[same].utf16Start)
        var first = same
        while (first > 0 && newTokens[first - 1].utf16End > from) first--

        var reused = 0
        while (reused < ranges.size && rangeTokens[reused] < first) reused++
        val newRanges = ArrayList<AnnotatedString.Range<SpanStyle>>(reused + newTokens.size - first)
        val newRangeTokens = IntArray(reused + newTokens.size - first)
        newRanges.addAll(ranges.subList(0, reused))
        rangeTokens.copyInto(newRangeTokens, endIndex = reused)
        for (index in first until newTokens.size) {
            val token = newTokens[index]
            val color = colors.color(token.kind)
            val start = token.utf16Start.toInt()
            val end = token.utf16End.toInt()
            if (color.isUnspecified || end > code.length) continue
            newRangeTokens[newRanges.size] = index
            newRanges.add(AnnotatedString.Range(styles.getOrPut(color) { SpanStyle(color = color) }, start, end))
        }
        this.code = code
        this.tokens = newTokens
        this.ranges = newRanges
        this.rangeTokens = newRangeTokens
        return AnnotatedString(code, spanStyles = newRanges)
    }
}
