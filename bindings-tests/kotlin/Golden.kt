// Decodes the golden files written by the Rust tests in
// crates/sumi-ffi/src/flat.rs and checks the result against their text
// form, so that the Kotlin decoder and the Rust encoder cannot drift apart.
import agency.kumi.sumi.ffi.DiagramException
import agency.kumi.sumi.ffi.FlatDecoder
import agency.kumi.sumi.ffi.InternalException
import agency.kumi.sumi.ffi.MathException
import agency.kumi.sumi.ffi.SumiException
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** The responses in a golden `.bin` file, each preceded by its length. */
private fun responses(file: File): List<ByteArray> {
    val buf = ByteBuffer.wrap(file.readBytes()).order(ByteOrder.LITTLE_ENDIAN)
    val out = mutableListOf<ByteArray>()
    while (buf.hasRemaining()) {
        val bytes = ByteArray(buf.getInt())
        buf.get(bytes)
        out.add(bytes)
    }
    return out
}

private fun checkFile(dir: File, name: String, read: (Int, ByteArray) -> Any?) {
    val text = responses(File(dir, "$name.bin")).mapIndexed { i, bytes ->
        try {
            read(i, bytes).toString()
        } catch (e: SumiException) {
            e::class.simpleName
        } catch (e: InternalException) {
            "InternalException: ${e.message}"
        } catch (e: MathException) {
            "MathError(message=${e.message})"
        } catch (e: DiagramException) {
            "DiagramError(message=${e.message})"
        }
    }.joinToString("") { "$it\n" }
    val expected = File(dir, "$name.txt").readText()
    if (text != expected) {
        val line = text.lines().zip(expected.lines()).indexOfFirst { (a, b) -> a != b }
        throw AssertionError("$name.bin decodes differently from $name.txt, first at line ${line + 1}")
    }
}

fun checkGolden(dir: File) {
    checkFile(dir, "document") { _, bytes -> FlatDecoder.decode(bytes) { document() } }
    checkFile(dir, "stream") { _, bytes -> FlatDecoder.decode(bytes) { streamPatch() } }
    checkFile(dir, "other") { i, bytes ->
        when (i) {
            0 -> FlatDecoder.decode(bytes) { codeTokens() }
            1 -> FlatDecoder.decode(bytes) { strings() }
            6, 7 -> FlatDecoder.decode(bytes) { mathLayout() }
            8, 9 -> FlatDecoder.decode(bytes) { diagramLayout() }
            else -> FlatDecoder.decode(bytes) { optionalString() }
        }
    }

    // Damaged responses fail cleanly.
    val good = responses(File(dir, "document.bin"))[0]
    for ((bytes, why) in listOf(
        good.copyOf(good.size - 1) to "truncated",
        good.copyOf().also { it[0] = 99 } to "wrong version",
        (good + byteArrayOf(0)) to "trailing bytes",
    )) {
        try {
            FlatDecoder.decode(bytes) { document() }
            throw AssertionError("a $why response decoded")
        } catch (e: InternalException) {
            // expected
        }
    }
    println("Golden files OK")
}
