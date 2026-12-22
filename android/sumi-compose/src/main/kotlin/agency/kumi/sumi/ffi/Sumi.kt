// The public functions and the StreamParser of the Kotlin bindings, on top of
// the JNI functions in SumiNative.
package agency.kumi.sumi.ffi

import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong

/**
 * Parses a Markdown document.
 */
fun parse(markdown: String, options: ParseOptions? = null): Document =
    FlatDecoder.decode(SumiNative.parse(markdown.encodeToByteArray(), SumiNative.flags(options))) { document() }

/**
 * Sets the checkbox of the GFM task list item [blockId] in [markdown].
 *
 * Returns the edited text, or `null` if [blockId] is not a task list item of
 * [markdown]. Block ids do not change.
 */
fun setTaskChecked(markdown: String, blockId: ULong, checked: Boolean): String? =
    FlatDecoder.decode(SumiNative.setTaskChecked(markdown.encodeToByteArray(), blockId.toLong(), checked)) {
        optionalString()
    }

/**
 * [markdown] as one self-contained HTML page titled [title], read as SumiApp
 * reads it (with math and diagrams) and with highlighted code. Headings get GitHub-style
 * ids, and the built-in style sheet follows light and dark mode; [css]
 * replaces it when given. [forPrint] keeps its light look alone, for paper
 * and PDF.
 */
fun renderHtml(markdown: String, title: String, css: String? = null, forPrint: Boolean = false): String =
    FlatDecoder.decode(
        SumiNative.renderHtml(
            markdown.encodeToByteArray(),
            title.encodeToByteArray(),
            (css ?: "").encodeToByteArray(),
            forPrint,
        ),
    ) { string() }

/**
 * Splits code into semantic tokens for syntax highlighting. [language] is a
 * code block's info string, such as `rust` or `ts`.
 *
 * Returns no tokens for unknown languages, including languages left out of
 * the build (see the `highlight` feature of the sumi-ffi crate).
 */
fun highlightCode(code: String, language: String): List<CodeToken> =
    FlatDecoder.decode(SumiNative.highlightCode(code.encodeToByteArray(), language.encodeToByteArray())) {
        codeTokens()
    }

/**
 * The language names and aliases that [highlightCode] knows.
 */
fun highlightLanguages(): List<String> = FlatDecoder.decode(SumiNative.highlightLanguages()) { strings() }

/**
 * Lays out a LaTeX formula in the syntax of KaTeX: the `latex` of a
 * [SpanStyle.Math] span, or the text of a [BlockKind.Math] block with
 * [display] set. Throws [MathException] when the formula is invalid.
 */
@Throws(MathException::class)
fun mathLayout(latex: String, display: Boolean): MathLayout =
    FlatDecoder.decode(SumiNative.mathLayout(latex.encodeToByteArray(), display)) { mathLayout() }

/**
 * Lays out a Mermaid diagram, the text of a [BlockKind.Diagram] block, in
 * the colors of [palette]. Throws [DiagramException] when the source has a
 * mistake, or is of a kind that is not supported; show it as code then.
 *
 * Most take a few milliseconds, but one with hundreds of nodes can take a
 * second, so call this off the main thread.
 */
@Throws(DiagramException::class)
fun diagramLayout(source: String, palette: DiagramPalette): DiagramLayout =
    FlatDecoder.decode(
        SumiNative.diagramLayout(
            source.encodeToByteArray(),
            palette.text.toInt(),
            palette.secondaryText.toInt(),
            palette.background.toInt(),
            palette.accent.toInt(),
            palette.line.toInt(),
        ),
    ) { diagramLayout() }

/**
 * Incremental parser for streaming Markdown, such as LLM output.
 *
 * The parser locks internally, so it can be shared across threads; calls on
 * one instance should still be made in order by a single producer.
 */
interface StreamParserInterface {
    /** A snapshot of the current document. */
    fun document(): Document

    /** Ends the stream, freezing every block, and returns the final patch. */
    @Throws(SumiException::class)
    fun finish(): StreamPatch

    /** Appends a chunk of Markdown and returns the resulting patch. */
    @Throws(SumiException::class)
    fun pushDelta(chunk: String): StreamPatch

    companion object
}

/**
 * Incremental parser for streaming Markdown, such as LLM output.
 *
 * The parser locks internally, so it can be shared across threads; calls on
 * one instance should still be made in order by a single producer.
 *
 * Call [close] when done to free the native parser at once. Otherwise it is
 * freed after the object becomes unreachable.
 */
open class StreamParser(options: ParseOptions? = null) : AutoCloseable, StreamParserInterface {
    private val handle: Long = SumiNative.parserNew(SumiNative.flags(options))
        .also { if (it == 0L) throw InternalException("could not create a StreamParser") }

    // The parser is freed when this count drops to zero: it starts at one for
    // the object itself, which close() releases, and each call holds one more
    // while it runs, so a call in flight on another thread keeps it alive.
    private val calls = AtomicLong(1)
    private val closed = AtomicBoolean(false)
    private val cleanable = NativeCleaner.register(this, FreeParser(handle))

    override fun document(): Document = call { FlatDecoder.decode(SumiNative.parserDocument(it)) { document() } }

    @Throws(SumiException::class)
    override fun finish(): StreamPatch = call { FlatDecoder.decode(SumiNative.parserFinish(it)) { streamPatch() } }

    @Throws(SumiException::class)
    override fun pushDelta(chunk: String): StreamPatch {
        // A lone surrogate is replaced by '?' when encoding, as it was with
        // the UniFFI bindings.
        val bytes = chunk.encodeToByteArray()
        return call { FlatDecoder.decode(SumiNative.parserPush(it, bytes)) { streamPatch() } }
    }

    /** Frees the native parser. Later calls throw [IllegalStateException]. */
    override fun close() {
        if (closed.compareAndSet(false, true)) release()
    }

    /** Same as [close], named like the UniFFI bindings' method. */
    fun destroy() = close()

    private inline fun <R> call(block: (Long) -> R): R {
        while (true) {
            val c = calls.get()
            check(c != 0L) { "StreamParser has already been closed" }
            if (calls.compareAndSet(c, c + 1)) break
        }
        try {
            return block(handle)
        } finally {
            release()
        }
    }

    private fun release() {
        if (calls.decrementAndGet() == 0L) cleanable.clean()
    }

    // A separate class, so that the cleanup action does not capture the parser.
    private class FreeParser(private val handle: Long) : Runnable {
        override fun run() = SumiNative.parserFree(handle)
    }

    companion object
}
