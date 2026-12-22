package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.Alignment
import agency.kumi.sumi.ffi.Block
import agency.kumi.sumi.ffi.BlockKind
import agency.kumi.sumi.ffi.CodeToken
import agency.kumi.sumi.ffi.SpanStyle
import agency.kumi.sumi.ffi.StyledText
import androidx.compose.runtime.Immutable

/** What a [SumiItem] shows. */
@Immutable
sealed interface SumiItemKind {
    /** A paragraph or an empty list item. */
    data object Paragraph : SumiItemKind

    /** A heading of level 1 to 6. */
    data class Heading(val level: Int) : SumiItemKind

    /**
     * A code block, shown in monospace with horizontal scrolling.
     *
     * @property tokens the syntax tokens of the code, when it was parsed with
     *   `highlightCode`; otherwise the code is highlighted when shown.
     */
    data class Code(val language: String?, val tokens: List<CodeToken>? = null) : SumiItemKind

    /** A raw HTML block, shown as its source. */
    data object Html : SumiItemKind

    /**
     * A GFM table with adaptive column widths.
     *
     * @property alignments one per column; there are at least as many as the widest row has cells.
     */
    data class Table(
        val alignments: List<Alignment>,
        val header: List<StyledText>,
        val rows: List<List<StyledText>>,
    ) : SumiItemKind {
        /** Number of columns. */
        val columnCount: Int get() = maxOf(alignments.size, header.size, rows.maxOfOrNull { it.size } ?: 0)
    }

    /** A thematic break. */
    data object Rule : SumiItemKind

    /**
     * A formula on a line of its own, drawn in display style; [latex] is its
     * source. Only produced when the blocks were parsed with `math`.
     */
    data class Math(val latex: String) : SumiItemKind

    /**
     * A Mermaid diagram; [source] is its text. One that cannot be laid out
     * is shown as a code block. Only produced when the blocks were parsed
     * with `diagrams`.
     */
    data class Diagram(val source: String) : SumiItemKind

    /**
     * A paragraph that holds nothing but one image, possibly inside a link.
     * Only used when the document has an image slot.
     */
    data class Image(val image: SumiImage) : SumiItemKind
}

/** An image of a document. */
@Immutable
data class SumiImage(
    /** The image source, as written in the Markdown. */
    val url: String,
    /** The alternative text. */
    val alt: String,
    /** The image title (empty when absent). */
    val title: String,
    /** The target of a link around the image, if any. */
    val link: String? = null,
)

/** A GFM task list item, as shown by the box before its first line. */
@Immutable
data class SumiTask(
    /** The id of the list item block; pass it to `setTaskChecked` to update the Markdown. */
    val itemId: ULong,
    /** The position of the item in its list, from 0. */
    val index: Int,
    /** Whether the box is checked. */
    val checked: Boolean,
)

/** The space above an item. */
enum class SumiSpacing {
    /** The first item of a document. */
    None,

    /** Between items of a tight list. */
    Tight,

    /** Between ordinary blocks. */
    Block,

    /** Above a heading. */
    Heading,
}

/**
 * One row of a rendered document.
 *
 * Container blocks (lists, list items and block quotes) do not get a row of
 * their own; they show up as indentation, markers and quote bars on the rows
 * of their children.
 */
@Immutable
data class SumiItem(
    /** The id of the block this row shows; stable across streaming updates. */
    val id: ULong,
    val kind: SumiItemKind,
    /** The row's text: the block's text, or empty for rules and empty list items. */
    val text: StyledText,
    /** List bullet, number or task box, shown before the first line. */
    val marker: String?,
    /** The task list item whose box is the marker, if any. */
    val task: SumiTask? = null,
    /** Indentation level: one per enclosing list item or block quote. */
    val indent: Int,
    /** Indentation levels at which a quote bar is drawn. */
    val quoteBars: List<Int>,
    val spacing: SumiSpacing,
)

private val emptyText = StyledText("", emptyList())

/**
 * The rows for [blocks], in document order. With [blockImages], paragraphs
 * that hold nothing but an image become [SumiItemKind.Image] rows.
 */
fun sumiItems(blocks: List<Block>, blockImages: Boolean = false): List<SumiItem> {
    val containers = HashMap<ULong, Block>()
    val ordinals = HashMap<ULong, ULong>()
    val itemCounts = HashMap<ULong, Int>()
    // Marker of a list item waiting for the item's first child, and whether
    // the item is the first of its list.
    val pendingMarkers = HashMap<ULong, PendingMarker>()
    val items = ArrayList<SumiItem>(blocks.size)

    for ((index, block) in blocks.withIndex()) {
        when (val kind = block.kind) {
            is BlockKind.ListBlock, BlockKind.BlockQuote -> {
                containers[block.id] = block
                continue
            }
            is BlockKind.ListItem -> {
                containers[block.id] = block
                val marker = listMarker(block, kind.task, containers, ordinals)
                val listId = block.parentId ?: 0u
                val count = itemCounts[listId] ?: 0
                itemCounts[listId] = count + 1
                val first = count == 0
                val task = kind.task?.let { SumiTask(block.id, count, it) }
                val hasChildren = index + 1 < blocks.size && blocks[index + 1].parentId == block.id
                if (hasChildren) {
                    pendingMarkers[block.id] = PendingMarker(marker, first, task)
                } else {
                    // An empty item still shows its marker.
                    val context = context(block.parentId, containers)
                    items.add(
                        SumiItem(
                            id = block.id,
                            kind = SumiItemKind.Paragraph,
                            text = emptyText,
                            marker = marker,
                            task = task,
                            indent = context.indent + 1,
                            quoteBars = context.quoteBars,
                            spacing = spacing(block, items.size, context.tight && !first),
                        ),
                    )
                }
                continue
            }
            else -> Unit
        }

        val context = context(block.parentId, containers)
        val pending = context.nearestItem?.let { pendingMarkers.remove(it) }
        items.add(
            SumiItem(
                id = block.id,
                kind = itemKind(block, blockImages),
                text = if (block.kind == BlockKind.ThematicBreak) emptyText else block.text,
                marker = pending?.marker,
                task = pending?.task,
                indent = context.indent,
                quoteBars = context.quoteBars,
                spacing = spacing(block, items.size, context.tight && pending?.first != true),
            ),
        )
    }
    return items
}

private class PendingMarker(val marker: String, val first: Boolean, val task: SumiTask?)

private class Context(
    val indent: Int,
    val quoteBars: List<Int>,
    val nearestItem: ULong?,
    /** Inside a tight list: no extra space between paragraphs of items. */
    val tight: Boolean,
)

private fun context(parentId: ULong?, containers: Map<ULong, Block>): Context {
    val chain = ArrayList<Block>()
    var next = parentId
    while (next != null) {
        val parent = containers[next] ?: break
        chain.add(parent)
        next = parent.parentId
    }
    var indent = 0
    val quoteBars = ArrayList<Int>()
    var tight = false
    for (container in chain.asReversed()) {
        when (val kind = container.kind) {
            BlockKind.BlockQuote -> {
                quoteBars.add(indent)
                indent += 1
            }
            is BlockKind.ListItem -> indent += 1
            is BlockKind.ListBlock -> tight = kind.tight
            else -> Unit
        }
    }
    val nearestItem = chain.firstOrNull { it.kind is BlockKind.ListItem }?.id
    return Context(indent, quoteBars, nearestItem, tight)
}

private val bullets = listOf("•", "◦", "▪")

private fun listMarker(
    item: Block,
    task: Boolean?,
    containers: Map<ULong, Block>,
    ordinals: MutableMap<ULong, ULong>,
): String {
    if (task != null) return if (task) "☑" else "☐"
    val listId = item.parentId ?: return bullets[0]
    val list = containers[listId]
    val kind = list?.kind as? BlockKind.ListBlock ?: return bullets[0]
    val n = ordinals[listId] ?: 0u
    ordinals[listId] = n + 1u
    if (kind.ordered) return "${kind.start + n}."
    // Alternate bullets by how many lists enclose this one.
    var level = 0
    var next = list.parentId
    while (next != null) {
        val parent = containers[next] ?: break
        if (parent.kind is BlockKind.ListBlock) level += 1
        next = parent.parentId
    }
    return bullets[level % bullets.size]
}

private fun spacing(block: Block, position: Int, tight: Boolean): SumiSpacing = when {
    position == 0 -> SumiSpacing.None
    block.kind is BlockKind.Heading -> SumiSpacing.Heading
    tight -> SumiSpacing.Tight
    else -> SumiSpacing.Block
}

/** The image of a paragraph that holds one image and nothing else. */
internal fun blockImage(block: Block): SumiImage? {
    if (block.kind != BlockKind.Paragraph) return null
    val length = block.text.raw.length.toUInt()
    var image: SumiImage? = null
    var link: String? = null
    for (span in block.text.spans) {
        if (span.utf16Start != 0u || span.utf16End != length) return null
        when (val style = span.style) {
            is SpanStyle.Image -> {
                if (image != null) return null
                image = SumiImage(style.url, block.text.raw, style.title)
            }
            is SpanStyle.Link -> link = style.url
            SpanStyle.Strong, SpanStyle.Emphasis -> Unit
            else -> return null
        }
    }
    return image?.copy(link = link)
}

private fun itemKind(block: Block, blockImages: Boolean): SumiItemKind = when (val kind = block.kind) {
    is BlockKind.Heading -> SumiItemKind.Heading(kind.level.toInt())
    is BlockKind.CodeBlock -> SumiItemKind.Code(kind.language, block.codeTokens)
    BlockKind.HtmlBlock -> SumiItemKind.Html
    is BlockKind.Table -> SumiItemKind.Table(kind.alignments, kind.header, kind.rows.map { it.cells })
    BlockKind.ThematicBreak -> SumiItemKind.Rule
    BlockKind.Math -> SumiItemKind.Math(block.text.raw)
    BlockKind.Diagram -> SumiItemKind.Diagram(block.text.raw)
    BlockKind.Paragraph -> blockImage(block).takeIf { blockImages }?.let(SumiItemKind::Image) ?: SumiItemKind.Paragraph
    else -> SumiItemKind.Paragraph
}

/** An image inside a line of text, and the UTF-16 range of its alternative text. */
internal class InlineImage(val start: Int, val end: Int, val image: SumiImage)

/** The images of [text] that sit inside a line, in order and without overlaps. */
internal fun inlineImages(text: StyledText): List<InlineImage> {
    val length = text.raw.length
    val found = ArrayList<InlineImage>()
    for (span in text.spans) {
        val style = span.style as? SpanStyle.Image ?: continue
        val start = minOf(span.utf16Start.toLong(), length.toLong()).toInt()
        val end = minOf(span.utf16End.toLong(), length.toLong()).toInt()
        if (end <= start) continue
        val link = text.spans.firstNotNullOfOrNull {
            val around = it.utf16Start.toLong() <= start && it.utf16End.toLong() >= end
            (it.style as? SpanStyle.Link)?.takeIf { around }
        }
        found.add(InlineImage(start, end, SumiImage(style.url, text.raw.substring(start, end), style.title, link?.url)))
    }
    found.sortBy { it.start }
    val images = ArrayList<InlineImage>(found.size)
    for (image in found) {
        if (image.start >= (images.lastOrNull()?.end ?: 0)) images.add(image)
    }
    return images
}
