package agency.kumi.sumi.demo

import android.content.Context
import java.text.BreakIterator

/** The demo text, shared with the Apple demo (demo/content). */
object DemoContent {
    /** A chat-style reply with mixed scripts, emoji, code, lists and a table. */
    fun reply(context: Context): String =
        context.assets.open("stream.md").bufferedReader().use { it.readText() }

    /**
     * A long document: the reply repeated under numbered headings, over
     * 10,000 lines by default.
     */
    fun longDocument(reply: String, sections: Int = 200): String =
        (1..sections).joinToString("\n\n") { "# Section $it\n\n$reply" }

    /**
     * Splits text into tokens of about four characters, the size of a
     * typical language model token. Grapheme clusters are never split.
     */
    fun tokens(text: String, size: Int = 4): List<String> {
        val tokens = ArrayList<String>()
        val iterator = BreakIterator.getCharacterInstance().apply { setText(text) }
        var tokenStart = 0
        var count = 0
        var start = iterator.first()
        var end = iterator.next()
        while (end != BreakIterator.DONE) {
            count += 1
            if (count == size || text[start] == '\n') {
                tokens.add(text.substring(tokenStart, end))
                tokenStart = end
                count = 0
            }
            start = end
            end = iterator.next()
        }
        if (tokenStart < text.length) tokens.add(text.substring(tokenStart))
        return tokens
    }
}
