package agency.kumi.sumi.app.ui

import agency.kumi.sumi.app.R
import agency.kumi.sumi.app.reader.LinkTarget
import agency.kumi.sumi.app.reader.Outline
import agency.kumi.sumi.app.reader.ReaderDocument
import agency.kumi.sumi.compose.SumiDocument
import agency.kumi.sumi.compose.defaultSumiTheme
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Box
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
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import kotlinx.coroutines.launch

/** Windows at least this wide show the outline beside the document instead of in a drawer. */
private const val WIDE_LAYOUT_DP = 840

/**
 * The document being read, with its outline: in a drawer on phones, beside
 * the text on wide screens.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ReaderScreen(
    document: ReaderDocument,
    showBack: Boolean,
    snackbarHostState: SnackbarHostState,
    onBack: () -> Unit,
    onOpenFile: () -> Unit,
    onSavePosition: (ReaderDocument, ULong?) -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    // A new list for each file, so that it starts where the file was left.
    val listState = key(document.identity) { rememberLazyListState(document.initialRow) }
    val drawerState = rememberDrawerState(DrawerValue.Closed)
    val wide = LocalConfiguration.current.screenWidthDp >= WIDE_LAYOUT_DP
    val hasOutline = document.outline.isNotEmpty()
    val currentHeading by remember(document, listState) {
        derivedStateOf { Outline.currentHeading(document.headingRows, listState.firstVisibleItemIndex) }
    }

    fun goTo(row: Int) {
        scope.launch { listState.scrollToItem(row) }
    }

    fun say(text: String) {
        scope.launch { snackbarHostState.showSnackbar(text) }
    }

    fun followLink(url: String) {
        when (val target = LinkTarget.parse(url)) {
            is LinkTarget.Heading -> {
                val row = document.rowForFragment(target.fragment)
                if (row != null) {
                    goTo(row)
                } else {
                    say(context.getString(R.string.heading_not_found, target.fragment))
                }
            }
            is LinkTarget.External -> {
                if (!openExternal(context, target.url)) say(context.getString(R.string.link_no_app))
            }
            is LinkTarget.File -> say(context.getString(R.string.linked_file_unsupported))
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

    val screen: @Composable () -> Unit = {
        Scaffold(
            topBar = {
                ReaderTopBar(
                    title = document.title,
                    showBack = showBack,
                    showOutlineButton = hasOutline && !wide,
                    onBack = onBack,
                    onShowOutline = { scope.launch { drawerState.open() } },
                    onOpenFile = onOpenFile,
                )
            },
            snackbarHost = { SnackbarHost(snackbarHostState) },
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
    onShowOutline: () -> Unit,
    onOpenFile: () -> Unit,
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
    modifier: Modifier = Modifier,
) {
    Box(modifier.fillMaxHeight(), contentAlignment = Alignment.TopCenter) {
        SumiDocument(
            blocks = document.blocks,
            // A comfortable line length on tablets.
            modifier = Modifier.widthIn(max = 760.dp).fillMaxSize().testTag("document"),
            theme = defaultSumiTheme(),
            state = listState,
            contentPadding = PaddingValues(start = 20.dp, end = 20.dp, top = top + 12.dp, bottom = bottom + 32.dp),
            onLinkTap = onLinkTap,
            imageContent = { image, imageModifier -> DocumentImage(image, imageModifier) },
        )
    }
}

/** Opens a web, mail or other link in the app that handles it. Returns `false` when there is none. */
private fun openExternal(context: Context, url: String): Boolean = try {
    context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
    true
} catch (e: ActivityNotFoundException) {
    false
}

