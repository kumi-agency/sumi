package agency.kumi.sumi.app.reader

import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction

/** Turns the bytes of a Markdown file into text. */
object TextDecoding {
    private val windows1252: Charset = Charset.forName("windows-1252")

    /**
     * Decodes [bytes] as UTF-8, or as UTF-16 when they start with a UTF-16
     * byte order mark. A UTF-8 byte order mark is dropped. Bytes that are not
     * valid UTF-8 are read as Windows-1252, which never fails, so an old
     * Latin-1 file still opens.
     */
    fun decode(bytes: ByteArray): String = when {
        bytes.startsWith(0xEF, 0xBB, 0xBF) -> utf8(bytes, 3)
        bytes.startsWith(0xFF, 0xFE) -> String(bytes, 2, bytes.size - 2, Charsets.UTF_16LE)
        bytes.startsWith(0xFE, 0xFF) -> String(bytes, 2, bytes.size - 2, Charsets.UTF_16BE)
        else -> utf8(bytes, 0)
    }

    /**
     * Whether [bytes] look like a binary file rather than text: a NUL byte
     * in the first 8 KB of a file without a UTF-16 byte order mark.
     */
    fun looksBinary(bytes: ByteArray): Boolean {
        if (bytes.startsWith(0xFF, 0xFE) || bytes.startsWith(0xFE, 0xFF)) return false
        val end = minOf(bytes.size, 8192)
        for (i in 0 until end) {
            if (bytes[i] == 0.toByte()) return true
        }
        return false
    }

    private fun utf8(bytes: ByteArray, offset: Int): String {
        val decoder = Charsets.UTF_8.newDecoder()
            .onMalformedInput(CodingErrorAction.REPORT)
            .onUnmappableCharacter(CodingErrorAction.REPORT)
        return try {
            decoder.decode(ByteBuffer.wrap(bytes, offset, bytes.size - offset)).toString()
        } catch (e: CharacterCodingException) {
            String(bytes, offset, bytes.size - offset, windows1252)
        }
    }

    private fun ByteArray.startsWith(vararg prefix: Int): Boolean =
        size >= prefix.size && prefix.indices.all { this[it] == prefix[it].toByte() }
}
