package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.MathException
import agency.kumi.sumi.ffi.MathFont
import agency.kumi.sumi.ffi.MathItem
import agency.kumi.sumi.ffi.MathLayout
import agency.kumi.sumi.ffi.MathPathCommand
import agency.kumi.sumi.ffi.SpanStyle
import agency.kumi.sumi.ffi.StyledText
import agency.kumi.sumi.ffi.mathLayout
import android.content.res.AssetManager
import android.graphics.Canvas as AndroidCanvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Typeface
import android.util.LruCache
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.InlineTextContent
import androidx.compose.foundation.text.appendInlineContent
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.Placeholder
import androidx.compose.ui.text.PlaceholderVerticalAlign
import androidx.compose.ui.text.SpanStyle as TextSpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.isSpecified
import androidx.compose.ui.unit.sp

/**
 * Draws LaTeX formulas, laid out by the Rust core ([mathLayout]), with the
 * KaTeX fonts that this library ships in its assets. There is no WebView:
 * glyphs, rules and paths are drawn on an Android [AndroidCanvas].
 */
internal object SumiMath {
    /** Space around a formula, in em, so that glyphs that reach a little past their box are not cut off. */
    const val PADDING = 0.06f

    private val layouts = LruCache<String, Result<MathLayout>>(512)

    /** The layout of a formula, kept in a cache shared by every document. */
    fun layout(latex: String, display: Boolean): Result<MathLayout> {
        val key = (if (display) "D" else "T") + latex
        layouts.get(key)?.let { return it }
        val result = try {
            Result.success(mathLayout(latex, display))
        } catch (e: MathException) {
            Result.failure(e)
        }
        layouts.put(key, result)
        return result
    }

    private val typefaces = HashMap<MathFont, Typeface>()
    private val missing = HashSet<MathFont>()

    /** A KaTeX font from the assets, or `null` if it is missing. */
    fun typeface(assets: AssetManager, font: MathFont): Typeface? = synchronized(this) {
        typefaces[font]?.let { return it }
        val name = font.katexName ?: return null
        if (font in missing) return null
        val typeface = try {
            Typeface.createFromAsset(assets, "KaTeX/KaTeX_$name.ttf")
        } catch (e: RuntimeException) {
            null
        }
        if (typeface == null) missing.add(font) else typefaces[font] = typeface
        typeface
    }

    /** Whether the KaTeX fonts are there. Without them formulas show as their LaTeX source. */
    fun fontsAvailable(assets: AssetManager): Boolean = typeface(assets, MathFont.MAIN_REGULAR) != null

    /** An `0xRRGGBBAA` color as an Android `0xAARRGGBB` one. */
    private fun argb(rgba: UInt): Int = ((rgba shl 24) or (rgba shr 8)).toInt()

    /**
     * Draws [layout] with its top left corner at ([x], [y]), [fontSize]
     * pixels to the em, in [color] where the formula sets no color of its own.
     */
    fun draw(canvas: AndroidCanvas, assets: AssetManager, layout: MathLayout, x: Float, y: Float, fontSize: Float, color: Int) {
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        val minimumRule = 1f
        for (item in layout.items) {
            when (item) {
                is MathItem.Glyph -> {
                    val size = item.size * fontSize
                    if (size <= 0f || !Character.isValidCodePoint(item.char.toInt())) continue
                    val text = String(Character.toChars(item.char.toInt()))
                    paint.reset()
                    paint.isAntiAlias = true
                    paint.style = Paint.Style.FILL
                    paint.color = item.color?.let(::argb) ?: color
                    paint.textSize = size
                    val katex = typeface(assets, item.font)
                    paint.typeface = katex ?: Typeface.DEFAULT
                    // A character the KaTeX fonts lack, such as CJK in \text{}:
                    // the default font, with the system's fallbacks.
                    if (katex != null && !paint.hasGlyph(text)) paint.typeface = Typeface.DEFAULT
                    canvas.drawText(text, x + item.x * fontSize, y + item.y * fontSize, paint)
                }
                is MathItem.Line -> {
                    paint.reset()
                    paint.style = Paint.Style.FILL
                    paint.color = item.color?.let(::argb) ?: color
                    val t = maxOf(item.thickness * fontSize, minimumRule)
                    val left = x + item.x * fontSize
                    val center = y + item.y * fontSize
                    val length = item.width * fontSize
                    if (item.dashed) {
                        val dash = maxOf(t * 3, 0.15f * fontSize)
                        var offset = 0f
                        while (offset < length) {
                            canvas.drawRect(left + offset, center - t / 2, left + minOf(offset + dash, length), center + t / 2, paint)
                            offset += dash * 2
                        }
                    } else {
                        canvas.drawRect(left, center - t / 2, left + length, center + t / 2, paint)
                    }
                }
                is MathItem.Rect -> {
                    paint.reset()
                    paint.style = Paint.Style.FILL
                    paint.color = item.color?.let(::argb) ?: color
                    val left = x + item.x * fontSize
                    val top = y + item.y * fontSize
                    canvas.drawRect(
                        left,
                        top,
                        left + maxOf(item.width * fontSize, minimumRule),
                        top + item.height * fontSize,
                        paint,
                    )
                }
                is MathItem.Path -> {
                    paint.reset()
                    paint.isAntiAlias = true
                    paint.color = item.color?.let(::argb) ?: color
                    val paths = subpaths(item.commands, x + item.x * fontSize, y + item.y * fontSize, fontSize)
                    if (item.fill) {
                        // Each subpath on its own, as KaTeX's SVG paths expect.
                        paint.style = Paint.Style.FILL
                        for (path in paths) canvas.drawPath(path, paint)
                    } else {
                        paint.style = Paint.Style.STROKE
                        paint.strokeWidth = MathLayout.STROKE_WIDTH * fontSize
                        paint.strokeCap = Paint.Cap.ROUND
                        paint.strokeJoin = Paint.Join.ROUND
                        for (path in paths) canvas.drawPath(path, paint)
                    }
                }
            }
        }
    }

    private fun subpaths(commands: List<MathPathCommand>, x: Float, y: Float, scale: Float): List<Path> {
        val paths = ArrayList<Path>()
        var current: Path? = null
        fun path(startX: Float, startY: Float): Path = current ?: Path().also {
            it.moveTo(x + startX * scale, y + startY * scale)
            paths.add(it)
            current = it
        }
        for (command in commands) {
            when (command) {
                is MathPathCommand.MoveTo -> {
                    val started = Path()
                    started.moveTo(x + command.x * scale, y + command.y * scale)
                    paths.add(started)
                    current = started
                }
                is MathPathCommand.LineTo ->
                    path(command.x, command.y).lineTo(x + command.x * scale, y + command.y * scale)
                is MathPathCommand.CubicTo -> path(command.x1, command.y1).cubicTo(
                    x + command.x1 * scale,
                    y + command.y1 * scale,
                    x + command.x2 * scale,
                    y + command.y2 * scale,
                    x + command.x * scale,
                    y + command.y * scale,
                )
                is MathPathCommand.QuadTo -> path(command.x1, command.y1).quadTo(
                    x + command.x1 * scale,
                    y + command.y1 * scale,
                    x + command.x * scale,
                    y + command.y * scale,
                )
                MathPathCommand.Close -> current?.close()
            }
        }
        return paths
    }
}

/** A formula inside a line of text: the UTF-16 offset of its placeholder character. */
internal class InlineFormula(val offset: Int, val latex: String, val display: Boolean)

/** The formulas of [text], in order. */
internal fun inlineFormulas(text: StyledText): List<InlineFormula> {
    val length = text.raw.length
    return text.spans.mapNotNull { span ->
        val style = span.style as? SpanStyle.Math ?: return@mapNotNull null
        val start = span.utf16Start.toInt()
        if (start < 0 || start >= length || span.utf16End <= span.utf16Start) null else InlineFormula(start, style.latex, style.display)
    }.sortedBy { it.offset }
}

internal fun inlineMathId(n: Int): String = "sumi-math-$n"

/**
 * Replaces the placeholder character of each formula in [text] with inline
 * content whose id is `sumi-math-<n>`, or with its LaTeX source in code style
 * when it cannot be laid out. Returns the text and the inline content.
 */
internal fun AnnotatedString.withInlineMath(
    formulas: List<InlineFormula>,
    theme: SumiTheme,
    assets: AssetManager,
    color: Color,
): Pair<AnnotatedString, Map<String, InlineTextContent>> {
    if (formulas.isEmpty()) return this to emptyMap()
    val source = this
    val content = HashMap<String, InlineTextContent>()
    val fonts = SumiMath.fontsAvailable(assets)
    val text = buildAnnotatedString {
        var position = 0
        for ((n, formula) in formulas.withIndex()) {
            if (formula.offset < position || formula.offset >= source.length) continue
            append(source.subSequence(position, formula.offset))
            val layout = if (fonts) SumiMath.layout(formula.latex, formula.display).getOrNull() else null
            if (layout == null) {
                val dollars = if (formula.display) "$$" else "$"
                withStyle(TextSpanStyle(fontFamily = theme.codeTextStyle.fontFamily, color = theme.secondaryTextColor)) {
                    append(dollars + formula.latex + dollars)
                }
            } else {
                val id = inlineMathId(n)
                appendInlineContent(id, source.text.substring(formula.offset, formula.offset + 1))
                content[id] = inlineMathContent(layout, formula.latex, theme.mathScale, assets, color)
            }
            position = formula.offset + 1
        }
        append(source.subSequence(position, source.length))
    }
    return text to content
}

/**
 * A formula in a line: a placeholder as wide as the formula and as high as
 * its height above the baseline, standing on the baseline. Its depth below
 * the baseline is drawn under the placeholder, into the line's descent.
 */
private fun inlineMathContent(
    layout: MathLayout,
    latex: String,
    scale: Float,
    assets: AssetManager,
    color: Color,
): InlineTextContent {
    val width = (layout.width + 2 * SumiMath.PADDING) * scale
    val height = (layout.height + SumiMath.PADDING) * scale
    // The em follows the size of the text around the formula, so the size
    // in pixels is known only when drawing.
    return InlineTextContent(Placeholder(width.em, maxOf(height, 0.01f).em, PlaceholderVerticalAlign.AboveBaseline)) {
        Canvas(Modifier.fillMaxSize().semantics { contentDescription = latex }) {
            val emPixels = size.width / width * scale
            val pad = SumiMath.PADDING * emPixels
            drawFormula(layout, assets, emPixels, color, pad, pad)
        }
    }
}

private fun DrawScope.drawFormula(layout: MathLayout, assets: AssetManager, fontSize: Float, color: Color, x: Float, y: Float) {
    drawIntoCanvas { canvas ->
        SumiMath.draw(canvas.nativeCanvas, assets, layout, x, y, fontSize, color.toArgb())
    }
}

/**
 * A formula on a line of its own, in display style: centered, and shrunk to
 * fit the width when it is wider. Its source in code style when it cannot be
 * laid out.
 */
@Composable
internal fun MathBlock(latex: String, style: TextStyle, theme: SumiTheme) {
    val assets = LocalContext.current.assets
    val layout = remember(latex) {
        if (SumiMath.fontsAvailable(assets)) SumiMath.layout(latex, display = true).getOrNull() else null
    }
    if (layout == null) {
        BasicText(
            text = latex,
            style = theme.codeTextStyle.copy(color = theme.secondaryTextColor),
            modifier = Modifier.testTag("sumi-math-source"),
        )
        return
    }
    val density = LocalDensity.current
    val fontSize: TextUnit = if (style.fontSize.isSpecified) style.fontSize else 16.sp
    BoxWithConstraints(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
        val emPixels = with(density) { fontSize.toPx() } * theme.mathScale
        val naturalWidth = (layout.width + 2 * SumiMath.PADDING) * emPixels
        val naturalHeight = (layout.height + layout.depth + 2 * SumiMath.PADDING) * emPixels
        val available = with(density) { maxWidth.toPx() }
        val fit = if (naturalWidth > available && available > 0f) available / naturalWidth else 1f
        val color = theme.textColor
        Box(contentAlignment = Alignment.Center) {
            Canvas(
                Modifier
                    .size(with(density) { (naturalWidth * fit).toDp() }, with(density) { (naturalHeight * fit).toDp() })
                    .semantics { contentDescription = latex }
                    .testTag("sumi-math"),
            ) {
                val em = emPixels * fit
                drawFormula(layout, assets, em, color, SumiMath.PADDING * em, SumiMath.PADDING * em)
            }
        }
    }
}
