package agency.kumi.sumi.compose

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.luminance
import org.junit.Assert.assertTrue
import org.junit.Test

class SumiThemeTest {
    private fun contrast(a: Color, b: Color): Float {
        val (light, dark) = listOf(a.luminance(), b.luminance()).sortedDescending()
        return (light + 0.05f) / (dark + 0.05f)
    }

    private fun check(theme: SumiTheme, background: Color, text: Float, code: Float) {
        assertTrue(contrast(theme.textColor, background) >= text)
        assertTrue(contrast(theme.linkColor, background) >= 4.5f)
        val codeBackground = theme.codeBackgroundColor.compositeOver(background)
        val syntax = theme.syntaxColors!!
        for (color in listOf(
            syntax.keyword, syntax.type, syntax.constant, syntax.string, syntax.number,
            syntax.comment, syntax.function, syntax.attribute, syntax.variable, syntax.property,
        )) {
            val ratio = contrast(color, codeBackground)
            assertTrue("$color on $codeBackground is $ratio", ratio >= code)
        }
    }

    @Test
    fun presetsAreReadable() {
        // WCAG AA for the normal themes, AAA for the high contrast ones.
        check(SumiTheme.Light, Color.White, text = 4.5f, code = 4.5f)
        check(SumiTheme.Dark, Color.Black, text = 4.5f, code = 4.5f)
        check(SumiTheme.HighContrastLight, Color.White, text = 7f, code = 7f)
        check(SumiTheme.HighContrastDark, Color.Black, text = 7f, code = 7f)
    }
}
