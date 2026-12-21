package agency.kumi.sumi.app.ui

import agency.kumi.sumi.app.ReaderViewModel
import agency.kumi.sumi.app.pro.ProStore
import agency.kumi.sumi.app.reader.ReaderDocument
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext

/**
 * The types the file picker offers. Many apps report Markdown files as
 * `application/octet-stream`, so those are offered too.
 */
val pickerTypes = arrayOf("text/*", "application/octet-stream")

/**
 * The app: the home screen with recent files and folders, a folder, or the
 * document being read; and the SumiApp Pro screen over them when it is
 * open.
 */
@Composable
fun SumiApp(viewModel: ReaderViewModel, pro: ProStore) {
    AppTheme {
        val context = LocalContext.current
        val themes = remember(context) { ThemeLibrary.get(context) }
        var showsPro by rememberSaveable { mutableStateOf(false) }
        var showsThemes by rememberSaveable { mutableStateOf(false) }
        if (showsPro) {
            BackHandler { showsPro = false }
            ProScreen(pro, onBack = { showsPro = false })
            return@AppTheme
        }
        // SumiApp Pro: the user's own themes, from the reader's menu. Pro
        // opens over them and goes back to them.
        if (showsThemes) {
            BackHandler { showsThemes = false }
            ThemesScreen(
                library = themes,
                proUnlocked = pro.isUnlocked,
                onShowPro = { showsPro = true },
                onBack = { showsThemes = false },
            )
            return@AppTheme
        }

        val snackbarHostState = remember { SnackbarHostState() }
        val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
            if (uri != null) viewModel.openPicked(uri)
        }
        val openFile = { picker.launch(pickerTypes) }
        val folderPicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri ->
            if (uri != null) viewModel.openPickedFolder(uri)
        }
        val openFolder = { folderPicker.launch(null) }

        // SumiApp Pro: export the document being read. Without Pro the Pro
        // screen says what Pro adds instead.
        val htmlSaver = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("text/html")) { uri ->
            // The document being read is the one the menu was opened on.
            val document = viewModel.document
            if (uri != null && document != null) viewModel.exportHtml(document, uri)
        }
        val export = remember(pro, context) {
            DocumentExport(
                exportHtml = { document ->
                    if (pro.isUnlocked) {
                        htmlSaver.launch(exportFileName(document.title, "html"))
                    } else {
                        showsPro = true
                    }
                },
                print = { document -> if (pro.isUnlocked) DocumentPrinter.print(context, document) else showsPro = true },
            )
        }

        // Buying Pro while a search is typed shows its results.
        LaunchedEffect(pro.isUnlocked) { viewModel.searchAgain() }
        // SumiApp Pro: files open in tabs.
        LaunchedEffect(pro.isUnlocked) { viewModel.tabsEnabled = pro.isUnlocked }
        val newWindow: (ReaderDocument) -> Unit = remember(pro, context) {
            { document -> if (pro.isUnlocked) openInNewWindow(context, document) else showsPro = true }
        }

        val message = viewModel.message
        var shownMessage by rememberSaveable { mutableLongStateOf(0L) }
        LaunchedEffect(message) {
            if (message != null && message.id != shownMessage) {
                shownMessage = message.id
                snackbarHostState.showSnackbar(context.getString(message.text))
            }
        }

        val document = viewModel.document
        val folder = viewModel.folder
        CompositionLocalProvider(
            LocalDocumentExport provides export,
            LocalOpenThemes provides { showsThemes = true },
            LocalCustomTheme provides themes.active(pro.isUnlocked),
            LocalOpenInNewWindow provides newWindow,
        ) {
            when {
                folder != null -> FolderScreen(
                    folder = folder,
                    selected = viewModel.folderFile,
                    document = document,
                    isLoading = viewModel.isLoading,
                    snackbarHostState = snackbarHostState,
                    onClose = viewModel::closeFolder,
                    onSelect = { viewModel.openFolderFile(it) },
                    onCloseFile = viewModel::close,
                    onRefresh = viewModel::refreshFolder,
                    onOpenFile = openFile,
                    onOpenFolder = openFolder,
                    onSavePosition = viewModel::savePosition,
                    onFileLink = viewModel::openLinkedFile,
                    localImages = remember(document, folder) { document?.let(viewModel::localImages) },
                    search = FolderSearchUi(
                        isOpen = viewModel.isSearchOpen,
                        query = viewModel.searchQuery,
                        results = viewModel.searchResults,
                        matchCount = viewModel.searchMatchCount,
                        isSearching = viewModel.isSearching,
                        proUnlocked = pro.isUnlocked,
                        onQueryChange = viewModel::search,
                        onOpenHit = viewModel::openSearchHit,
                        onShowPro = { showsPro = true },
                        onOpen = viewModel::openSearch,
                        onClose = viewModel::closeSearch,
                    ),
                )
                document == null -> HomeScreen(
                    recentFiles = viewModel.recentFiles,
                    recentFolders = viewModel.recentFolders,
                    isLoading = viewModel.isLoading,
                    snackbarHostState = snackbarHostState,
                    onOpenFile = openFile,
                    onOpenFolder = openFolder,
                    onOpenRecent = viewModel::openRecent,
                    onRemoveRecent = viewModel::removeRecent,
                    onOpenRecentFolder = viewModel::openRecentFolder,
                    onRemoveRecentFolder = viewModel::removeRecentFolder,
                    proUnlocked = pro.isUnlocked,
                    onOpenPro = { showsPro = true },
                )
                // A reader of its own for each file; a file read again keeps its reader.
                else -> key(document.identity) {
                    ReaderScreen(
                        document = document,
                        showBack = !viewModel.openedFromOtherApp,
                        snackbarHostState = snackbarHostState,
                        onBack = viewModel::close,
                        onOpenFile = openFile,
                        onOpenFolder = openFolder,
                        onSavePosition = viewModel::savePosition,
                        tabs = ReaderTabs(viewModel.tabs, onSelect = viewModel::selectTab, onClose = viewModel::closeTab),
                    )
                }
            }
        }
    }
}
