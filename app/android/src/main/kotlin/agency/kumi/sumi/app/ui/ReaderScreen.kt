package agency.kumi.sumi.app.ui

import agency.kumi.sumi.app.R
import agency.kumi.sumi.app.reader.DocumentFind
import agency.kumi.sumi.app.reader.FileLinkResult
import agency.kumi.sumi.app.reader.FindPosition
import agency.kumi.sumi.app.reader.LinkTarget
import agency.kumi.sumi.app.reader.LocalImages
import agency.kumi.sumi.app.reader.Outline
import agency.kumi.sumi.app.reader.ReaderDocument
import agency.kumi.sumi.compose.SumiDocument
import agency.kumi.sumi.compose.SumiFindHighlights
import agency.kumi.sumi.compose.SumiFindResult
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.view.KeyEvent
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.List
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.DrawerState
import androidx.compose.material3.DrawerValue
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalDrawerSheet
import androidx.compose.material3.ModalNavigationDrawer
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.VerticalDivider
import androidx.compose.material3.rememberDrawerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.core.view.ViewCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Windows at least this wide show the outline beside the document instead of in a drawer. */
const val WIDE_LAYOUT_DP = 840

/**
 * The document being read, with its outline: in a drawer on phones, beside
 * the text on wide screens ([outlineBeside]).
 *
 * [onFileLink] follows links to other files; [localImages] shows images
 * next to the document in an opened folder.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ReaderScreen(
    document: ReaderDocument,
    showBack: Boolean,
    snackbarHostState: SnackbarHostState?,
    onBack: () -> Unit,
    onOpenFile: () -> Unit,
    onOpenFolder: () -> Unit,
    onSavePosition: (ReaderDocument, ULong?) -> Unit,
    onFileLink: (LinkTarget.File) -> FileLinkResult = { FileLinkResult.UNSUPPORTED },
    localImages: LocalImages? = null,
    tabs: ReaderTabs? = null,
    outlineBeside: Boolean = LocalConfiguration.current.screenWidthDp >= WIDE_LAYOUT_DP,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    // A new list for each file, so that it starts where the file was left.
    val listState = key(document.identity) { rememberLazyListState(document.initialRow) }
    // A search result in the file already shown moves the list there.
    LaunchedEffect(document.jump) {
        if (document.jump != null && listState.firstVisibleItemIndex != document.initialRow) {
            listState.scrollToItem(document.initialRow)
        }
    }
    val drawerState = rememberDrawerState(DrawerValue.Closed)
    val wide = outlineBeside
    val hasOutline = document.outline.isNotEmpty()
    val currentHeading by remember(document, listState) {
        derivedStateOf { Outline.currentHeading(document.headingRows, listState.firstVisibleItemIndex) }
    }

    // Find in the document: a new find for each file, kept when it is read again.
    val find = rememberSaveable(document.identity, saver = DocumentFind.Saver) { DocumentFind() }
    val focusManager = LocalFocusManager.current
    val closeFind = {
        focusManager.clearFocus()
        find.close()
    }
    LaunchedEffect(document, find, find.isOpen, find.query) {
        val query = find.query
        if (!find.isOpen || query.isEmpty()) {
            find.show(query, SumiFindResult.Empty, FindPosition(0))
            return@LaunchedEffect
        }
        val result = withContext(Dispatchers.Default) { document.findIndex.find(query) }
        // Go on from the match being shown, or else from the text being read.
        val from = find.current?.let { FindPosition(it) } ?: FindPosition(listState.firstVisibleItemIndex)
        find.show(query, result, from)
    }
    val findHighlights: SumiFindHighlights? = remember(find.isOpen, find.result, find.currentIndex, find.revealId) {
        find.highlights()
    }
    FindShortcuts(find, onClose = closeFind)

    fun goTo(row: Int) {
        scope.launch { listState.scrollToItem(row) }
    }

    fun say(text: String) {
        val host = snackbarHostState ?: return
        scope.launch { host.showSnackbar(text) }
    }

    fun goToHeading(fragment: String) {
        val row = document.rowForFragment(fragment)
        if (row != null) {
            goTo(row)
        } else {
            say(context.getString(R.string.heading_not_found, fragment))
        }
    }

    fun followLink(url: String) {
        when (val target = LinkTarget.parse(url)) {
            is LinkTarget.Heading -> goToHeading(target.fragment)
            is LinkTarget.External -> {
                if (!openExternal(context, target.url)) say(context.getString(R.string.link_no_app))
            }
            is LinkTarget.File -> when (onFileLink(target)) {
                FileLinkResult.OPENED -> Unit
                FileLinkResult.SAME_FILE -> target.fragment?.let(::goToHeading)
                FileLinkResult.NOT_FOUND -> say(context.getString(R.string.linked_file_not_found, target.path))
                FileLinkResult.NOT_MARKDOWN -> say(context.getString(R.string.linked_file_not_markdown))
                FileLinkResult.UNSUPPORTED -> say(context.getString(R.string.linked_file_unsupported))
            }
            null -> Unit
        }
    }

    // Remember where the file was being read when the app goes to the
    // background and when another file replaces it.
    LifecycleEventEffect(Lifecycle.Event.ON_STOP) {
        onSavePosition(document, document.blockAt(listState.firstVisibleItemIndex))
    }
    DisposableEffect(document, listState) {
        onDispose { onSavePosition(document, document.blockAt(listState.firstVisibleItemIndex)) }
    }

    BackHandler(enabled = showBack, onBack = onBack)
    BackHandler(enabled = drawerState.isOpen) { scope.launch { drawerState.close() } }
    BackHandler(enabled = find.isOpen, onBack = closeFind)

    val outline: @Composable (Modifier) -> Unit = { modifier ->
        OutlineList(
            entries = document.outline,
            current = currentHeading,
            onSelect = { entry ->
                // Move first, then close the drawer over the heading.
                scope.launch {
                    listState.scrollToItem(entry.row)
                    drawerState.close()
                }
            },
            modifier = modifier,
        )
    }

    val export = LocalDocumentExport.current
    val newWindow = LocalOpenInNewWindow.current
    val screen: @Composable () -> Unit = {
        Scaffold(
            topBar = {
                if (find.isOpen) {
                    FindBar(find, onClose = closeFind)
                } else {
                    Column {
                        ReaderTopBar(
                            title = document.title,
                            showBack = showBack,
                            showOutlineButton = hasOutline && !wide,
                            onBack = onBack,
                            onFind = find::open,
                            onShowOutline = { scope.launch { drawerState.open() } },
                            onOpenFile = onOpenFile,
                            onOpenFolder = onOpenFolder,
                            onExportHtml = export?.let { { it.exportHtml(document) } },
                            onPrint = export?.let { { it.print(document) } },
                            onThemes = LocalOpenThemes.current,
                            onNewWindow = newWindow?.takeIf { document.key != null }?.let { { it(document) } },
                        )
                        if (tabs != null) ReaderTabRow(tabs, document)
                    }
                }
            },
            snackbarHost = { if (snackbarHostState != null) SnackbarHost(snackbarHostState) },
        ) { padding ->
            val direction = LocalLayoutDirection.current
            Row(
                Modifier
                    .fillMaxSize()
                    .padding(start = padding.calculateStartPadding(direction), end = padding.calculateEndPadding(direction)),
            ) {
                if (wide && hasOutline) {
                    outline(Modifier.width(300.dp).fillMaxHeight().padding(top = padding.calculateTopPadding()))
                    VerticalDivider(Modifier.padding(top = padding.calculateTopPadding()))
                }
                DocumentBody(
                    document = document,
                    listState = listState,
                    top = padding.calculateTopPadding(),
                    bottom = padding.calculateBottomPadding(),
                    onLinkTap = ::followLink,
                    findHighlights = findHighlights,
                    localImages = localImages,
                    modifier = Modifier.weight(1f),
                )
            }
        }
    }

    if (wide || !hasOutline) {
        screen()
    } else {
        OutlineDrawer(drawerState, drawerContent = { outline(Modifier.fillMaxHeight()) }, content = screen)
    }
}

@Composable
private fun OutlineDrawer(
    drawerState: DrawerState,
    drawerContent: @Composable () -> Unit,
    content: @Composable () -> Unit,
) {
    ModalNavigationDrawer(
        drawerContent = { ModalDrawerSheet { drawerContent() } },
        drawerState = drawerState,
        // Swipes stay with the document (code blocks and tables scroll
        // sideways); the drawer opens from its button.
        gesturesEnabled = drawerState.isOpen,
        content = content,
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ReaderTopBar(
    title: String,
    showBack: Boolean,
    showOutlineButton: Boolean,
    onBack: () -> Unit,
    onFind: () -> Unit,
    onShowOutline: () -> Unit,
    onOpenFile: () -> Unit,
    onOpenFolder: () -> Unit,
    onExportHtml: (() -> Unit)?,
    onPrint: (() -> Unit)?,
    onThemes: (() -> Unit)?,
    onNewWindow: (() -> Unit)?,
) {
    var menuOpen by remember { mutableStateOf(false) }
    TopAppBar(
        title = { Text(title, maxLines = 1, overflow = TextOverflow.Ellipsis) },
        navigationIcon = {
            if (showBack) {
                IconButton(onClick = onBack) {
                    Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = stringResource(R.string.back))
                }
            }
        },
        actions = {
            IconButton(onClick = onFind) {
                Icon(Icons.Filled.Search, contentDescription = stringResource(R.string.find))
            }
            if (showOutlineButton) {
                IconButton(onClick = onShowOutline) {
                    Icon(Icons.AutoMirrored.Filled.List, contentDescription = stringResource(R.string.contents))
                }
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
                    if (onExportHtml != null) {
                        DropdownMenuItem(
                            text = { Text(stringResource(R.string.export_html)) },
                            onClick = {
                                menuOpen = false
                                onExportHtml()
                            },
                        )
                    }
                    if (onPrint != null) {
                        DropdownMenuItem(
                            text = { Text(stringResource(R.string.export_print)) },
                            onClick = {
                                menuOpen = false
                                onPrint()
                            },
                        )
                    }
                    if (onNewWindow != null) {
                        DropdownMenuItem(
                            text = { Text(stringResource(R.string.open_new_window)) },
                            onClick = {
                                menuOpen = false
                                onNewWindow()
                            },
                        )
                    }
                    if (onThemes != null) {
                        DropdownMenuItem(
                            text = { Text(stringResource(R.string.themes_menu)) },
                            onClick = {
                                menuOpen = false
                                onThemes()
                            },
                        )
                    }
                }
            }
        },
    )
}

@Composable
private fun DocumentBody(
    document: ReaderDocument,
    listState: LazyListState,
    top: Dp,
    bottom: Dp,
    onLinkTap: (String) -> Unit,
    findHighlights: SumiFindHighlights?,
    localImages: LocalImages?,
    modifier: Modifier = Modifier,
) {
    // SumiApp Pro: the user's own theme, if one is in use.
    val custom = LocalCustomTheme.current
    val theme = readerTheme(custom)
    val page = readerBackground(custom)
    Box(
        modifier.fillMaxHeight().then(if (page != null) Modifier.background(page) else Modifier),
        contentAlignment = Alignment.TopCenter,
    ) {
        SumiDocument(
            blocks = document.blocks,
            // A comfortable line length on tablets, or the theme's.
            modifier = Modifier.widthIn(max = readerMaxWidth(custom, theme)).fillMaxSize().testTag("document"),
            theme = theme,
            state = listState,
            contentPadding = PaddingValues(start = 20.dp, end = 20.dp, top = top + 12.dp, bottom = bottom + 32.dp),
            onLinkTap = onLinkTap,
            findHighlights = findHighlights,
            imageContent = { image, imageModifier -> DocumentImage(image, imageModifier, localImages) },
        )
    }
}

/**
 * Keyboard shortcuts for find that no text field took: Ctrl-F opens it,
 * Ctrl-G and F3 go to the next match, with Shift to the previous one, and
 * Escape closes it.
 */
@Composable
private fun FindShortcuts(find: DocumentFind, onClose: () -> Unit) {
    val view = LocalView.current
    val close by rememberUpdatedState(onClose)
    DisposableEffect(view, find) {
        val listener = ViewCompat.OnUnhandledKeyEventListenerCompat { _, event ->
            if (event.action != KeyEvent.ACTION_DOWN) return@OnUnhandledKeyEventListenerCompat false
            when {
                event.keyCode == KeyEvent.KEYCODE_F && event.isCtrlPressed -> find.open()
                (event.keyCode == KeyEvent.KEYCODE_G && event.isCtrlPressed) ||
                    event.keyCode == KeyEvent.KEYCODE_F3 -> {
                    if (!find.isOpen) return@OnUnhandledKeyEventListenerCompat false
                    if (event.isShiftPressed) find.previous() else find.next()
                }
                event.keyCode == KeyEvent.KEYCODE_ESCAPE && find.isOpen -> close()
                else -> return@OnUnhandledKeyEventListenerCompat false
            }
            true
        }
        ViewCompat.addOnUnhandledKeyEventListener(view, listener)
        onDispose { ViewCompat.removeOnUnhandledKeyEventListener(view, listener) }
    }
}

/** Opens a web, mail or other link in the app that handles it. Returns `false` when there is none. */
private fun openExternal(context: Context, url: String): Boolean = try {
    context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
    true
} catch (e: ActivityNotFoundException) {
    false
}

