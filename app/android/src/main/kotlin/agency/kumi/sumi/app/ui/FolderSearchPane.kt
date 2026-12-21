package agency.kumi.sumi.app.ui

import agency.kumi.sumi.app.R
import agency.kumi.sumi.app.reader.FileSearchResult
import agency.kumi.sumi.app.reader.FolderNode
import agency.kumi.sumi.app.reader.FolderSearch
import agency.kumi.sumi.app.reader.SearchHit
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp

/** A folder's search (SumiApp Pro), as the folder screen shows it. */
class FolderSearchUi(
    /** Whether the search field is shown, in place of the folder's name. */
    val isOpen: Boolean,
    val query: String,
    val results: List<FileSearchResult>,
    val matchCount: Int,
    val isSearching: Boolean,
    val proUnlocked: Boolean,
    val onQueryChange: (String) -> Unit,
    val onOpenHit: (FolderNode, SearchHit) -> Unit,
    val onShowPro: () -> Unit,
    val onOpen: () -> Unit,
    /** Closes the field and forgets the query. */
    val onClose: () -> Unit,
) {
    /** Whether a query long enough to search is typed, so results show in place of the files. */
    val isActive: Boolean get() = FolderSearch.normalized(query) != null
}

/** The search field, in the top bar in place of the folder's name. */
@Composable
fun FolderSearchField(search: FolderSearchUi) {
    val focusRequester = remember { FocusRequester() }
    val keyboard = LocalSoftwareKeyboardController.current
    val label = stringResource(R.string.search_folder)
    BasicTextField(
        value = search.query,
        onValueChange = search.onQueryChange,
        singleLine = true,
        textStyle = MaterialTheme.typography.bodyLarge.copy(color = MaterialTheme.colorScheme.onSurface),
        cursorBrush = SolidColor(MaterialTheme.colorScheme.primary),
        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
        keyboardActions = KeyboardActions(onSearch = { keyboard?.hide() }),
        modifier = Modifier
            .fillMaxWidth()
            .focusRequester(focusRequester)
            .semantics { contentDescription = label }
            .testTag("search-field"),
        decorationBox = { field ->
            Box(contentAlignment = Alignment.CenterStart) {
                if (search.query.isEmpty()) {
                    Text(label, style = MaterialTheme.typography.bodyLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                field()
            }
        },
    )
    LaunchedEffect(Unit) { focusRequester.requestFocus() }
}

/** The results, file by file, or what Pro adds while it is locked. */
@Composable
fun FolderSearchResults(search: FolderSearchUi, modifier: Modifier = Modifier) {
    when {
        !search.proUnlocked -> Column(
            modifier.fillMaxSize().padding(32.dp).testTag("search-locked"),
            verticalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterVertically),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Icon(Icons.Filled.Search, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
            Text(stringResource(R.string.pro_feature_search), style = MaterialTheme.typography.titleMedium)
            Text(
                stringResource(R.string.search_locked),
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.Center,
            )
            Button(onClick = search.onShowPro, modifier = Modifier.testTag("search-show-pro")) {
                Text(stringResource(R.string.search_show_pro))
            }
        }
        search.results.isEmpty() -> Box(modifier.fillMaxSize().padding(32.dp), contentAlignment = Alignment.Center) {
            if (search.isSearching) {
                CircularProgressIndicator()
            } else {
                Text(
                    stringResource(R.string.search_no_results, search.query.trim()),
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.testTag("search-empty"),
                )
            }
        }
        else -> LazyColumn(modifier.fillMaxSize().testTag("search-results"), contentPadding = PaddingValues(vertical = 8.dp)) {
            item {
                val files = search.results.size
                val count = search.matchCount.toString() + if (search.matchCount >= FolderSearch.TOTAL_LIMIT) "+" else ""
                val matches = pluralStringResource(R.plurals.search_matches, search.matchCount, count)
                Text(
                    pluralStringResource(R.plurals.search_summary, files, matches, files),
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp).testTag("search-summary"),
                )
            }
            for (result in search.results) {
                item(key = "file " + result.node.documentId) {
                    Text(
                        result.node.path,
                        style = MaterialTheme.typography.titleSmall,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 16.dp, bottom = 4.dp),
                    )
                }
                itemsIndexed(result.hits, key = { index, _ -> "hit " + result.node.documentId + " " + index }) { _, hit ->
                    HitRow(hit) { search.onOpenHit(result.node, hit) }
                }
                if (result.matchCount > result.hits.size) {
                    item(key = "more " + result.node.documentId) {
                        Text(
                            stringResource(R.string.search_more_in_file, result.matchCount - result.hits.size),
                            style = MaterialTheme.typography.labelMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp),
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun HitRow(hit: SearchHit, onClick: () -> Unit) {
    val accent = MaterialTheme.colorScheme.primary
    val snippet = remember(hit, accent) {
        buildAnnotatedString {
            append(hit.snippet.substring(0, hit.matchStart))
            withStyle(SpanStyle(fontWeight = FontWeight.Bold, color = accent)) {
                append(hit.snippet.substring(hit.matchStart, hit.matchEnd))
            }
            append(hit.snippet.substring(hit.matchEnd))
        }
    }
    Column(
        Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        hit.heading?.takeIf { it.isNotEmpty() }?.let {
            Text(
                it,
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        Text(snippet, style = MaterialTheme.typography.bodyMedium, maxLines = 3, overflow = TextOverflow.Ellipsis)
    }
}
