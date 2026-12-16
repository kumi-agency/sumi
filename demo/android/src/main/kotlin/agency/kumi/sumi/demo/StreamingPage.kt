package agency.kumi.sumi.demo

import agency.kumi.sumi.compose.SumiDocument
import agency.kumi.sumi.compose.SumiStreamState
import agency.kumi.sumi.compose.defaultSumiTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Button
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Slider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp

/**
 * Streams the demo reply into a [SumiDocument] at a set number of tokens per
 * second. Scroll while it streams: finished blocks should not move.
 */
@Composable
fun StreamingPage(reply: String) {
    // The reply five times over: about 2,500 tokens, 25 seconds at 100 tokens/s.
    val tokens = remember(reply) { DemoContent.tokens(DemoContent.longDocument(reply, sections = 5)) }
    var run by remember { mutableIntStateOf(0) }
    var running by remember { mutableStateOf(false) }
    var sent by remember { mutableIntStateOf(0) }
    var tokensPerSecond by remember { mutableFloatStateOf(100f) }

    val stream = remember(run) { SumiStreamState() }
    DisposableEffect(stream) { onDispose { stream.close() } }

    LaunchedEffect(stream, running) {
        if (!running) return@LaunchedEffect
        var last = withFrameNanos { it }
        var budget = 0.0
        while (sent < tokens.size) {
            val now = withFrameNanos { it }
            budget += (now - last) / 1e9 * tokensPerSecond
            last = now
            val chunk = StringBuilder()
            var next = sent
            while (budget >= 1 && next < tokens.size) {
                chunk.append(tokens[next])
                next += 1
                budget -= 1
            }
            if (chunk.isNotEmpty()) {
                stream.push(chunk.toString())
                sent = next
            }
        }
        stream.finish()
        running = false
    }

    Column {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Button(onClick = {
                    if (!running && sent >= tokens.size) {
                        sent = 0
                        run += 1
                    }
                    running = !running
                }) { Text(if (running) "Pause" else "Start") }
                Spacer(Modifier.width(8.dp))
                OutlinedButton(onClick = {
                    sent = 0
                    run += 1
                    running = true
                }) { Text("Restart") }
                Spacer(Modifier.weight(1f))
                FrameRate()
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("${tokensPerSecond.toInt()} tokens/s", Modifier.width(110.dp))
                Slider(tokensPerSecond, { tokensPerSecond = it }, valueRange = 20f..1000f)
            }
            Text(
                "$sent/${tokens.size} tokens · ${stream.blocks.size} blocks · ${stream.frozenCount} frozen" +
                    if (stream.isFinished) " · finished" else "",
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        HorizontalDivider()
        SumiDocument(
            stream.blocks,
            Modifier.fillMaxWidth().weight(1f),
            theme = defaultSumiTheme(),
            contentPadding = PaddingValues(16.dp),
        )
    }
}
