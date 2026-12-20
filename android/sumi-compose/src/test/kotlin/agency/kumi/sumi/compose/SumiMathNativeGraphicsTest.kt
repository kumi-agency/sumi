package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.mathLayout
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.GraphicsMode

// Drawing needs real glyphs, so this test uses Robolectric's native graphics,
// in a class of its own (see SumiComposeNativeGraphicsTest).
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@RunWith(AndroidJUnit4::class)
class SumiMathNativeGraphicsTest {
    @Test
    fun formulasAreDrawnUprightInTheirColors() {
        val assets = ApplicationProvider.getApplicationContext<Context>().assets
        val layout = mathLayout("\\sqrt{x^2+1} \\color{red}{y}", display = false)
        val em = 40f
        val pad = SumiMath.PADDING * em
        val width = ((layout.width * em) + 2 * pad).toInt() + 1
        val height = ((layout.height + layout.depth) * em + 2 * pad).toInt() + 1
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        SumiMath.draw(Canvas(bitmap), assets, layout, pad, pad, em, Color.BLACK)

        var inked = 0
        var red = 0
        // Ink above the baseline, where upright glyphs have most of theirs.
        var above = 0
        val baseline = (pad + layout.height * em).toInt()
        for (y in 0 until height) {
            for (x in 0 until width) {
                val pixel = bitmap.getPixel(x, y)
                if (Color.alpha(pixel) < 128) continue
                inked++
                if (y < baseline) above++
                if (Color.red(pixel) > 128 && Color.green(pixel) < 64) red++
            }
        }
        assertTrue("ink: $inked", inked > width * height / 50)
        assertTrue("red: $red", red > 20)
        assertTrue("above the baseline: $above of $inked", above > inked / 2)
    }
}
