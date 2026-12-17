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
