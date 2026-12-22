package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.ParseOptions
import agency.kumi.sumi.ffi.SoftBreak
import agency.kumi.sumi.ffi.parse
import android.graphics.Bitmap
import android.graphics.Canvas
import android.view.View
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import java.io.File
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w400dp-h3200dp-xhdpi")
@RunWith(AndroidJUnit4::class)
class PictureTest {
    @get:Rule
    val compose = createComposeRule()

    @Test
    fun pictures() {
        var theme by mutableStateOf(SumiTheme.Light)
        var view: View? = null
        val blocks = parse(File("/tmp/pictures/doc.md").readText(), ParseOptions(SoftBreak.SPACE, diagrams = true)).blocks
        compose.setContent {
            view = LocalView.current
            val page = if (theme == SumiTheme.Light) Color.White else Color(0xFF141218)
            SumiColumn(blocks, Modifier.fillMaxSize().background(page).padding(16.dp), theme)
        }
        for ((name, t) in listOf("light" to SumiTheme.Light, "dark" to SumiTheme.Dark)) {
            compose.runOnIdle { theme = t }
            compose.waitForIdle()
            compose.runOnIdle {
                val v = view!!
                val bitmap = Bitmap.createBitmap(v.width, v.height, Bitmap.Config.ARGB_8888)
                v.draw(Canvas(bitmap))
                File("/tmp/pictures/android-$name.jpg").outputStream().use { bitmap.compress(Bitmap.CompressFormat.JPEG, 60, it) }
            }
        }
    }
}
