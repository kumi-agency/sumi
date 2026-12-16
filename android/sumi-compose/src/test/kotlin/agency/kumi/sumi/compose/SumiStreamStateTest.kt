package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.ParseOptions
import agency.kumi.sumi.ffi.SoftBreak
import agency.kumi.sumi.ffi.parse
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.Executor

class SumiStreamStateTest {
    private fun awaitFinished(state: SumiStreamState) {
        val deadline = System.nanoTime() + 10_000_000_000L
        while (!state.isFinished) {
            check(System.nanoTime() < deadline) { "stream did not finish" }
            Thread.sleep(5)
        }
    }

    @Test
    fun streamedBlocksEqualOnePassParse() {
        val markdown = "# 标题 👩‍💻\n\nSome **bold [link](https://example.com)** text.\n\n" +
            "- [x] done\n- [ ] todo\n\n```rust\nfn main() {}\n```\n\n[r]: https://example.com\n"
        val options = ParseOptions(softBreak = SoftBreak.SPACE, optimisticInline = true)
        // Run updates on the worker thread; Compose state may be written from any thread.
        val state = SumiStreamState(options, Executor { it.run() })
        // Chunks of three UTF-16 units split the emoji's surrogate pairs.
        markdown.chunked(3).forEach(state::push)
        state.finish()
        awaitFinished(state)
        assertEquals(parse(markdown, options).blocks, state.blocks)
        assertEquals(state.blocks.size, state.frozenCount)
        state.close()
    }

    @Test
    fun pushAfterCloseIsIgnored() {
        val state = SumiStreamState(null, Executor { it.run() })
        state.close()
        state.push("text")
        state.close()
        Thread.sleep(50)
        assertTrue(state.blocks.isEmpty())
    }
}
