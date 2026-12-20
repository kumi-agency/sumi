package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.SpanStyle
import agency.kumi.sumi.ffi.StyledText

/**
 * A piece of text with every span that covers it combined.
 *
 * Offsets are UTF-16 code units, which is how Kotlin strings and
 * `AnnotatedString` index text, so the core's span offsets map one to one.
 */
internal data class StyleRun(
    val start: Int,
    val end: Int,
    val bold: Boolean = false,
    val italic: Boolean = false,
    val code: Boolean = false,
    val strike: Boolean = false,
    /** Shown in the secondary color: images (as alternative text) and inline HTML. */
    val dim: Boolean = false,
    val link: String? = null,
) {
    val isPlain: Boolean get() = !bold && !italic && !code && !strike && !dim && link == null
}

/**
 * Splits [text] at every span boundary. Nested spans, such as a bold link
 * containing inline code, are combined into each piece they cover.
 */
internal fun styleRuns(text: StyledText): List<StyleRun> {
    val length = text.raw.length
    if (text.spans.isEmpty() || length == 0) return emptyList()
    fun clamp(value: UInt): Int = minOf(value.toLong(), length.toLong()).toInt()

    val cuts = sortedSetOf(0, length)
    for (span in text.spans) {
        cuts.add(clamp(span.utf16Start))
        cuts.add(clamp(span.utf16End))
    }
    val points = cuts.toList()
    val runs = ArrayList<StyleRun>(points.size)
    for (i in 0 until points.size - 1) {
        val start = points[i]
        val end = points[i + 1]
        if (end <= start) continue
        var run = StyleRun(start, end)
        for (span in text.spans) {
            if (clamp(span.utf16Start) > start || clamp(span.utf16End) < end) continue
            run = when (val style = span.style) {
                SpanStyle.Strong -> run.copy(bold = true)
                SpanStyle.Emphasis -> run.copy(italic = true)
                SpanStyle.Code -> run.copy(code = true)
                SpanStyle.Strikethrough -> run.copy(strike = true)
                is SpanStyle.Link -> run.copy(link = style.url)
                is SpanStyle.Image -> run.copy(italic = true, dim = true)
                SpanStyle.Html -> run.copy(dim = true)
                // A formula is drawn over its placeholder character.
                is SpanStyle.Math -> run
            }
        }
        runs.add(run)
    }
    return runs
}
