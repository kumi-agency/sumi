package agency.kumi.sumi.app

import agency.kumi.sumi.app.pro.ProStore
import agency.kumi.sumi.app.reader.DocumentLoader
import agency.kumi.sumi.app.reader.DocumentLoader.Failure
import agency.kumi.sumi.app.reader.DocumentLoader.LoadException
import agency.kumi.sumi.app.reader.FileLinkResult
import agency.kumi.sumi.app.reader.FileSearchResult
import agency.kumi.sumi.app.reader.FolderLoader
import agency.kumi.sumi.app.reader.FolderNode
import agency.kumi.sumi.app.reader.FolderPaths
import agency.kumi.sumi.app.reader.FolderSearch
import agency.kumi.sumi.app.reader.FolderSearcher
import agency.kumi.sumi.app.reader.FolderSelections
import agency.kumi.sumi.app.reader.LinkTarget
import agency.kumi.sumi.app.reader.LocalImages
import agency.kumi.sumi.app.reader.MarkdownFiles
import agency.kumi.sumi.app.reader.OpenFolder
import agency.kumi.sumi.app.reader.OpenRequest
import agency.kumi.sumi.app.reader.ReaderDocument
import agency.kumi.sumi.app.reader.ReadingPositions
import agency.kumi.sumi.app.reader.RecentFile
import agency.kumi.sumi.app.reader.RecentFiles
import agency.kumi.sumi.app.reader.SearchHit
import agency.kumi.sumi.app.reader.Tabs
import agency.kumi.sumi.ffi.renderHtml
import android.app.Application
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.annotation.StringRes
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** A short message for the user, shown once. */
data class ReaderMessage(@StringRes val text: Int, val id: Long)

/**
 * The reader's state: the folder and the document being read, if any, and
 * the recent files and folders. It outlives configuration changes; after
 * the process is stopped the open folder and file are read again from their
 * URIs.
 */
class ReaderViewModel(application: Application, private val savedState: SavedStateHandle) :
    AndroidViewModel(application) {
    private val resolver = application.contentResolver
    private val prefs = application.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    private val recents = RecentFiles(prefs)
    private val folders = RecentFiles(prefs, limit = 10, key = RecentFiles.FOLDERS)
    private val positions = ReadingPositions(prefs)
    private val selections = FolderSelections(prefs)
    private val loader = DocumentLoader(resolver)
    private val folderLoader = FolderLoader(resolver)
    private val untitled = application.getString(R.string.untitled)
    private val sharedText = application.getString(R.string.shared_text)

    var recentFiles: List<RecentFile> by mutableStateOf(recents.list())
        private set

    var recentFolders: List<RecentFile> by mutableStateOf(folders.list())
        private set

    /** The folder being read, or `null`. */
    var folder: OpenFolder? by mutableStateOf(null)
        private set

    /**
     * The document id of the file of [folder] being read or last read
     * there, which the file list marks; `null` when none was.
     */
    var folderFile: String? by mutableStateOf(null)
        private set

    /** The document being read, or `null` on the home screen and in a folder's file list. */
    var document: ReaderDocument? by mutableStateOf(null)
        private set

    /**
     * SumiApp Pro: the files open in tabs, in order, with [document] among
     * them. Empty without Pro and in a folder, which has its own list.
     */
    var tabs: List<ReaderDocument> by mutableStateOf(emptyList())
        private set

    /**
     * Whether files open in tabs (SumiApp Pro): opening a file then keeps
     * the one before in a tab. Without Pro a file takes the place of the
     * one before, and only the file being read is kept.
     */
    var tabsEnabled: Boolean = false
        set(value) {
            field = value
            if (!value) tabs = emptyList()
        }

    /** Whether a file or a folder is being read. */
    var isLoading: Boolean by mutableStateOf(false)
        private set

    /** Whether the document came from another app, so Back returns there. */
    var openedFromOtherApp: Boolean by mutableStateOf(savedState.get<Boolean>(KEY_FROM_OTHER_APP) ?: false)
        private set

    var message: ReaderMessage? by mutableStateOf(null)
        private set

    /**
     * Whether the folder's search field is open (SumiApp Pro). It stays
     * open while a result is read over the list, until it is closed.
     */
    var isSearchOpen: Boolean by mutableStateOf(false)
        private set

    /** What is typed in the folder's search field. */
    var searchQuery: String by mutableStateOf("")
        private set

    /** The files of the open folder that have the query, in the order of the list. */
    var searchResults: List<FileSearchResult> by mutableStateOf(emptyList())
        private set

    /** The number of matches in all files, up to [FolderSearch.TOTAL_LIMIT]. */
    var searchMatchCount: Int by mutableStateOf(0)
        private set

    var isSearching: Boolean by mutableStateOf(false)
        private set

    private val searcher = FolderSearcher(resolver)
    private var searchJob: Job? = null

    private var started = false
    private var loadJob: Job? = null
    private var folderJob: Job? = null
    private var messageCount = 0L

    /**
     * Called by the activity when it is created. [request] is what the
     * launching intent asks for; [restored] is set when the activity comes
     * back from saved state.
     */
    fun start(request: OpenRequest?, restored: Boolean) {
        if (started) return
        started = true
        val savedUri = savedState.get<String>(KEY_URI)
        val savedFolder = savedState.get<String>(KEY_FOLDER)
        when {
            restored && savedFolder != null ->
                openFolder(Uri.parse(savedFolder), fromRecents = false, reopen = savedState.get<String>(KEY_FOLDER_FILE))
            restored && savedUri != null -> load(Uri.parse(savedUri), addToRecents = false, fromRecents = false)
            request != null -> open(request, fromOtherApp = true)
        }
    }

    /** Opens what another app asked for. */
    fun open(request: OpenRequest, fromOtherApp: Boolean) {
        leaveFolder()
        setFromOtherApp(fromOtherApp)
        when (request) {
            is OpenRequest.Document -> {
                keepAccess(request.uri)
                load(request.uri, addToRecents = true, fromRecents = false)
            }
            is OpenRequest.Text -> showText(request)
        }
    }

    /** Opens a file chosen in the system's file picker. */
    fun openPicked(uri: Uri) {
        leaveFolder()
        setFromOtherApp(false)
        keepAccess(uri)
        load(uri, addToRecents = true, fromRecents = false)
    }

    fun openRecent(file: RecentFile) {
        leaveFolder()
        setFromOtherApp(false)
        load(Uri.parse(file.uri), addToRecents = true, fromRecents = true)
    }

    fun removeRecent(file: RecentFile) {
        recents.remove(file.uri)
        letGo(file.uri)
        recentFiles = recents.list()
    }

    /** Opens a folder chosen in the system's folder picker. */
    fun openPickedFolder(uri: Uri) {
        keepAccess(uri)
        openFolder(uri, fromRecents = false, reopen = null)
    }

    fun openRecentFolder(folder: RecentFile) {
        openFolder(Uri.parse(folder.uri), fromRecents = true, reopen = null)
    }

    fun removeRecentFolder(folder: RecentFile) {
        folders.remove(folder.uri)
        letGoFolder(folder.uri)
        recentFolders = folders.list()
    }

    /** Shows a file of the open folder, at the heading of [fragment] if given. */
    fun openFolderFile(node: FolderNode, fragment: String? = null) {
        openFolderFile(node, fragment, block = null)
    }

    /** Shows a file of the open folder at a search hit. */
    fun openSearchHit(node: FolderNode, hit: SearchHit) {
        openFolderFile(node, fragment = null, block = hit.blockId)
    }

    private fun openFolderFile(node: FolderNode, fragment: String?, block: ULong?) {
        val open = folder ?: return
        folderFile = node.documentId
        load(
            open.documentUri(node),
            addToRecents = false,
            fromRecents = false,
            title = node.name,
            path = node.path,
            fragment = fragment,
            block = block,
        )
    }

    /**
     * Searches the open folder for [query] a moment after the last change,
     * so that typing does not start a search for every letter. Without
     * SumiApp Pro nothing is searched; the screen shows what Pro adds.
     */
    fun search(query: String) {
        searchQuery = query
        searchAgain(delayMillis = 250)
    }

    fun openSearch() {
        isSearchOpen = true
    }

    fun closeSearch() {
        clearSearch()
    }

    /** Writes [document] as one HTML page to [uri], a file the user named in the system's save dialog. */
    fun exportHtml(document: ReaderDocument, uri: Uri) {
        viewModelScope.launch {
            val written = try {
                withContext(Dispatchers.IO) {
                    val html = renderHtml(document.markdown, document.title.substringBeforeLast('.').ifBlank { document.title })
                    resolver.openOutputStream(uri, "wt")?.use { it.write(html.toByteArray()) } != null
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                false
            }
            show(if (written) R.string.export_done else R.string.export_failed)
        }
    }

    /** Searches again, after the folder was listed again or Pro was unlocked. */
    fun searchAgain(delayMillis: Long = 0) {
        searchJob?.cancel()
        val open = folder
        val normalized = FolderSearch.normalized(searchQuery)
        if (open == null || normalized == null || !ProStore.get(getApplication()).isUnlocked) {
            searchResults = emptyList()
            searchMatchCount = 0
            isSearching = false
            return
        }
        isSearching = true
        searchJob = viewModelScope.launch {
            if (delayMillis > 0) delay(delayMillis)
            val job = coroutineContext[Job]
            val (results, count) = withContext(Dispatchers.IO) {
                searcher.search(normalized, open) { job?.isActive != false }
            }
            if (!isActive) return@launch
            searchResults = results
            searchMatchCount = count
            isSearching = false
        }
    }

    /** Lists the open folder again, for files that were added, renamed or deleted. */
    fun refreshFolder() {
        val open = folder ?: return
        folderJob?.cancel()
        folderJob = viewModelScope.launch {
            val listed = try {
                withContext(Dispatchers.IO) { folderLoader.load(open.uri, untitled) }
            } catch (e: LoadException) {
                // Keep showing what was listed before.
                return@launch
            }
            if (folder === open && listed.listing != open.listing) {
                folder = listed
                if (searchQuery.isNotEmpty()) searchAgain()
            }
        }
    }

    /**
     * Follows a link from the document being read to another file: a
     * Markdown file of the open folder opens in its place.
     */
    fun openLinkedFile(target: LinkTarget.File): FileLinkResult {
        val open = folder ?: return FileLinkResult.UNSUPPORTED
        val from = document?.path ?: return FileLinkResult.UNSUPPORTED
        if (target.fromFileUrl) return FileLinkResult.UNSUPPORTED
        val path = FolderPaths.resolve(from, target.path) ?: return FileLinkResult.NOT_FOUND
        val node = open.listing.fileAt(path)
            ?: return if (MarkdownFiles.isMarkdown(path)) FileLinkResult.NOT_FOUND else FileLinkResult.NOT_MARKDOWN
        if (node.path == from) return FileLinkResult.SAME_FILE
        openFolderFile(node, target.fragment)
        return FileLinkResult.OPENED
    }

    /** Images next to [document] in the open folder; `null` for a file opened on its own. */
    fun localImages(document: ReaderDocument): LocalImages? {
        val open = folder ?: return null
        val from = document.path ?: return null
        val key = document.key ?: return null
        return LocalImages(key) { url -> imageUri(open, from, url) }
    }

    /**
     * Shows the file of a tab, read again, so that it is up to date and
     * opens where it was left.
     */
    fun selectTab(tab: ReaderDocument) {
        if (tab === document) return
        val key = tab.key
        if (key == null) {
            loadJob?.cancel()
            isLoading = false
            document = tab
            savedState.remove<String>(KEY_URI)
        } else {
            load(Uri.parse(key), addToRecents = false, fromRecents = false)
        }
    }

    /** Closes a tab; closing the one being read shows the tab next to it, or the home screen after the last. */
    fun closeTab(tab: ReaderDocument) {
        if (tab.identity != document?.identity) {
            tabs = tabs.filterNot { it.identity == tab.identity }
            return
        }
        close()
    }

    /**
     * Back to the home screen, or from a file of a folder to the folder's
     * file list. With tabs, the file's tab closes and the tab next to it
     * shows, until the last.
     */
    fun close() {
        val current = document
        val next = current?.let { Tabs.after(tabs, it) }
        tabs = current?.let { closing -> tabs.filterNot { it.identity == closing.identity } } ?: tabs
        if (next != null) {
            selectTab(next)
            return
        }
        tabs = emptyList()
        loadJob?.cancel()
        isLoading = false
        document = null
        savedState.remove<String>(KEY_URI)
        savedState.remove<String>(KEY_FOLDER_FILE)
        setFromOtherApp(false)
    }

    /** Closes the folder, back to the home screen. */
    fun closeFolder() {
        leaveFolder()
        close()
    }

    /** Saves where [document] is being read: the block at the top of the screen. */
    fun savePosition(document: ReaderDocument, block: ULong?) {
        val key = document.key ?: return
        positions.setPosition(key, block)
    }

    /** Reads the open file and folder again, for when they changed while the app was in the background. */
    fun reload() {
        if (folderJob?.isActive != true) refreshFolder()
        val current = document ?: return
        val key = current.key ?: return
        if (isLoading) return
        viewModelScope.launch {
            val file = try {
                withContext(Dispatchers.IO) { loader.load(Uri.parse(key)) }
            } catch (e: LoadException) {
                // Keep showing what was read before.
                return@launch
            }
            if (file.text == current.markdown || document !== current) return@launch
            val reloaded = withContext(Dispatchers.Default) {
                ReaderDocument.from(key, current.title, file.text, path = current.path)
            }
            if (document === current) {
                tabs = tabs.map { if (it === current) reloaded else it }
                document = reloaded
            }
        }
    }

    /**
     * Reads the file [uri]. [title] and [path] are given for a file of the
     * open folder, with the heading of [fragment] when a link leads there.
     */
    private fun load(
        uri: Uri,
        addToRecents: Boolean,
        fromRecents: Boolean,
        title: String? = null,
        path: String? = null,
        fragment: String? = null,
        block: ULong? = null,
    ) {
        loadJob?.cancel()
        isLoading = true
        val key = uri.toString()
        val inFolder = folder
        loadJob = viewModelScope.launch {
            try {
                val file = withContext(Dispatchers.IO) { loader.load(uri) }
                val name = title ?: file.name ?: untitled
                val saved = positions.position(key)
                val parsed = withContext(Dispatchers.Default) {
                    ReaderDocument.from(key, name, file.text, saved, path = path, fragment = fragment, block = block)
                }
                if (inFolder == null) tabs = Tabs.opened(tabs, document, parsed, tabsEnabled)
                document = parsed
                savedState[KEY_URI] = key
                if (inFolder != null) {
                    val id = folderFile
                    savedState[KEY_FOLDER_FILE] = id
                    selections.setFile(inFolder.key, id)
                }
                if (addToRecents) rememberRecent(RecentFile(key, name, System.currentTimeMillis()))
            } catch (e: CancellationException) {
                throw e
            } catch (e: LoadException) {
                show(
                    when (e.failure) {
                        Failure.NOT_FOUND -> R.string.error_not_found
                        Failure.NO_ACCESS -> R.string.error_no_access
                        Failure.TOO_LARGE -> R.string.error_too_large
                        Failure.NOT_TEXT -> R.string.error_not_text
                        Failure.UNREADABLE -> R.string.error_unreadable
                    },
                )
                // A recent file that is gone, or that the app may no longer
                // read, can only be opened again from its own app.
                if (fromRecents && (e.failure == Failure.NOT_FOUND || e.failure == Failure.NO_ACCESS)) {
                    recents.remove(key)
                    letGo(key)
                    recentFiles = recents.list()
                }
                // A file of the folder that is gone: list the folder again.
                if (inFolder != null && e.failure == Failure.NOT_FOUND) refreshFolder()
            } catch (e: Exception) {
                show(R.string.error_unreadable)
            } finally {
                if (isActive) isLoading = false
            }
        }
    }

    /**
     * Lists the folder [tree] and shows it. [reopen] is the file to show
     * again, when the activity comes back from saved state.
     */
    private fun openFolder(tree: Uri, fromRecents: Boolean, reopen: String?) {
        loadJob?.cancel()
        folderJob?.cancel()
        setFromOtherApp(false)
        clearSearch()
        tabs = emptyList()
        document = null
        folder = null
        folderFile = null
        savedState.remove<String>(KEY_URI)
        savedState.remove<String>(KEY_FOLDER_FILE)
        savedState.remove<String>(KEY_FOLDER)
        isLoading = true
        val key = tree.toString()
        folderJob = viewModelScope.launch {
            try {
                val open = withContext(Dispatchers.IO) { folderLoader.load(tree, untitled) }
                folder = open
                savedState[KEY_FOLDER] = key
                for (dropped in folders.add(RecentFile(key, open.name, System.currentTimeMillis()))) letGoFolder(dropped.uri)
                recentFolders = folders.list()
                folderFile = selections.file(key)?.takeIf { open.listing.file(it) != null }
                isLoading = false
                open.listing.file(reopen)?.let { openFolderFile(it) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: LoadException) {
                isLoading = false
                show(
                    when (e.failure) {
                        Failure.NOT_FOUND -> R.string.error_folder_not_found
                        Failure.NO_ACCESS -> R.string.error_folder_no_access
                        else -> R.string.error_folder_unreadable
                    },
                )
                if (fromRecents && (e.failure == Failure.NOT_FOUND || e.failure == Failure.NO_ACCESS)) {
                    folders.remove(key)
                    letGoFolder(key)
                    recentFolders = folders.list()
                }
            } catch (e: Exception) {
                isLoading = false
                show(R.string.error_folder_unreadable)
            }
        }
    }

    /** Forgets the open folder, when a file is opened on its own. */
    private fun clearSearch() {
        isSearchOpen = false
        searchJob?.cancel()
        searchQuery = ""
        searchResults = emptyList()
        searchMatchCount = 0
        isSearching = false
        searcher.clear()
    }

    private fun leaveFolder() {
        clearSearch()
        folderJob?.cancel()
        if (folder == null && savedState.get<String>(KEY_FOLDER) == null) return
        folder = null
        folderFile = null
        document = null
        savedState.remove<String>(KEY_FOLDER)
        savedState.remove<String>(KEY_FOLDER_FILE)
        savedState.remove<String>(KEY_URI)
    }

    /** The content URI of the image [url], written in the file at [from] in [open]. Blocks. */
    private fun imageUri(open: OpenFolder, from: String, url: String): Uri? {
        val target = LinkTarget.parse(url) as? LinkTarget.File ?: return null
        if (target.fromFileUrl) return null
        val path = FolderPaths.resolve(from, target.path) ?: return null
        return open.documentUri(path)
    }

    private fun showText(request: OpenRequest.Text) {
        leaveFolder()
        loadJob?.cancel()
        isLoading = true
        loadJob = viewModelScope.launch {
            try {
                val title = request.title ?: sharedText
                val shared = withContext(Dispatchers.Default) { ReaderDocument.from(null, title, request.text) }
                tabs = Tabs.opened(tabs, document, shared, tabsEnabled)
                document = shared
                savedState.remove<String>(KEY_URI)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                show(R.string.error_unreadable)
            } finally {
                if (isActive) isLoading = false
            }
        }
    }

    private fun rememberRecent(file: RecentFile) {
        for (dropped in recents.add(file)) letGo(dropped.uri)
        recentFiles = recents.list()
    }

    /**
     * Keeps read access to [uri] after the app restarts, where the app that
     * gave the URI allows it (the system file picker always does).
     */
    private fun keepAccess(uri: Uri) {
        try {
            resolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        } catch (e: SecurityException) {
            // Access lasts while the app runs only.
        }
    }

    private fun letGo(uri: String) {
        if (recents.contains(uri)) return
        release(uri)
    }

    private fun letGoFolder(uri: String) {
        // The open folder keeps its access while it is being read.
        if (folders.contains(uri) || folder?.key == uri) return
        release(uri)
    }

    private fun release(uri: String) {
        try {
            resolver.releasePersistableUriPermission(Uri.parse(uri), Intent.FLAG_GRANT_READ_URI_PERMISSION)
        } catch (e: SecurityException) {
            // There was no lasting access to release.
        }
    }

    private fun setFromOtherApp(value: Boolean) {
        openedFromOtherApp = value
        savedState[KEY_FROM_OTHER_APP] = value
    }

    private fun show(@StringRes text: Int) {
        messageCount += 1
        message = ReaderMessage(text, messageCount)
    }

    companion object {
        /** The shared preferences of recent files and reading positions. */
        const val PREFS = "reader"
        private const val KEY_URI = "uri"
        private const val KEY_FOLDER = "folder"
        private const val KEY_FOLDER_FILE = "folderFile"
        private const val KEY_FROM_OTHER_APP = "fromOtherApp"
    }
}
