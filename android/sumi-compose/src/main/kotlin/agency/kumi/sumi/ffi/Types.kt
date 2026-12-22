// The public types of the Kotlin bindings. They keep the names, packages and
// fields of the UniFFI-generated types they replace, so that code written
// against those still compiles. Values are decoded from the flat format by
// FlatDecoder.kt; keep both in step with crates/sumi-ffi/src/lib.rs.
package agency.kumi.sumi.ffi

/**
 * A parsed Markdown document.
 */
data class Document(
    /** All blocks in document order, containers before their children. */
    var blocks: List<Block>,
    /** The heading outline. */
    var toc: List<TocEntry>,
) {
    companion object
}

/**
 * One block of a document.
 */
data class Block(
    /** Stable id: `(start_offset << 8) | depth`. */
    var id: ULong,
    /** Nesting depth; top-level blocks have depth 0. */
    var depth: UByte,
    /** The enclosing container's id. */
    var parentId: ULong?,
    /** What kind of block this is. */
    var kind: BlockKind,
    /** Inline content (empty for containers, breaks and tables). */
    var text: StyledText,
    /**
     * The syntax tokens of a code block's text, when parsed with
     * [ParseOptions.highlightCode]; empty for unknown languages. `null` for
     * other blocks, or when highlighting is off.
     */
    var codeTokens: List<CodeToken>? = null,
) {
    companion object
}

/**
 * The kind of a block.
 */
sealed class BlockKind {
    /** A paragraph. */
    data object Paragraph : BlockKind()

    /** A heading of level 1 to 6. */
    data class Heading(val level: UByte) : BlockKind() {
        companion object
    }

    /** A block quote container. */
    data object BlockQuote : BlockKind()

    /**
     * A list container. Named `ListBlock` rather than `List` so that it does
     * not shadow `kotlin.collections.List`.
     */
    data class ListBlock(val ordered: Boolean, val start: ULong, val tight: Boolean) : BlockKind() {
        companion object
    }

    /** A list item container; [task] is set for task list items. */
    data class ListItem(val task: Boolean?) : BlockKind() {
        companion object
    }

    /** A code block; `text.raw` holds the code. */
    data class CodeBlock(val language: String?, val fenced: Boolean) : BlockKind() {
        companion object
    }

    /** A raw HTML block; `text.raw` holds the HTML. */
    data object HtmlBlock : BlockKind()

    /** A thematic break. */
    data object ThematicBreak : BlockKind()

    /**
     * A formula on a line of its own; `text.raw` holds the LaTeX source. Lay
     * it out with [mathLayout] in display style.
     */
    data object Math : BlockKind()

    /**
     * A Mermaid diagram; `text.raw` holds its source. Lay it out with
     * [diagramLayout].
     */
    data object Diagram : BlockKind()

    /** A GFM table. */
    data class Table(
        val alignments: List<Alignment>,
        val header: List<StyledText>,
        val rows: List<TableRow>,
    ) : BlockKind() {
        companion object
    }

    companion object
}

/**
 * Column alignment of a table.
 */
enum class Alignment {
    NONE,
    LEFT,
    CENTER,
    RIGHT;

    companion object
}

/**
 * A table body row.
 */
data class TableRow(
    var cells: List<StyledText>,
) {
    companion object
}

/**
 * Plain text with styled ranges in UTF-16 code units.
 */
data class StyledText(
    var raw: String,
    var spans: List<TextSpan>,
) {
    companion object
}

/**
 * A styled range, in UTF-16 code units.
 */
data class TextSpan(
    var utf16Start: UInt,
    var utf16End: UInt,
    var style: SpanStyle,
) {
    companion object
}

/**
 * Semantic inline style.
 */
sealed class SpanStyle {
    data object Emphasis : SpanStyle()

    data object Strong : SpanStyle()

    data object Strikethrough : SpanStyle()

    data object Code : SpanStyle()

    data class Link(val url: String, val title: String) : SpanStyle() {
        companion object
    }

    data class Image(val url: String, val title: String) : SpanStyle() {
        companion object
    }

    data object Html : SpanStyle()

    /**
     * A formula within the text. The range covers one U+FFFC character that
     * stands for it; lay it out with [mathLayout].
     */
    data class Math(val latex: String, val display: Boolean) : SpanStyle() {
        companion object
    }

    companion object
}

/**
 * One entry of the heading outline.
 */
data class TocEntry(
    var level: UByte,
    var text: String,
    var blockId: ULong,
) {
    companion object
}

/**
 * How a soft line break appears in the plain text.
 */
enum class SoftBreak {
    /** As a space, like a web browser. */
    SPACE,

    /** As a newline. */
    NEWLINE;

    companion object
}

/**
 * Parsing options.
 */
data class ParseOptions(
    var softBreak: SoftBreak,
    /**
     * Streaming only: render unclosed inline markers in the block being
     * written as if they were closed. Frozen blocks are not affected.
     */
    var optimisticInline: Boolean = false,
    /**
     * Fill in [Block.codeTokens] for code blocks. While streaming, the tokens
     * of an open code block are updated incrementally and sent in
     * [TextEdit.tokens].
     */
    var highlightCode: Boolean = false,
    /**
     * Recognize LaTeX math: `$...$`, `$$...$$` and `math` code blocks. Off by
     * default, so that dollar signs stay text.
     */
    var math: Boolean = false,
    /**
     * Turn `mermaid` code blocks into [BlockKind.Diagram] blocks. While
     * streaming, a block stays a code block until its fence is closed.
     */
    var diagrams: Boolean = false,
) {
    companion object
}

/**
 * An incremental update from [StreamParser].
 *
 * Apply with: keep the first [unchangedPrefixLen] blocks, apply [textEdit]
 * to the last kept block, append [tail], then replace the blocks listed in
 * [revised] by id.
 */
data class StreamPatch(
    var seq: ULong,
    var unchangedPrefixLen: UInt,
    /**
     * A change at the end of the last kept block's text. While a block is
     * being written, such as an open code block, only its new text crosses
     * the boundary instead of the whole block.
     */
    var textEdit: TextEdit?,
    var tail: List<Block>,
    var frozenLen: UInt,
    var revised: List<Block>,
) {
    companion object
}

/**
 * A change at the end of a block's text. The block's id, depth, parent and
 * kind stay the same.
 *
 * To apply: remove the last [removeUtf16] UTF-16 code units of `text.raw`,
 * append [insert], set `text.spans` to [spans], and apply [tokens] to
 * `codeTokens`.
 */
data class TextEdit(
    /** The id of the edited block, the last block the patch keeps. */
    var blockId: ULong,
    /** UTF-16 code units removed from the end of the text, usually 0. */
    var removeUtf16: UInt,
    /** Text appended after the removal. */
    var insert: String,
    /** All spans of the new text. Empty for code blocks. */
    var spans: List<TextSpan>,
    /** New syntax tokens of a highlighted code block. */
    var tokens: TokenEdit?,
) {
    companion object
}

/**
 * New syntax tokens for the end of a code block: drop the tokens that start
 * at or after [fromUtf16] and append [tokens]. No token spans [fromUtf16], so
 * the tokens before it stay valid.
 */
data class TokenEdit(
    var fromUtf16: UInt,
    var tokens: List<CodeToken>,
) {
    companion object
}

/**
 * What a code token is. Code between tokens is plain text.
 */
enum class CodeTokenKind {
    /** A reserved word, such as `fn`, `if` or `return`. */
    KEYWORD,

    /** A type name. */
    TYPE,

    /** A built-in constant, such as `true` or `nil`. */
    CONSTANT,

    /** A string or character literal. */
    STRING,

    /** A number literal. */
    NUMBER,

    /** A comment. */
    COMMENT,

    /** The name of a called or declared function, or a macro. */
    FUNCTION,

    /** An attribute, annotation, decorator or preprocessor directive. */
    ATTRIBUTE,

    /** A variable reference in shell code, such as `$HOME`. */
    VARIABLE,

    /** A key in a data format, such as a JSON object key. */
    PROPERTY;

    companion object
}

/**
 * One token of highlighted code, with UTF-16 offsets into the code.
 */
data class CodeToken(
    var kind: CodeTokenKind,
    var utf16Start: UInt,
    var utf16End: UInt,
) {
    companion object
}

/**
 * Errors from [StreamParser].
 */
sealed class SumiException : Exception() {
    /** The stream was already finished. */
    class AlreadyFinished : SumiException() {
        override val message: String
            get() = "the stream has already been finished"
    }

    companion object
}

/**
 * An unexpected failure inside the native library, such as a panic. It
 * indicates a bug in sumi.
 */
class InternalException(message: String) : Exception(message)

/**
 * A laid out formula, from [mathLayout].
 *
 * Coordinates are in em, the font size of the surrounding text: multiply by
 * the font size to draw. The origin is the top left corner and y grows
 * downwards; the baseline is at `y = height`.
 */
data class MathLayout(
    /** Width of the formula. */
    val width: Float,
    /** Height above the baseline. */
    val height: Float,
    /** Depth below the baseline. */
    val depth: Float,
    /** What to draw, in order. */
    val items: List<MathItem>,
) {
    companion object {
        /** The width, in em, of the line that strokes an unfilled path. */
        const val STROKE_WIDTH: Float = 0.04f
    }
}

/**
 * One drawing command of a [MathLayout]. `color` is `null` for the color of
 * the surrounding text, or an explicit color as `0xRRGGBBAA`.
 */
sealed class MathItem {
    /** A character of a math font, with its baseline origin at ([x], [y]) and a font size of [size] em. */
    data class Glyph(
        val x: Float,
        val y: Float,
        val size: Float,
        val font: MathFont,
        val char: UInt,
        val color: UInt?,
    ) : MathItem()

    /** A horizontal rule centered on [y]. */
    data class Line(
        val x: Float,
        val y: Float,
        val width: Float,
        val thickness: Float,
        val dashed: Boolean,
        val color: UInt?,
    ) : MathItem()

    /** A filled rectangle; ([x], [y]) is its top left corner. */
    data class Rect(val x: Float, val y: Float, val width: Float, val height: Float, val color: UInt?) : MathItem()

    /**
     * A path with its [commands] relative to ([x], [y]). Fill each subpath on
     * its own when [fill] is set; otherwise stroke it with a line of
     * [MathLayout.STROKE_WIDTH] em.
     */
    data class Path(
        val x: Float,
        val y: Float,
        val fill: Boolean,
        val commands: List<MathPathCommand>,
        val color: UInt?,
    ) : MathItem()
}

/** A command of a [MathItem.Path]. */
sealed class MathPathCommand {
    data class MoveTo(val x: Float, val y: Float) : MathPathCommand()

    data class LineTo(val x: Float, val y: Float) : MathPathCommand()

    data class CubicTo(
        val x1: Float,
        val y1: Float,
        val x2: Float,
        val y2: Float,
        val x: Float,
        val y: Float,
    ) : MathPathCommand()

    data class QuadTo(val x1: Float, val y1: Float, val x: Float, val y: Float) : MathPathCommand()

    data object Close : MathPathCommand()
}

/**
 * The fonts of formulas: KaTeX's, whose files are `KaTeX_<katexName>.ttf`,
 * and [SYSTEM], the platform's font for characters that KaTeX's fonts lack.
 */
enum class MathFont(val katexName: String?) {
    AMS_REGULAR("AMS-Regular"),
    CALIGRAPHIC_REGULAR("Caligraphic-Regular"),
    FRAKTUR_REGULAR("Fraktur-Regular"),
    FRAKTUR_BOLD("Fraktur-Bold"),
    MAIN_BOLD("Main-Bold"),
    MAIN_BOLD_ITALIC("Main-BoldItalic"),
    MAIN_ITALIC("Main-Italic"),
    MAIN_REGULAR("Main-Regular"),
    MATH_BOLD_ITALIC("Math-BoldItalic"),
    MATH_ITALIC("Math-Italic"),
    SANS_SERIF_BOLD("SansSerif-Bold"),
    SANS_SERIF_ITALIC("SansSerif-Italic"),
    SANS_SERIF_REGULAR("SansSerif-Regular"),
    SCRIPT_REGULAR("Script-Regular"),
    SIZE1_REGULAR("Size1-Regular"),
    SIZE2_REGULAR("Size2-Regular"),
    SIZE3_REGULAR("Size3-Regular"),
    SIZE4_REGULAR("Size4-Regular"),
    TYPEWRITER_REGULAR("Typewriter-Regular"),
    SYSTEM(null),
}

/** A formula that could not be laid out, from [mathLayout]. */
class MathException(message: String) : Exception(message)

/**
 * A laid out Mermaid diagram, from [diagramLayout].
 *
 * Coordinates suit text of a font size of [FONT_SIZE]; scale them to fit.
 * The origin is the top left corner and y grows downwards. Colors are
 * `0xRRGGBBAA`.
 */
data class DiagramLayout(
    /** What kind of diagram this is, in English, such as `Flowchart`. */
    val kind: String,
    /** A description for screen readers: the kind and the title or the labels. */
    val label: String,
    val width: Float,
    val height: Float,
    /** The color behind the diagram. */
    val background: UInt,
    /** What to draw, in order. */
    val items: List<DiagramItem>,
) {
    companion object {
        /** The font size of most labels. */
        const val FONT_SIZE: Float = 14f
    }
}

/** One drawing command of a [DiagramLayout]. */
sealed class DiagramItem {
    /**
     * A path, whose [commands] have absolute coordinates. Fill all of it at
     * once (nonzero winding) when [fill] is set, then stroke it when
     * [stroke] is.
     */
    data class Path(
        val commands: List<MathPathCommand>,
        val fill: UInt?,
        val stroke: DiagramStroke?,
    ) : DiagramItem()

    /** One line of text, with its baseline at [y]. */
    data class Text(
        val x: Float,
        val y: Float,
        /** The font size. */
        val size: Float,
        /** Which point of the line is at [x]. */
        val anchor: TextAnchor,
        /** A rotation around ([x], [y]) in degrees, clockwise. */
        val angle: Float,
        val color: UInt,
        /** Make a line wider than this narrower, so that it stays in its box. */
        val maxWidth: Float?,
        val runs: List<DiagramTextRun>,
    ) : DiagramItem() {
        /** The text of all runs. */
        val text: String get() = runs.joinToString("") { it.text }
    }
}

/** Which point of a line of text its position is. */
enum class TextAnchor { START, MIDDLE, END }

/** A part of a line of text in one style. */
data class DiagramTextRun(val text: String, val bold: Boolean, val italic: Boolean, val underline: Boolean)

/** How to stroke a [DiagramItem.Path]. */
data class DiagramStroke(
    val color: UInt,
    val width: Float,
    /** Lengths of dashes and gaps; empty for a solid line. */
    val dash: List<Float>,
    /** Round caps and joins rather than butt and miter ones. */
    val round: Boolean,
)

/**
 * The colors a diagram is drawn in, as `0xRRGGBBAA`. A light [text] color
 * gives it a dark look.
 */
data class DiagramPalette(
    val text: UInt,
    /** Less important text, such as the labels of lines. */
    val secondaryText: UInt,
    val background: UInt,
    /** Borders and highlights, such as the color of links. */
    val accent: UInt,
    /** Thin lines, such as the color of rules. */
    val line: UInt,
)

/** A diagram that could not be laid out, from [diagramLayout]. */
class DiagramException(message: String) : Exception(message)
