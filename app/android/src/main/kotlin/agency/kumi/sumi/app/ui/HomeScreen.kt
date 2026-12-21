package agency.kumi.sumi.app.ui

import agency.kumi.sumi.app.R
import agency.kumi.sumi.app.reader.RecentFile
import android.text.format.DateUtils
import androidx.annotation.DrawableRes
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Star
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExtendedFloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp

/**
 * The recent folders and files, and the buttons that open the system's
 * file and folder pickers.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HomeScreen(
    recentFiles: List<RecentFile>,
    recentFolders: List<RecentFile>,
    isLoading: Boolean,
    snackbarHostState: SnackbarHostState,
    onOpenFile: () -> Unit,
    onOpenFolder: () -> Unit,
    onOpenRecent: (RecentFile) -> Unit,
    onRemoveRecent: (RecentFile) -> Unit,
    onOpenRecentFolder: (RecentFile) -> Unit,
    onRemoveRecentFolder: (RecentFile) -> Unit,
    proUnlocked: Boolean,
    onOpenPro: () -> Unit,
) {
    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(stringResource(R.string.app_name)) },
                actions = {
                    IconButton(onClick = onOpenPro, modifier = Modifier.testTag("pro")) {
                        Icon(
                            if (proUnlocked) Icons.Filled.CheckCircle else Icons.Filled.Star,
                            contentDescription = stringResource(R.string.pro_title),
                        )
                    }
                },
            )
        },
        floatingActionButton = {
            Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(16.dp)) {
                ExtendedFloatingActionButton(
                    onClick = onOpenFolder,
                    icon = { Icon(painterResource(R.drawable.ic_folder), contentDescription = null) },
                    text = { Text(stringResource(R.string.open_folder)) },
                    containerColor = MaterialTheme.colorScheme.secondaryContainer,
                    contentColor = MaterialTheme.colorScheme.onSecondaryContainer,
                )
                ExtendedFloatingActionButton(
                    onClick = onOpenFile,
                    icon = { Icon(Icons.Filled.Add, contentDescription = null) },
                    text = { Text(stringResource(R.string.open_file)) },
                )
            }
        },
        snackbarHost = { SnackbarHost(snackbarHostState) },
    ) { padding ->
        Column(Modifier.fillMaxSize().padding(padding)) {
            if (isLoading) LinearProgressIndicator(Modifier.fillMaxWidth())
            if (recentFiles.isEmpty() && recentFolders.isEmpty()) {
                EmptyHome(Modifier.weight(1f))
            } else {
                LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(bottom = 168.dp)) {
                    if (recentFolders.isNotEmpty()) {
                        item { SectionTitle(stringResource(R.string.recent_folders)) }
                        items(recentFolders, key = { "folder " + it.uri }) { folder ->
                            RecentRow(
                                folder,
                                icon = R.drawable.ic_folder,
                                removeDescription = stringResource(R.string.remove_recent_folder, folder.name),
                                onOpen = { onOpenRecentFolder(folder) },
                                onRemove = { onRemoveRecentFolder(folder) },
                            )
                        }
                    }
                    if (recentFiles.isNotEmpty()) {
                        item { SectionTitle(stringResource(R.string.recent_files)) }
                        items(recentFiles, key = { "file " + it.uri }) { file ->
                            RecentRow(
                                file,
                                icon = R.drawable.ic_file,
                                removeDescription = stringResource(R.string.remove_recent, file.name),
                                onOpen = { onOpenRecent(file) },
                                onRemove = { onRemoveRecent(file) },
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun SectionTitle(text: String) {
    Text(
        text,
        style = MaterialTheme.typography.titleSmall,
        color = MaterialTheme.colorScheme.primary,
        modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 4.dp),
    )
}

@Composable
private fun RecentRow(
    file: RecentFile,
    @DrawableRes icon: Int,
    removeDescription: String,
    onOpen: () -> Unit,
    onRemove: () -> Unit,
) {
    val opened = DateUtils.getRelativeTimeSpanString(
        file.openedAt,
        System.currentTimeMillis(),
        DateUtils.MINUTE_IN_MILLIS,
    ).toString()
    ListItem(
        headlineContent = { Text(file.name, maxLines = 1, overflow = TextOverflow.Ellipsis) },
        supportingContent = { Text(opened) },
        leadingContent = {
            Icon(painterResource(icon), contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
        },
        trailingContent = {
            IconButton(onClick = onRemove) {
                Icon(Icons.Filled.Close, contentDescription = removeDescription)
            }
        },
        modifier = Modifier.clickable(onClick = onOpen),
    )
}

@Composable
private fun EmptyHome(modifier: Modifier = Modifier) {
    Column(
        modifier.fillMaxWidth().padding(32.dp),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(
            stringResource(R.string.home_empty_title),
            style = MaterialTheme.typography.titleMedium,
            textAlign = TextAlign.Center,
            modifier = Modifier.widthIn(max = 420.dp),
        )
        Text(
            stringResource(R.string.home_empty_body),
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center,
            modifier = Modifier.widthIn(max = 420.dp).padding(top = 8.dp),
        )
    }
}
