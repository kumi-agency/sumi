package agency.kumi.sumi.app.ui

import agency.kumi.sumi.app.R
import agency.kumi.sumi.app.reader.FileLinkResult
import agency.kumi.sumi.app.reader.FolderListing
import agency.kumi.sumi.app.reader.FolderNode
import agency.kumi.sumi.app.reader.FolderPaths
import agency.kumi.sumi.app.reader.FolderRow
import agency.kumi.sumi.app.reader.LinkTarget
import agency.kumi.sumi.app.reader.LocalImages
import agency.kumi.sumi.app.reader.OpenFolder
import agency.kumi.sumi.app.reader.ReaderDocument
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.VerticalDivider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp

/** In a folder, windows at least this wide show the outline of the file beside its text too. */
private const val FOLDER_OUTLINE_BESIDE_DP = 1200

/**
 * A folder being read. On phones its file list is a screen of its own and
 * a file opens over it; Back returns to the list. On wide screens the list
 * stays beside the file being read, and the file read last (or a README)
 * is shown at once.
 */
@Composable
fun FolderScreen(
    folder: OpenFolder,
    selected: String?,
    document: ReaderDocument?,
    isLoading: Boolean,
    snackbarHostState: SnackbarHostState,
    onClose: () -> Unit,
    onSelect: (FolderNode) -> Unit,
    onCloseFile: () -> Unit,
    onRefresh: () -> Unit,
    onOpenFile: () -> Unit,
    onOpenFolder: () -> Unit,
    onSavePosition: (ReaderDocument, ULong?) -> Unit,
    onFileLink: (LinkTarget.File) -> FileLinkResult,
    localImages: LocalImages?,
    search: FolderSearchUi,
) {
    val width = LocalConfiguration.current.screenWidthDp
    val wide = width >= WIDE_LAYOUT_DP
    val listing = folder.listing

    // The folders shown open, by path, kept across rotations and new listings.
    var expandedPaths by rememberSaveable(folder.key) { mutableStateOf(listOf<String>()) }
    val expanded = remember(expandedPaths) { expandedPaths.toSet() }
    val selectedNode = listing.file(selected)
    LaunchedEffect(folder.key, selectedNode?.path) {
        val path = selectedNode?.path ?: return@LaunchedEffect
        val missing = FolderPaths.ancestors(path).filter { it !in expandedPaths }
        if (missing.isNotEmpty()) expandedPaths = expandedPaths + missing
    }
    val toggle = { node: FolderNode ->
        expandedPaths = if (node.path in expandedPaths) expandedPaths - node.path else expandedPaths + node.path
    }

    // Wide screens always show a file: the one read last, or a README.
    val shown = selectedNode ?: listing.defaultFile
    LaunchedEffect(folder.key, wide, shown?.documentId) {
        if (wide && document == null && shown != null) onSelect(shown)
    }

    // Back closes the folder; a file shown over the list, the find bar and
    // the outline drawer handle Back first.
    BackHandler(onBack = onClose)

    val files: @Composable (Modifier, SnackbarHostState?) -> Unit = { modifier, snackbar ->
        FolderFilesPane(
            name = folder.name,
            listing = listing,
            expanded = expanded,
            selected = selected,
            isLoading = isLoading && (!wide || document == null),
            snackbarHostState = snackbar,
            onClose = onClose,
            onToggle = toggle,
            onSelect = onSelect,
            onRefresh = onRefresh,
            onOpenFile = onOpenFile,
            onOpenFolder = onOpenFolder,
            search = search,
            modifier = modifier,
        )
    }

    if (!wide) {
        if (document != null) {
            // A reader of its own for each file, as for files opened on their own.
            key(document.identity) {
                ReaderScreen(
                    document = document,
                    showBack = true,
                    snackbarHostState = snackbarHostState,
                    onBack = onCloseFile,
                    onOpenFile = onOpenFile,
                    onOpenFolder = onOpenFolder,
                    onSavePosition = onSavePosition,
                    onFileLink = onFileLink,
                    localImages = localImages,
                    outlineBeside = false,
                )
            }
        } else {
            files(Modifier.fillMaxSize(), snackbarHostState)
        }
        return
    }

    Row(Modifier.fillMaxSize()) {
        files(Modifier.width(320.dp).fillMaxHeight(), null)
        VerticalDivider()
        Box(Modifier.weight(1f).fillMaxHeight()) {
            if (document != null) {
                key(document.identity) {
                    ReaderScreen(
                        document = document,
                        showBack = false,
                        snackbarHostState = snackbarHostState,
                        onBack = onClose,
                        onOpenFile = onOpenFile,
                        onOpenFolder = onOpenFolder,
                        onSavePosition = onSavePosition,
                        onFileLink = onFileLink,
                        localImages = localImages,
                        outlineBeside = width >= FOLDER_OUTLINE_BESIDE_DP,
                    )
                }
            } else {
                Scaffold(snackbarHost = { SnackbarHost(snackbarHostState) }) { padding ->
                    Box(Modifier.fillMaxSize().padding(padding), contentAlignment = Alignment.Center) {
                        if (isLoading) {
                            LinearProgressIndicator(Modifier.align(Alignment.TopCenter).fillMaxWidth())
                        } else if (listing.nodes.isNotEmpty()) {
                            Hint(stringResource(R.string.folder_choose_file))
                        }
                    }
                }
            }
        }
    }
}

/** The folder's name over its file list, with Back, List again and the open menu. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun FolderFilesPane(
    name: String,
    listing: FolderListing,
    expanded: Set<String>,
    selected: String?,
    isLoading: Boolean,
    snackbarHostState: SnackbarHostState?,
    onClose: () -> Unit,
    onToggle: (FolderNode) -> Unit,
    onSelect: (FolderNode) -> Unit,
    onRefresh: () -> Unit,
    onOpenFile: () -> Unit,
    onOpenFolder: () -> Unit,
    search: FolderSearchUi,
    modifier: Modifier = Modifier,
) {
    var menuOpen by remember { mutableStateOf(false) }
    val searching = search.isOpen
    BackHandler(enabled = searching, onBack = search.onClose)
    Scaffold(
        modifier = modifier,
        topBar = {
            if (searching) {
                TopAppBar(
                    title = { FolderSearchField(search) },
                    navigationIcon = {
                        IconButton(onClick = search.onClose) {
                            Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = stringResource(R.string.search_close))
                        }
                    },
                )
            } else {
                TopAppBar(
                    title = { Text(name, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                    navigationIcon = {
                        IconButton(onClick = onClose) {
                            Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = stringResource(R.string.close_folder))
                        }
                    },
                    actions = {
                        IconButton(onClick = search.onOpen, modifier = Modifier.testTag("search-folder")) {
                            Icon(Icons.Filled.Search, contentDescription = stringResource(R.string.search_folder))
                        }
                        IconButton(onClick = onRefresh) {
                            Icon(Icons.Filled.Refresh, contentDescription = stringResource(R.string.refresh_folder))
                        }
                        Box {
                            IconButton(onClick = { menuOpen = true }) {
                                Icon(Icons.Filled.MoreVert, contentDescription = stringResource(R.string.more_options))
                            }
                            DropdownMenu(expanded = menuOpen, onDismissRequest = { menuOpen = false }) {
                                DropdownMenuItem(
                                    text = { Text(stringResource(R.string.open_file_menu)) },
                                    onClick = {
                                        menuOpen = false
                                        onOpenFile()
                                    },
                                )
                                DropdownMenuItem(
                                    text = { Text(stringResource(R.string.open_folder_menu)) },
                                    onClick = {
                                        menuOpen = false
                                        onOpenFolder()
                                    },
                                )
                            }
                        }
                    },
                )
            }
        },
        snackbarHost = { if (snackbarHostState != null) SnackbarHost(snackbarHostState) },
    ) { padding ->
        Column(Modifier.fillMaxSize().padding(padding)) {
            if (isLoading) LinearProgressIndicator(Modifier.fillMaxWidth())
            if (searching && search.isActive) {
                FolderSearchResults(search, Modifier.weight(1f))
            } else if (listing.nodes.isEmpty()) {
                if (!isLoading) {
                    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                        Hint(stringResource(R.string.folder_empty))
                    }
                }
            } else {
                FileTree(
                    listing = listing,
                    expanded = expanded,
                    selected = selected,
                    onToggle = onToggle,
                    onSelect = onSelect,
                    modifier = Modifier.weight(1f),
                )
            }
        }
    }
}

/**
 * The Markdown files of a folder, as a tree: tap a folder to open or close
 * it, a file to read it. The file being read is marked. Rows are tagged
 * `folder-row-<path>` for tests.
 */
@Composable
fun FileTree(
    listing: FolderListing,
    expanded: Set<String>,
    selected: String?,
    onToggle: (FolderNode) -> Unit,
    onSelect: (FolderNode) -> Unit,
    modifier: Modifier = Modifier,
) {
    val rows = remember(listing, expanded) { listing.rows(expanded) }
    LazyColumn(modifier.testTag("file-tree"), contentPadding = PaddingValues(vertical = 8.dp)) {
        items(rows, key = { it.node.documentId }) { row ->
            FileTreeRow(row, isSelected = !row.node.isFolder && row.node.documentId == selected, onToggle, onSelect)
        }
        if (listing.truncated) {
            item {
                Text(
                    stringResource(R.string.folder_truncated, FolderListing.LIMIT),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(horizontal = 24.dp, vertical = 12.dp),
                )
            }
        }
    }
}

@Composable
private fun FileTreeRow(
    row: FolderRow,
    isSelected: Boolean,
    onToggle: (FolderNode) -> Unit,
    onSelect: (FolderNode) -> Unit,
) {
    val node = row.node
    val colors = MaterialTheme.colorScheme
    val state = if (node.isFolder) {
        stringResource(if (row.isExpanded) R.string.folder_expanded else R.string.folder_collapsed)
    } else {
        null
    }
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 12.dp)
            .clip(RoundedCornerShape(24.dp))
            .background(if (isSelected) colors.secondaryContainer else Color.Transparent)
            .clickable { if (node.isFolder) onToggle(node) else onSelect(node) }
            .semantics {
                selected = isSelected
                if (state != null) stateDescription = state
            }
            .testTag("folder-row-${node.path}")
            .padding(start = 8.dp + 20.dp * row.depth, end = 12.dp, top = 10.dp, bottom = 10.dp),
    ) {
        if (node.isFolder) {
            Icon(
                if (row.isExpanded) Icons.Filled.KeyboardArrowDown else Icons.AutoMirrored.Filled.KeyboardArrowRight,
                contentDescription = null,
                tint = colors.onSurfaceVariant,
                modifier = Modifier.size(20.dp),
            )
        } else {
            Spacer(Modifier.size(20.dp))
        }
        Icon(
            painterResource(if (node.isFolder) R.drawable.ic_folder else R.drawable.ic_file),
            contentDescription = null,
            tint = if (isSelected) colors.onSecondaryContainer else colors.onSurfaceVariant,
            modifier = Modifier.padding(start = 4.dp, end = 12.dp).size(20.dp),
        )
        Text(
            node.name,
            style = MaterialTheme.typography.bodyLarge,
            color = if (isSelected) colors.onSecondaryContainer else colors.onSurface,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun Hint(text: String) {
    Column(
        Modifier.fillMaxWidth().padding(32.dp),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(
            text,
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center,
            modifier = Modifier.widthIn(max = 420.dp),
        )
    }
}
