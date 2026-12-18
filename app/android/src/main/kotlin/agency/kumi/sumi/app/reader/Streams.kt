package agency.kumi.sumi.app.reader

import java.io.ByteArrayOutputStream
import java.io.InputStream

/** Reads the rest of the stream, or returns `null` as soon as it holds more than [limit] bytes. */
fun InputStream.readAtMost(limit: Int): ByteArray? {
    val out = ByteArrayOutputStream()
    val buffer = ByteArray(64 * 1024)
    var total = 0L
    while (true) {
        val count = read(buffer)
        if (count < 0) break
        total += count
        if (total > limit) return null
        out.write(buffer, 0, count)
    }
    return out.toByteArray()
}
