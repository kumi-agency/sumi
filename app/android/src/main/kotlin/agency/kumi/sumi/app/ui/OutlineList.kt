package agency.kumi.sumi.app.ui

import agency.kumi.sumi.app.R
import agency.kumi.sumi.app.reader.OutlineEntry
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp

/**
 * The headings of the document, indented by level, with the section being
 * read marked. Rows are tagged `outline-<n>` for tests.
 */
@Composable
fun OutlineList(
    entries: List<OutlineEntry>,
    current: Int?,
    onSelect: (OutlineEntry) -> Unit,
    modifier: Modifier = Modifier,
) {
    val topLevel = remember(entries) { entries.minOfOrNull { it.level } ?: 1 }
    val colors = MaterialTheme.colorScheme
    LazyColumn(modifier, contentPadding = PaddingValues(vertical = 8.dp)) {
        item {
            Text(
                stringResource(R.string.contents),
                style = MaterialTheme.typography.titleSmall,
                color = colors.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 24.dp, vertical = 12.dp),
            )
        }
        itemsIndexed(entries) { index, entry ->
            val isCurrent = index == current
            Text(
                entry.title,
                style = MaterialTheme.typography.bodyMedium,
                fontWeight = if (isCurrent) FontWeight.SemiBold else FontWeight.Normal,
                color = if (isCurrent) colors.onSecondaryContainer else colors.onSurface,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 12.dp)
                    .clip(RoundedCornerShape(24.dp))
                    .background(if (isCurrent) colors.secondaryContainer else Color.Transparent)
                    .clickable { onSelect(entry) }
                    .semantics { selected = isCurrent }
                    .testTag("outline-$index")
                    .padding(start = 12.dp + 16.dp * (entry.level - topLevel), end = 12.dp, top = 10.dp, bottom = 10.dp),
            )
        }
    }
}
