package agency.kumi.sumi.ffi

import java.nio.BufferUnderflowException
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Decodes responses in the flat format of crates/sumi-ffi/src/flat.rs, which
 * documents the layout. Keep the two in step; the golden files in
 * crates/sumi-ffi/tests/golden are decoded by bindings-tests/kotlin/Golden.kt.
 */
internal class FlatDecoder(private val bytes: ByteArray) {
    private val buf: ByteBuffer = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)

    /**
     * Reads the response header and throws the error it carries, if any.
     * On success the value follows.
     */
    fun begin(): FlatDecoder {
        val version = u8().toInt()
        if (version != FORMAT_VERSION) {
            throw InternalException("libsumi_ffi returned format $version, expected $FORMAT_VERSION")
        }
        when (val status = u8().toInt()) {
            STATUS_OK -> {}
            STATUS_ERROR -> throw when (val code = u8().toInt()) {
                1 -> SumiException.AlreadyFinished()
                else -> InternalException("unknown error code $code")
            }
            STATUS_PANIC -> throw InternalException(string())
            else -> throw InternalException("unknown status $status")
        }
        return this
    }

    /** Checks that the whole response was read. */
    fun <T> end(value: T): T {
        if (buf.hasRemaining()) throw InternalException("${buf.remaining()} bytes left over in a response")
        return value
    }

    private fun u8(): UByte = buf.get().toUByte()

    private fun u32(): UInt = buf.getInt().toUInt()

    private fun u64(): ULong = buf.getLong().toULong()

    private fun bool(): Boolean = when (val b = buf.get().toInt()) {
        0 -> false
        1 -> true
        else -> throw InternalException("invalid bool $b")
    }

    private fun count(): Int {
        val n = buf.getInt()
        // A count can't exceed the bytes left, since every item takes at least one.
        if (n < 0 || n > buf.remaining()) throw InternalException("invalid count $n")
        return n
    }

    fun string(): String {
        val n = count()
        val s = String(bytes, buf.position(), n, Charsets.UTF_8)
        buf.position(buf.position() + n)
        return s
    }

    private inline fun <T> optional(read: () -> T): T? = when (val tag = buf.get().toInt()) {
        0 -> null
        1 -> read()
        else -> throw InternalException("invalid option tag $tag")
    }

    private inline fun <T> list(read: () -> T): List<T> {
        val n = count()
        val items = ArrayList<T>(n)
        repeat(n) { items.add(read()) }
        return items
    }

    private fun tag(name: String, max: Int): Int {
        val tag = buf.get().toInt()
        if (tag < 0 || tag > max) throw InternalException("invalid $name tag $tag")
        return tag
    }

    fun document(): Document = Document(blocks = list { block() }, toc = list { tocEntry() })

    fun block(): Block = Block(
        id = u64(),
        depth = u8(),
        parentId = optional { u64() },
        kind = blockKind(),
        text = styledText(),
        codeTokens = optional { list { codeToken() } },
    )

    private fun blockKind(): BlockKind = when (tag("block kind", 8)) {
        0 -> BlockKind.Paragraph
        1 -> BlockKind.Heading(u8())
        2 -> BlockKind.BlockQuote
        3 -> BlockKind.ListBlock(ordered = bool(), start = u64(), tight = bool())
        4 -> BlockKind.ListItem(optional { bool() })
        5 -> BlockKind.CodeBlock(language = optional { string() }, fenced = bool())
        6 -> BlockKind.HtmlBlock
        7 -> BlockKind.ThematicBreak
        else -> BlockKind.Table(
            alignments = list { ALIGNMENTS[tag("alignment", 3)] },
            header = list { styledText() },
            rows = list { TableRow(list { styledText() }) },
        )
    }

    private fun styledText(): StyledText = StyledText(raw = string(), spans = list { textSpan() })

    private fun textSpan(): TextSpan = TextSpan(utf16Start = u32(), utf16End = u32(), style = spanStyle())

    private fun spanStyle(): SpanStyle = when (tag("span style", 6)) {
        0 -> SpanStyle.Emphasis
        1 -> SpanStyle.Strong
        2 -> SpanStyle.Strikethrough
        3 -> SpanStyle.Code
        4 -> SpanStyle.Link(url = string(), title = string())
        5 -> SpanStyle.Image(url = string(), title = string())
        else -> SpanStyle.Html
    }

    fun codeToken(): CodeToken =
        CodeToken(kind = TOKEN_KINDS[tag("token kind", TOKEN_KINDS.size - 1)], utf16Start = u32(), utf16End = u32())

    private fun tocEntry(): TocEntry = TocEntry(level = u8(), text = string(), blockId = u64())

    fun streamPatch(): StreamPatch = StreamPatch(
        seq = u64(),
        unchangedPrefixLen = u32(),
        textEdit = optional { textEdit() },
        tail = list { block() },
        frozenLen = u32(),
        revised = list { block() },
    )

    private fun textEdit(): TextEdit = TextEdit(
        blockId = u64(),
        removeUtf16 = u32(),
        insert = string(),
        spans = list { textSpan() },
        tokens = optional { TokenEdit(fromUtf16 = u32(), tokens = list { codeToken() }) },
    )

    fun codeTokens(): List<CodeToken> = list { codeToken() }

    fun strings(): List<String> = list { string() }

    fun optionalString(): String? = optional { string() }

    companion object {
        /** Must match `FORMAT_VERSION` in flat.rs. */
        const val FORMAT_VERSION = 1

        private const val STATUS_OK = 0
        private const val STATUS_ERROR = 1
        private const val STATUS_PANIC = 2

        private val ALIGNMENTS = Alignment.entries
        private val TOKEN_KINDS = CodeTokenKind.entries

        /** Decodes a response with [read], throwing the error it carries. */
        inline fun <T> decode(bytes: ByteArray?, read: FlatDecoder.() -> T): T {
            // `null` means a JNI call failed; its exception is already pending
            // and is thrown when the native method returns, before this runs.
            if (bytes == null) throw InternalException("libsumi_ffi returned no response")
            val decoder = FlatDecoder(bytes).begin()
            return try {
                decoder.end(decoder.read())
            } catch (e: BufferUnderflowException) {
                throw InternalException("truncated response from libsumi_ffi")
            }
        }
    }
}
