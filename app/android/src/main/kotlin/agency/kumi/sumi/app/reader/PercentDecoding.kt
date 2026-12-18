package agency.kumi.sumi.app.reader

import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.CodingErrorAction

/** Percent decoding of URL parts, as written in links. */
object PercentDecoding {
    /**
     * The bytes of [text] with `%XX` escapes decoded. Other characters are
     * taken as UTF-8, and a `%` without two hex digits stays as it is.
     * Unlike form decoding, `+` stays a plus sign.
     */
    fun decodeBytes(text: String): ByteArray {
        val out = ByteArrayOutputStream(text.length)
        var i = 0
        while (i < text.length) {
            val c = text[i]
            if (c == '%' && i + 2 < text.length) {
                val high = Character.digit(text[i + 1], 16)
                val low = Character.digit(text[i + 2], 16)
                if (high >= 0 && low >= 0) {
                    out.write(high * 16 + low)
                    i += 3
                    continue
                }
            }
            val codePoint = text.codePointAt(i)
            out.write(String(Character.toChars(codePoint)).toByteArray(Charsets.UTF_8))
            i += Character.charCount(codePoint)
        }
        return out.toByteArray()
    }

    /** [text] with `%XX` escapes decoded, or `null` when they do not make UTF-8. */
    fun decode(text: String): String? {
        if ('%' !in text) return text
        val decoder = Charsets.UTF_8.newDecoder()
            .onMalformedInput(CodingErrorAction.REPORT)
            .onUnmappableCharacter(CodingErrorAction.REPORT)
        return try {
            decoder.decode(ByteBuffer.wrap(decodeBytes(text))).toString()
        } catch (e: CharacterCodingException) {
            null
        }
    }
}
