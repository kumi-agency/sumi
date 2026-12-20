package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.Alignment
import agency.kumi.sumi.ffi.StyledText
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.takeOrElse
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp

/**
 * Column widths for a table whose columns have the given natural (one line)
 * and minimum (longest word) widths, in pixels.
 *
 * Columns are capped at [maxColumn]. If the capped widths fit in
 * [available] they are used as they are. Otherwise each column gives up
 * space in proportion to how much it can shrink, down to its minimum; if
 * even the minimums do not fit, the minimums are used and the table is
 * wider than [available], so it scrolls.
 */
internal fun tableColumnWidths(natural: IntArray, minimum: IntArray, available: Int, maxColumn: Int): IntArray {
    val low = IntArray(natural.size) { minOf(minimum[it], natural[it], maxColumn) }
    val high = IntArray(natural.size) { maxOf(minOf(natural[it], maxColumn), low[it]) }
    val total = high.fold(0L) { sum, w -> sum + w }
    if (total <= available) return high
    val floor = low.fold(0L) { sum, w -> sum + w }
    if (floor >= available) return low
    val excess = total - available
    val slack = total - floor
    return IntArray(natural.size) { high[it] - ((excess * (high[it] - low[it]) + slack - 1) / slack).toInt() }
}

/** Where a table's rows and columns ended up, for drawing its grid. */
private class TableGrid {
    var columnWidths by mutableStateOf(IntArray(0))
    var rowHeights by mutableStateOf(IntArray(0))
}

private fun Alignment.textAlign(): TextAlign = when (this) {
    Alignment.NONE -> TextAlign.Start
    Alignment.LEFT -> TextAlign.Left
    Alignment.CENTER -> TextAlign.Center
    Alignment.RIGHT -> TextAlign.Right
}

/**
 * A GFM table. Columns take the width their content needs when the table
 * fits; when it does not, long columns wrap, down to their longest word,
 * and past that the table scrolls horizontally.
 */
@Composable
internal fun TableBlock(kind: SumiItemKind.Table, theme: SumiTheme, onLinkTap: ((String) -> Unit)?, find: RowFind?) {
    val columns = kind.columnCount
    val plainCells: List<AnnotatedString> = remember(kind, theme, onLinkTap) {
        val empty = StyledText("", emptyList())
        (listOf(kind.header) + kind.rows).flatMapIndexed { r, row ->
            List(columns) { c ->
                val text = (row.getOrNull(c) ?: empty).toAnnotatedString(theme, theme.textStyle, onLinkTap)
                if (r == 0 && text.isNotEmpty()) {
                    AnnotatedString.Builder(text).apply {
                        addStyle(SpanStyle(fontWeight = FontWeight.Bold), 0, text.length)
                    }.toAnnotatedString()
                } else {
                    text
                }
            }
        }
    }
    // Cells are numbered row by row from the header, as find matches count them.
    val found = remember(plainCells, theme, find) {
        if (find == null) {
            plainCells
        } else {
            plainCells.mapIndexed { i, text -> text.withFindMatches(find.matchesIn(i), find.current, theme) }
        }
    }
    // Formulas in cells, drawn over their placeholder characters.
    val assets = LocalContext.current.assets
    val withMath = remember(found, kind, theme) {
        val empty = StyledText("", emptyList())
        val source = listOf(kind.header) + kind.rows
        found.mapIndexed { i, text ->
            val cell = source[i / maxOf(columns, 1)].getOrNull(i % maxOf(columns, 1)) ?: empty
            text.withInlineMath(inlineFormulas(cell), theme, assets, theme.textColor)
        }
    }
    val cells = withMath.map { it.first }
    val reveal = find?.reveal
    val revealer = rememberMatchRevealer(reveal)
    val grid = remember { TableGrid() }
    val border = theme.tableBorderColor.takeOrElse { theme.ruleColor }
    val headerBackground = theme.tableHeaderBackgroundColor.takeOrElse { theme.codeBackgroundColor }

    BoxWithConstraints(Modifier.fillMaxWidth().testTag("sumi-table")) {
        val available = if (constraints.hasBoundedWidth) constraints.maxWidth else Int.MAX_VALUE
        Layout(
            modifier = Modifier
                .horizontalScroll(rememberScrollState())
                .testTag("sumi-table-cells")
                .drawBehind {
                    val widths = grid.columnWidths
                    val heights = grid.rowHeights
                    if (widths.isEmpty() || heights.isEmpty()) return@drawBehind
                    val width = widths.sum().toFloat()
                    val height = heights.sum().toFloat()
                    drawRect(headerBackground, Offset.Zero, Size(width, heights[0].toFloat()))
                    val line = 1.dp.toPx().coerceAtLeast(1f)
                    var y = 0f
                    for (h in intArrayOf(0) + heights) {
                        y += h
                        val at = y.coerceAtMost(height - line / 2).coerceAtLeast(line / 2)
                        drawLine(border, Offset(0f, at), Offset(width, at), strokeWidth = line)
                    }
                    var x = 0f
                    for (w in intArrayOf(0) + widths) {
                        x += w
                        val at = x.coerceAtMost(width - line / 2).coerceAtLeast(line / 2)
                        drawLine(border, Offset(at, 0f), Offset(at, height), strokeWidth = line)
                    }
                },
            content = {
                for ((i, text) in cells.withIndex()) {
                    val mathContent = withMath[i].second
                    val column = i % columns
                    val revealHere = revealer?.takeIf { reveal?.match?.cell == i }
                    BasicText(
                        text = text,
                        style = theme.textStyle.copy(
                            color = theme.textColor,
                            textAlign = kind.alignments.getOrElse(column) { Alignment.NONE }.textAlign(),
                        ),
                        modifier = Modifier
                            .padding(
                                horizontal = theme.tableCellPaddingHorizontal,
                                vertical = theme.tableCellPaddingVertical,
                            )
                            .then(revealHere?.modifier ?: Modifier),
                        onTextLayout = revealHere?.onTextLayout,
                        inlineContent = mathContent,
                    )
                }
            },
        ) { measurables, _ ->
            val natural = IntArray(columns)
            val minimum = IntArray(columns)
            measurables.forEachIndexed { i, cell ->
                val c = i % columns
                natural[c] = maxOf(natural[c], cell.maxIntrinsicWidth(Constraints.Infinity))
                minimum[c] = maxOf(minimum[c], cell.minIntrinsicWidth(Constraints.Infinity))
            }
            val padding = 2 * theme.tableCellPaddingHorizontal.roundToPx()
            val widths = tableColumnWidths(natural, minimum, available, theme.tableMaxColumnWidth.roundToPx() + padding)
            val placeables = measurables.mapIndexed { i, cell ->
                cell.measure(Constraints(minWidth = widths[i % columns], maxWidth = widths[i % columns]))
            }
            val rowCount = if (columns == 0) 0 else placeables.size / columns
            val heights = IntArray(rowCount) { r -> (0 until columns).maxOf { placeables[r * columns + it].height } }
            grid.columnWidths = widths
            grid.rowHeights = heights
            layout(widths.sum(), heights.sum()) {
                var y = 0
                for (r in 0 until rowCount) {
                    var x = 0
                    for (c in 0 until columns) {
                        placeables[r * columns + c].place(x, y)
                        x += widths[c]
                    }
                    y += heights[r]
                }
            }
        }
    }
}
