package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.Block
import agency.kumi.sumi.ffi.ParseOptions
import agency.kumi.sumi.ffi.SoftBreak
import agency.kumi.sumi.ffi.StreamParser
import agency.kumi.sumi.ffi.StreamPatch
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import java.util.concurrent.Executor
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Streams Markdown through the Rust `StreamParser` on a background thread
 * and publishes the resulting blocks as Compose state.
 *
 * Call [push] and [finish] from the main thread. Chunks are parsed in the
 * order they are pushed, and [blocks] always reflects a prefix of the pushed
 * text. Call [close] when done, or create the state with
 * [rememberSumiStreamState], which closes it when it leaves the composition.
 *
 * ```kotlin
 * val stream = rememberSumiStreamState()
 * LaunchedEffect(reply) { reply.collect { stream.push(it) }; stream.finish() }
 * SumiDocument(stream.blocks)
 * ```
 */
@Stable
class SumiStreamState(
    options: ParseOptions? = DEFAULT_OPTIONS,
    private val mainExecutor: Executor = MainThreadExecutor,
) : AutoCloseable {
    private val parser = StreamParser(options)
    private val worker: ExecutorService = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "sumi-stream").apply { isDaemon = true }
    }
    private val store = SumiBlockStore()

    /** The blocks parsed so far. */
    var blocks: List<Block> by mutableStateOf(emptyList())
        private set

    /** Number of leading blocks that will not change any more. */
    var frozenCount: Int by mutableIntStateOf(0)
        private set

    /** Whether [finish] has been processed. */
    var isFinished: Boolean by mutableStateOf(false)
        private set

    /** The error that stopped parsing, if any. */
    var error: Throwable? by mutableStateOf(null)
        private set

    // A high surrogate at the end of a chunk, held until the next chunk
    // brings its low half. Main thread only.
    private var pendingHigh: Char? = null

    /**
     * Appends [chunk] to the document. A chunk may end in the middle of a
     * surrogate pair; the first half is held until the next chunk.
     */
    fun push(chunk: String) {
        var text = chunk
        pendingHigh?.let {
            text = it + text
            pendingHigh = null
        }
        if (text.isNotEmpty() && text.last().isHighSurrogate()) {
            pendingHigh = text.last()
            text = text.dropLast(1)
        }
        if (text.isNotEmpty()) submit { parser.pushDelta(text) }
    }

    /** Marks the end of the text; the final blocks equal a one-pass parse. */
    fun finish() {
        pendingHigh?.let { high ->
            pendingHigh = null
            submit { parser.pushDelta(high.toString()) }
        }
        submit(after = { isFinished = true }) { parser.finish() }
    }

    /** Stops the background thread and frees the parser. */
    override fun close() {
        if (worker.isShutdown) return
        worker.execute { parser.close() }
        worker.shutdown()
    }

    private fun submit(after: () -> Unit = {}, work: () -> StreamPatch) {
        if (worker.isShutdown) return
        worker.execute {
            val result = runCatching(work)
            mainExecutor.execute {
                result.fold(
                    onSuccess = { patch ->
                        if (store.apply(patch)) {
                            blocks = store.blocks.toList()
                            frozenCount = store.frozenCount
                        }
                        after()
                    },
                    onFailure = { error = it },
                )
            }
        }
    }

    companion object {
        /**
         * Spaces for soft line breaks, open markers closed while streaming,
         * and code blocks highlighted as they stream, so that each push only
         * highlights and sends the new code.
         */
        val DEFAULT_OPTIONS = ParseOptions(softBreak = SoftBreak.SPACE, optimisticInline = true, highlightCode = true)
    }
}

/** A [SumiStreamState] that is closed when it leaves the composition. */
@Composable
fun rememberSumiStreamState(
    options: ParseOptions? = SumiStreamState.DEFAULT_OPTIONS,
): SumiStreamState {
    val state = remember(options) { SumiStreamState(options) }
    DisposableEffect(state) { onDispose { state.close() } }
    return state
}
