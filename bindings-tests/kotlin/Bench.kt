// Streaming benchmark for the Kotlin bindings. It uses only the public API,
// so it compiles against the hand-written JNI bindings and against the
// UniFFI-generated JNA bindings alike; scripts/bench-kotlin-bindings.sh
// runs both. Prints one tab-separated line per case: case, microseconds.
import agency.kumi.sumi.ffi.ParseOptions
import agency.kumi.sumi.ffi.SoftBreak
import agency.kumi.sumi.ffi.StreamParser
import agency.kumi.sumi.ffi.parse
import java.io.File

// The options of SumiStreamState.
private val OPTIONS = ParseOptions(softBreak = SoftBreak.SPACE, optimisticInline = true, highlightCode = true)
private const val ROUNDS = 7
private const val SIZE = 100_000

/** Splits [text] into chunks of about [size] chars, keeping surrogate pairs whole. */
private fun chunks(text: String, size: Int): List<String> {
    val out = ArrayList<String>(text.length / size + 1)
    var i = 0
    while (i < text.length) {
        var end = minOf(i + size, text.length)
        if (end < text.length && Character.isHighSurrogate(text[end - 1])) end++
        out.add(text.substring(i, end))
        i = end
    }
    return out
}

/** Microseconds per push, the best of [ROUNDS] runs. */
private fun stream(pieces: List<String>): Double {
    var best = Double.MAX_VALUE
    repeat(ROUNDS) {
        StreamParser(OPTIONS).use { parser ->
            val start = System.nanoTime()
            for (piece in pieces) parser.pushDelta(piece)
            val elapsed = System.nanoTime() - start
            parser.finish()
            best = minOf(best, elapsed / 1000.0 / pieces.size)
        }
    }
    return best
}

/** Microseconds for a whole parse, the best of [ROUNDS] runs. */
private fun parseOnce(text: String): Double {
    var best = Double.MAX_VALUE
    repeat(ROUNDS) {
        val start = System.nanoTime()
        parse(text, OPTIONS)
        best = minOf(best, (System.nanoTime() - start) / 1000.0)
    }
    return best
}

fun main(args: Array<String>) {
    // About 100 KB of mixed Markdown from the sumi-core test fixtures.
    val fixtures = File(args[0]).listFiles()!!.filter { it.extension == "md" }.sortedBy { it.name }
    val mixed = StringBuilder()
    while (mixed.length < SIZE) fixtures.forEach { mixed.append(it.readText()).append("\n\n") }
    // A code block that stays open to the end.
    val code = StringBuilder("```rust\n")
    var n = 0
    while (code.length < SIZE) code.append("let value_${n++} = compute(index, &mut state); // step\n")

    val cases = listOf(
        "Mixed document, 4 chars per push" to { stream(chunks(mixed.toString(), 4)) },
        "Mixed document, 40 chars per push" to { stream(chunks(mixed.toString(), 40)) },
        "Open code block, 4 chars per push" to { stream(chunks(code.toString(), 4)) },
        "Open code block, 40 chars per push" to { stream(chunks(code.toString(), 40)) },
        "parse() of the mixed document" to { parseOnce(mixed.toString()) },
    )
    for ((name, run) in cases) println("$name\t" + String.format(java.util.Locale.ROOT, "%.1f", run()))
}
