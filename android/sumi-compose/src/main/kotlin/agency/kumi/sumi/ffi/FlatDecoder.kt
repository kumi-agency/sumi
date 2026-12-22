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

    private fun f32(): Float = buf.getFloat()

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

    private fun blockKind(): BlockKind = when (tag("block kind", 10)) {
        0 -> BlockKind.Paragraph
        1 -> BlockKind.Heading(u8())
        2 -> BlockKind.BlockQuote
        3 -> BlockKind.ListBlock(ordered = bool(), start = u64(), tight = bool())
        4 -> BlockKind.ListItem(optional { bool() })
        5 -> BlockKind.CodeBlock(language = optional { string() }, fenced = bool())
        6 -> BlockKind.HtmlBlock
        7 -> BlockKind.ThematicBreak
        9 -> BlockKind.Math
        10 -> BlockKind.Diagram
        else -> BlockKind.Table(
            alignments = list { ALIGNMENTS[tag("alignment", 3)] },
            header = list { styledText() },
            rows = list { TableRow(list { styledText() }) },
        )
    }

    private fun styledText(): StyledText = StyledText(raw = string(), spans = list { textSpan() })

    private fun textSpan(): TextSpan = TextSpan(utf16Start = u32(), utf16End = u32(), style = spanStyle())

    private fun spanStyle(): SpanStyle = when (tag("span style", 7)) {
        0 -> SpanStyle.Emphasis
        1 -> SpanStyle.Strong
        2 -> SpanStyle.Strikethrough
        3 -> SpanStyle.Code
        4 -> SpanStyle.Link(url = string(), title = string())
        5 -> SpanStyle.Image(url = string(), title = string())
        6 -> SpanStyle.Html
        else -> SpanStyle.Math(latex = string(), display = bool())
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

    /** A math result: the layout, or the [MathException] it carries, thrown. */
    fun mathLayout(): MathLayout = when (tag("math result", 1)) {
        0 -> MathLayout(width = f32(), height = f32(), depth = f32(), items = list { mathItem() })
        else -> throw MathException(string())
    }

    /** A diagram result: the layout, or the [DiagramException] it carries, thrown. */
    fun diagramLayout(): DiagramLayout = when (tag("diagram result", 1)) {
        0 -> DiagramLayout(
            kind = string(),
            label = string(),
            width = f32(),
            height = f32(),
            background = u32(),
            items = list { diagramItem() },
        )
        else -> throw DiagramException(string())
    }

    private fun diagramItem(): DiagramItem = when (tag("diagram item", 1)) {
        0 -> DiagramItem.Path(
            commands = list { mathPathCommand() },
            fill = optional { u32() },
            stroke = optional {
                DiagramStroke(color = u32(), width = f32(), dash = list { f32() }, round = bool())
            },
        )
        else -> DiagramItem.Text(
            x = f32(),
            y = f32(),
            size = f32(),
            anchor = TEXT_ANCHORS[tag("text anchor", 2)],
            angle = f32(),
            color = u32(),
            maxWidth = optional { f32() },
            runs = list { DiagramTextRun(text = string(), bold = bool(), italic = bool(), underline = bool()) },
        )
    }

    private fun mathItem(): MathItem = when (tag("math item", 3)) {
        0 -> MathItem.Glyph(
            x = f32(),
            y = f32(),
            size = f32(),
            font = mathFont(),
            char = u32(),
            color = optional { u32() },
        )
        1 -> MathItem.Line(
            x = f32(),
            y = f32(),
            width = f32(),
            thickness = f32(),
            dashed = bool(),
            color = optional { u32() },
        )
        2 -> MathItem.Rect(x = f32(), y = f32(), width = f32(), height = f32(), color = optional { u32() })
        else -> MathItem.Path(
            x = f32(),
            y = f32(),
            fill = bool(),
            commands = list { mathPathCommand() },
            color = optional { u32() },
        )
    }

    private fun mathFont(): MathFont {
        val code = buf.get().toInt() and 0xff
        return when {
            code == 255 -> MathFont.SYSTEM
            code < MATH_FONTS.size - 1 -> MATH_FONTS[code]
            else -> throw InternalException("invalid math font $code")
        }
    }

    private fun mathPathCommand(): MathPathCommand = when (tag("path command", 4)) {
        0 -> MathPathCommand.MoveTo(x = f32(), y = f32())
        1 -> MathPathCommand.LineTo(x = f32(), y = f32())
        2 -> MathPathCommand.CubicTo(x1 = f32(), y1 = f32(), x2 = f32(), y2 = f32(), x = f32(), y = f32())
        3 -> MathPathCommand.QuadTo(x1 = f32(), y1 = f32(), x = f32(), y = f32())
        else -> MathPathCommand.Close
    }

    companion object {
        /** Must match `FORMAT_VERSION` in flat.rs. */
        const val FORMAT_VERSION = 3

        private const val STATUS_OK = 0
        private const val STATUS_ERROR = 1
        private const val STATUS_PANIC = 2

        private val ALIGNMENTS = Alignment.entries
        private val TOKEN_KINDS = CodeTokenKind.entries
        private val MATH_FONTS = MathFont.entries
        private val TEXT_ANCHORS = TextAnchor.entries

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
