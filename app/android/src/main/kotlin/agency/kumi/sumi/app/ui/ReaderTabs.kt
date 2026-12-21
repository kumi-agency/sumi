package agency.kumi.sumi.app.ui

import agency.kumi.sumi.app.MainActivity
import agency.kumi.sumi.app.R
import agency.kumi.sumi.app.reader.ReaderDocument
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ScrollableTabRow
import androidx.compose.material3.Tab
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp

/** The tabs of open files (SumiApp Pro), for the reader. */
class ReaderTabs(
    val documents: List<ReaderDocument>,
    val onSelect: (ReaderDocument) -> Unit,
    val onClose: (ReaderDocument) -> Unit,
)

/** Opens a document in a window of its own (SumiApp Pro); `null` hides the menu item. */
val LocalOpenInNewWindow = staticCompositionLocalOf<((ReaderDocument) -> Unit)?> { null }

/** A row of tabs under the reader's top bar, shown from two open files on. */
@Composable
fun ReaderTabRow(tabs: ReaderTabs, current: ReaderDocument) {
    if (tabs.documents.size < 2) return
    val selected = tabs.documents.indexOfFirst { it.identity == current.identity }.coerceAtLeast(0)
    ScrollableTabRow(selectedTabIndex = selected, edgePadding = 8.dp, modifier = Modifier.testTag("tabs")) {
        tabs.documents.forEachIndexed { index, tab ->
            Tab(
                selected = index == selected,
                onClick = { tabs.onSelect(tab) },
                modifier = Modifier.testTag("tab-${tab.title}"),
                text = {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(tab.title, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.widthIn(max = 180.dp))
                        IconButton(
                            onClick = { tabs.onClose(tab) },
                            modifier = Modifier.size(28.dp).testTag("tab-close-${tab.title}"),
                        ) {
                            Icon(
                                Icons.Filled.Close,
                                contentDescription = stringResource(R.string.tab_close, tab.title),
                                modifier = Modifier.size(16.dp),
                            )
                        }
                    }
                },
            )
        }
    }
}

/**
 * Opens [document] in a new window of the app, beside this one where the
 * screen has room (split screen, or a window of its own on a tablet or in
 * desktop windowing).
 */
fun openInNewWindow(context: Context, document: ReaderDocument): Boolean {
    val key = document.key ?: return false
    val intent = Intent(Intent.ACTION_VIEW, Uri.parse(key), context, MainActivity::class.java).addFlags(
        Intent.FLAG_ACTIVITY_NEW_TASK or
            Intent.FLAG_ACTIVITY_MULTIPLE_TASK or
            Intent.FLAG_ACTIVITY_LAUNCH_ADJACENT or
            Intent.FLAG_GRANT_READ_URI_PERMISSION,
    )
    context.startActivity(intent)
    return true
}
