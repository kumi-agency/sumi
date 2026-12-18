package agency.kumi.sumi.app.reader

import java.util.Base64

/** Images written into a document as `data:` URLs. */
object DataUrl {
    /** The bytes of a `data:` URL, or `null` when [url] is not one or is malformed. */
    fun bytes(url: String): ByteArray? {
        if (!url.startsWith("data:", ignoreCase = true)) return null
        val comma = url.indexOf(',')
        if (comma < 0) return null
        val parameters = url.substring(5, comma).split(';')
        val data = url.substring(comma + 1)
        if (parameters.none { it.trim().equals("base64", ignoreCase = true) }) {
            return PercentDecoding.decodeBytes(data)
        }
        return try {
            // The MIME decoder skips line breaks and spaces, which long data
            // URLs in Markdown often have.
            Base64.getMimeDecoder().decode(PercentDecoding.decodeBytes(data))
        } catch (e: IllegalArgumentException) {
            null
        }
    }
}
