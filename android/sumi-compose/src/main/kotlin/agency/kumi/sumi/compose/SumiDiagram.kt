package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.DiagramException
import agency.kumi.sumi.ffi.DiagramItem
import agency.kumi.sumi.ffi.DiagramLayout
import agency.kumi.sumi.ffi.DiagramPalette
import agency.kumi.sumi.ffi.DiagramStroke
import agency.kumi.sumi.ffi.MathPathCommand
import agency.kumi.sumi.ffi.TextAnchor
import agency.kumi.sumi.ffi.diagramLayout
import android.graphics.Canvas as AndroidCanvas
import android.graphics.DashPathEffect
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Typeface
import android.util.LruCache
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.isSpecified
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withContext

/**
 * Draws Mermaid diagrams, laid out by the Rust core ([diagramLayout]), on an
 * Android [AndroidCanvas]. There is no WebView.
 */
internal object SumiDiagram {
    private data class Key(val source: String, val palette: DiagramPalette)

    private val layouts = LruCache<Key, Result<DiagramLayout>>(24)

    /** The layout of a diagram if it is in the cache, which every document shares. */
    fun cached(source: String, palette: DiagramPalette): Result<DiagramLayout>? = layouts.get(Key(source, palette))

    /** The layout of a diagram. Takes a while for one with hundreds of nodes. */
    fun layout(source: String, palette: DiagramPalette): Result<DiagramLayout> {
        cached(source, palette)?.let { return it }
        val result = try {
            Result.success(diagramLayout(source, palette))
        } catch (e: DiagramException) {
            Result.failure(e)
        }
        layouts.put(Key(source, palette), result)
        return result
    }

    private val labels = LruCache<String, Labels>(64)

    private class Labels(val texts: List<String>?)

    /** See [sumiDiagramLabels]. */
    fun labels(source: String): List<String>? {
        labels.get(source)?.let { return it.texts }
        // They do not depend on the colors.
        val layout = try {
            diagramLayout(source, labelPalette)
        } catch (e: DiagramException) {
            null
        }
        val texts = layout?.items?.mapNotNull { (it as? DiagramItem.Text)?.text }
        labels.put(source, Labels(texts))
        return texts
    }

    private val labelPalette = palette(SumiTheme.Light)

    /** The colors of diagrams in [theme]. The box behind them is that of code blocks. */
    fun palette(theme: SumiTheme): DiagramPalette = DiagramPalette(
        text = rgba(theme.textColor),
        secondaryText = rgba(theme.secondaryTextColor),
        background = rgba(theme.codeBackgroundColor),
        accent = rgba(theme.linkColor),
        line = rgba(theme.ruleColor),
    )

    private fun rgba(color: Color): UInt = color.toArgb().toUInt().let { (it shl 8) or (it shr 24) }

    /** An `0xRRGGBBAA` color as an Android `0xAARRGGBB` one. */
    fun argb(rgba: UInt): Int = ((rgba shl 24) or (rgba shr 8)).toInt()

    /** Draws [layout] with its top left corner at the origin, [scale] pixels to its unit. */
    fun draw(canvas: AndroidCanvas, layout: DiagramLayout, scale: Float, find: RowFind? = null, theme: SumiTheme? = null) {
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        var label = 0
        canvas.save()
        canvas.scale(scale, scale)
        for (item in layout.items) {
            when (item) {
                is DiagramItem.Path -> {
                    val path = path(item.commands)
                    item.fill?.let {
                        paint.style = Paint.Style.FILL
                        paint.color = argb(it)
                        canvas.drawPath(path, paint)
                    }
                    item.stroke?.let {
                        paint.setStroke(it)
                        canvas.drawPath(path, paint)
                        paint.pathEffect = null
                    }
                }
                is DiagramItem.Text -> {
                    val line = DiagramLine(item)
                    canvas.save()
                    canvas.concat(line.matrix)
                    line.draw(canvas, null)
                    if (find != null && theme != null) {
                        for (match in find.matchesIn(label)) {
                            val color = if (match == find.current) theme.findCurrentMatchColor else theme.findMatchColor
                            val rect = line.rect(match.start, match.end)
                            paint.style = Paint.Style.FILL
                            paint.color = color.toArgb()
                            canvas.drawRect(rect, paint)
                            // The text again, over the highlight.
                            canvas.save()
                            canvas.clipRect(rect)
                            line.draw(canvas, theme.findMatchTextColor.toArgb())
                            canvas.restore()
                        }
                    }
                    canvas.restore()
                    label++
                }
            }
        }
        canvas.restore()
    }

    private fun Paint.setStroke(stroke: DiagramStroke) {
        style = Paint.Style.STROKE
        color = argb(stroke.color)
        strokeWidth = stroke.width
        strokeCap = if (stroke.round) Paint.Cap.ROUND else Paint.Cap.BUTT
        strokeJoin = if (stroke.round) Paint.Join.ROUND else Paint.Join.MITER
        // An odd number of lengths repeats to an even one, as in SVG.
        val dash = if (stroke.dash.size % 2 == 0) stroke.dash else stroke.dash + stroke.dash
        pathEffect = if (dash.sum() > 0f) DashPathEffect(dash.toFloatArray(), 0f) else null
    }

    private fun path(commands: List<MathPathCommand>): Path {
        val path = Path()
        for (command in commands) {
            when (command) {
                is MathPathCommand.MoveTo -> path.moveTo(command.x, command.y)
                is MathPathCommand.LineTo -> path.lineTo(command.x, command.y)
                is MathPathCommand.CubicTo ->
                    path.cubicTo(command.x1, command.y1, command.x2, command.y2, command.x, command.y)
                is MathPathCommand.QuadTo -> path.quadTo(command.x1, command.y1, command.x, command.y)
                MathPathCommand.Close -> path.close()
            }
        }
        return path
    }

    /** The place of a find match in the diagram, or `null` when there is no such label. */
    fun bounds(layout: DiagramLayout, match: SumiMatch): RectF? {
        val text = layout.items.asSequence().filterIsInstance<DiagramItem.Text>().elementAtOrNull(match.cell) ?: return null
        val line = DiagramLine(text)
        return RectF(line.rect(match.start, match.end)).also { line.matrix.mapRect(it) }
    }
}

/**
 * The text of each label of the Mermaid diagram [source], in the order they
 * are drawn, or `null` when it cannot be laid out and shows as code. For
 * searching documents; call it off the main thread.
 */
fun sumiDiagramLabels(source: String): List<String>? = SumiDiagram.labels(source)

/** One line of text of a diagram, measured. */
private class DiagramLine(private val text: DiagramItem.Text) {
    private class Run(val text: String, val paint: Paint, val x: Float)

    private val runs: List<Run>
    private val start: Float

    /** From the line's own coordinates, with its position at the origin, to the diagram's. */
    val matrix = Matrix()

    init {
        var width = 0f
        runs = text.runs.map { run ->
            val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG)
            paint.textSize = text.size
            paint.color = SumiDiagram.argb(text.color)
            paint.isUnderlineText = run.underline
            paint.typeface = when {
                run.bold && run.italic -> Typeface.create(Typeface.DEFAULT, Typeface.BOLD_ITALIC)
                run.bold -> Typeface.DEFAULT_BOLD
                run.italic -> Typeface.create(Typeface.DEFAULT, Typeface.ITALIC)
                else -> Typeface.DEFAULT
            }
            Run(run.text, paint, width).also { width += paint.measureText(run.text) }
        }
        start = when (text.anchor) {
            TextAnchor.START -> 0f
            TextAnchor.MIDDLE -> -width / 2
            TextAnchor.END -> -width
        }
        val room = text.maxWidth
        val squeeze = if (room != null && room > 0f && width > room) room / width else 1f
        matrix.setTranslate(text.x, text.y)
        matrix.preRotate(text.angle)
        matrix.preScale(squeeze, 1f)
    }

    fun draw(canvas: AndroidCanvas, color: Int?) {
        for (run in runs) {
            val own = run.paint.color
            if (color != null) run.paint.color = color
            canvas.drawText(run.text, start + run.x, 0f, run.paint)
            run.paint.color = own
        }
    }

    /** Where the characters from [from] to [to] are, in the line's own coordinates. */
    fun rect(from: Int, to: Int): RectF = RectF(xAt(from), -text.size, xAt(to), text.size * 0.3f)

    private fun xAt(offset: Int): Float {
        var before = 0
        var end = start
        for (run in runs) {
            val inRun = offset - before
            if (inRun <= run.text.length) {
                return start + run.x + run.paint.measureText(run.text, 0, inRun.coerceAtLeast(0))
            }
            before += run.text.length
            end = start + run.x + run.paint.measureText(run.text)
        }
        return end
    }
}

/** Sources up to this long are laid out while composing; longer ones in the background. */
private const val IMMEDIATE_SOURCE = 1000

/** A diagram wider than the screen shrinks to fit, but not below this; then it scrolls. */
private const val SMALLEST_FIT = 0.55f

/** Compose cannot lay out a node that is much larger than this in both directions. */
private const val LARGEST_SIDE = 30_000f

/**
 * A Mermaid diagram in a box like that of a code block: centered, shrunk a
 * little to fit the width, and scrolling sideways when that is not enough.
 * A long press copies its source. [fallback] shows the source when it cannot
 * be laid out.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun DiagramBlock(
    source: String,
    theme: SumiTheme,
    find: RowFind?,
    onCopy: () -> Unit,
    fallback: @Composable () -> Unit,
) {
    val palette = remember(theme) { SumiDiagram.palette(theme) }
    val ready = remember(source, palette) {
        SumiDiagram.cached(source, palette)
            ?: if (source.length <= IMMEDIATE_SOURCE) SumiDiagram.layout(source, palette) else null
    }
    val late by produceState<Triple<String, DiagramPalette, Result<DiagramLayout>>?>(null, source, palette) {
        if (ready == null) {
            value = Triple(source, palette, withContext(Dispatchers.Default) { SumiDiagram.layout(source, palette) })
        }
    }
    val result = ready ?: late?.takeIf { it.first == source && it.second == palette }?.third
    val shape = RoundedCornerShape(theme.codeCornerRadius)
    if (result == null) {
        Box(Modifier.fillMaxWidth().height(160.dp).clip(shape).background(theme.codeBackgroundColor))
        return
    }
    val layout = result.getOrNull()
    if (layout == null) {
        fallback()
        return
    }

    val density = LocalDensity.current
    val requester = remember { BringIntoViewRequester() }
    var placed by remember { mutableStateOf(false) }
    BoxWithConstraints(
        Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(Color(SumiDiagram.argb(layout.background)))
            .testTag("sumi-diagram-box"),
        contentAlignment = Alignment.Center,
    ) {
        val fontSize = if (theme.textStyle.fontSize.isSpecified) theme.textStyle.fontSize else 16.sp
        val natural = with(density) { fontSize.toPx() } / 16f
        val available = with(density) { (maxWidth - theme.codePadding * 2).toPx() }
        val fit = if (available > 0f) (available / (layout.width * natural)).coerceIn(SMALLEST_FIT, 1f) else 1f
        val scale = minOf(natural * fit, LARGEST_SIDE / maxOf(layout.width, layout.height, 1f))

        val reveal = find?.reveal
        LaunchedEffect(reveal?.id, reveal?.match, layout, scale) {
            if (reveal == null || !reveal.pending) return@LaunchedEffect
            snapshotFlow { placed }.first { it }
            reveal.tracker.handled = reveal.id
            val box = SumiDiagram.bounds(layout, reveal.match) ?: return@LaunchedEffect
            val margin = with(density) { revealMargin.toPx() }
            requester.bringIntoView(
                Rect(
                    left = box.left * scale - margin,
                    top = box.top * scale - margin - with(density) { reveal.top.toPx() },
                    right = box.right * scale + margin,
                    bottom = box.bottom * scale + margin + with(density) { reveal.bottom.toPx() },
                ),
            )
        }
        Box(
            Modifier
                .horizontalScroll(rememberScrollState())
                .pointerInput(onCopy) { detectTapGestures(onLongPress = { onCopy() }) }
                .testTag("sumi-diagram-scroll"),
        ) {
            Canvas(
                Modifier
                    .padding(theme.codePadding)
                    .bringIntoViewRequester(requester)
                    .onSizeChanged { placed = true }
                    .size(
                        with(density) { (layout.width * scale).toDp() },
                        with(density) { (layout.height * scale).toDp() },
                    )
                    .semantics {
                        contentDescription = layout.label
                        role = Role.Image
                        customActions = listOf(CustomAccessibilityAction("Copy source") { onCopy(); true })
                    }
                    .testTag("sumi-diagram"),
            ) {
                drawIntoCanvas { SumiDiagram.draw(it.nativeCanvas, layout, scale, find, theme) }
            }
        }
    }
}
