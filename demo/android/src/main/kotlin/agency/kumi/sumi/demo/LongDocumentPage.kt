package agency.kumi.sumi.demo

import agency.kumi.sumi.compose.SumiDocument
import agency.kumi.sumi.ffi.Block
import agency.kumi.sumi.ffi.parse
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Parses a document of over 10,000 lines off the main thread and shows it in
 * a [SumiDocument], which composes rows only as they scroll into view.
 */
@Composable
fun LongDocumentPage(reply: String) {
    var blocks by remember { mutableStateOf(emptyList<Block>()) }
    var summary by remember { mutableStateOf("Parsing…") }

    LaunchedEffect(reply) {
        withContext(Dispatchers.Default) {
            val markdown = DemoContent.longDocument(reply)
            val lines = markdown.count { it == '\n' } + 1
            val start = System.nanoTime()
            val document = parse(markdown)
            val elapsed = (System.nanoTime() - start) / 1e6
            val text = "%d lines · %d KB · %d blocks · parsed in %.1f ms".format(
                lines,
                markdown.toByteArray().size / 1024,
                document.blocks.size,
                elapsed,
            )
            withContext(Dispatchers.Main) {
                blocks = document.blocks
                summary = text
            }
        }
    }

    Column {
        Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(
                summary,
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Spacer(Modifier.weight(1f))
            FrameRate()
        }
        HorizontalDivider()
        SumiDocument(blocks, Modifier.fillMaxWidth().weight(1f), contentPadding = PaddingValues(16.dp))
    }
}
