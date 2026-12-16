package agency.kumi.sumi.demo

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos

/** Shows how many frames per second are drawn, averaged over the last second. */
@Composable
fun FrameRate() {
    var rate by remember { mutableIntStateOf(0) }
    LaunchedEffect(Unit) {
        var frames = 0
        var windowStart = withFrameNanos { it }
        while (true) {
            val now = withFrameNanos { it }
            frames += 1
            val elapsed = now - windowStart
            if (elapsed >= 1_000_000_000L) {
                rate = Math.round(frames * 1e9 / elapsed).toInt()
                frames = 0
                windowStart = now
            }
        }
    }
    Text("$rate fps", style = MaterialTheme.typography.labelSmall)
}
