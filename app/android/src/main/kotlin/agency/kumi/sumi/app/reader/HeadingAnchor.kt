package agency.kumi.sumi.app.reader

import java.util.Locale

/**
 * GitHub-style anchors for headings, so that links such as
 * `#getting-started` find their heading. Same rules as the macOS app.
 */
object HeadingAnchor {
    /**
     * The anchor of a heading: its text in lower case, with spaces turned
     * into hyphens and everything but letters, marks, digits, `-` and `_`
     * left out.
     */
    fun slug(text: String): String {
        val lower = text.lowercase(Locale.ROOT)
        val out = StringBuilder(lower.length)
        var i = 0
        while (i < lower.length) {
            val codePoint = lower.codePointAt(i)
            when {
                codePoint == ' '.code -> out.append('-')
                codePoint == '-'.code || codePoint == '_'.code || isAlphanumeric(codePoint) -> out.appendCodePoint(codePoint)
            }
            i += Character.charCount(codePoint)
        }
        return out.toString()
    }

    /** The anchors of headings in document order. A repeated anchor gets `-1`, `-2` and so on, as on GitHub. */
    fun anchors(titles: List<String>): List<String> {
        val seen = HashMap<String, Int>()
        return titles.map { title ->
            val base = slug(title)
            val count = seen[base] ?: 0
            seen[base] = count + 1
            if (count == 0) base else "$base-$count"
        }
    }

    /**
     * The position in [titles] of the heading that [fragment] (as written in
     * a link, possibly percent encoded) points to.
     */
    fun index(fragment: String, titles: List<String>): Int? {
        val wanted = (PercentDecoding.decode(fragment) ?: fragment).lowercase(Locale.ROOT)
        val anchors = anchors(titles)
        val exact = anchors.indexOf(wanted)
        if (exact >= 0) return exact
        return anchors.indexOf(slug(wanted)).takeIf { it >= 0 }
    }

    // Letters, marks and numbers, like Foundation's CharacterSet.alphanumerics.
    private fun isAlphanumeric(codePoint: Int): Boolean = when (Character.getType(codePoint).toByte()) {
        Character.UPPERCASE_LETTER, Character.LOWERCASE_LETTER, Character.TITLECASE_LETTER,
        Character.MODIFIER_LETTER, Character.OTHER_LETTER,
        Character.NON_SPACING_MARK, Character.ENCLOSING_MARK, Character.COMBINING_SPACING_MARK,
        Character.DECIMAL_DIGIT_NUMBER, Character.LETTER_NUMBER, Character.OTHER_NUMBER,
        -> true
        else -> false
    }
}
