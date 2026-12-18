package agency.kumi.sumi.app

import agency.kumi.sumi.app.reader.DocumentLoader
import agency.kumi.sumi.app.reader.DocumentLoader.Failure
import agency.kumi.sumi.app.reader.DocumentLoader.LoadException
import agency.kumi.sumi.app.reader.OpenRequest
import agency.kumi.sumi.app.reader.ReaderDocument
import agency.kumi.sumi.app.reader.ReadingPositions
import agency.kumi.sumi.app.reader.RecentFile
import agency.kumi.sumi.app.reader.RecentFiles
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
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** A short message for the user, shown once. */
data class ReaderMessage(@StringRes val text: Int, val id: Long)

/**
 * The reader's state: the document being read, if any, and the recent
 * files. It outlives configuration changes; after the process is stopped the
 * open file is read again from its URI.
 */
class ReaderViewModel(application: Application, private val savedState: SavedStateHandle) :
    AndroidViewModel(application) {
    private val resolver = application.contentResolver
    private val prefs = application.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    private val recents = RecentFiles(prefs)
    private val positions = ReadingPositions(prefs)
    private val loader = DocumentLoader(resolver)
    private val untitled = application.getString(R.string.untitled)
    private val sharedText = application.getString(R.string.shared_text)

    var recentFiles: List<RecentFile> by mutableStateOf(recents.list())
        private set

    /** The document being read, or `null` on the home screen. */
    var document: ReaderDocument? by mutableStateOf(null)
        private set

    /** Whether a file is being read. */
    var isLoading: Boolean by mutableStateOf(false)
        private set

    /** Whether the document came from another app, so Back returns there. */
    var openedFromOtherApp: Boolean by mutableStateOf(savedState.get<Boolean>(KEY_FROM_OTHER_APP) ?: false)
        private set

    var message: ReaderMessage? by mutableStateOf(null)
        private set

    private var started = false
    private var loadJob: Job? = null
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
        when {
            restored && savedUri != null -> load(Uri.parse(savedUri), addToRecents = false, fromRecents = false)
            request != null -> open(request, fromOtherApp = true)
        }
    }

    /** Opens what another app asked for. */
    fun open(request: OpenRequest, fromOtherApp: Boolean) {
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
        setFromOtherApp(false)
        keepAccess(uri)
        load(uri, addToRecents = true, fromRecents = false)
    }

    fun openRecent(file: RecentFile) {
        setFromOtherApp(false)
        load(Uri.parse(file.uri), addToRecents = true, fromRecents = true)
    }

    fun removeRecent(file: RecentFile) {
        recents.remove(file.uri)
        letGo(file.uri)
        recentFiles = recents.list()
    }

    /** Back to the home screen. */
    fun close() {
        loadJob?.cancel()
        isLoading = false
        document = null
        savedState.remove<String>(KEY_URI)
        setFromOtherApp(false)
    }

    /** Saves where [document] is being read: the block at the top of the screen. */
    fun savePosition(document: ReaderDocument, block: ULong?) {
        val key = document.key ?: return
        positions.setPosition(key, block)
    }

    /** Reads the open file again, for when it changed while the app was in the background. */
    fun reload() {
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
                ReaderDocument.from(key, current.title, file.text)
            }
            if (document === current) document = reloaded
        }
    }

    private fun load(uri: Uri, addToRecents: Boolean, fromRecents: Boolean) {
        loadJob?.cancel()
        isLoading = true
        val key = uri.toString()
        loadJob = viewModelScope.launch {
            try {
                val file = withContext(Dispatchers.IO) { loader.load(uri) }
                val title = file.name ?: untitled
                val saved = positions.position(key)
                val parsed = withContext(Dispatchers.Default) { ReaderDocument.from(key, title, file.text, saved) }
                document = parsed
                savedState[KEY_URI] = key
                if (addToRecents) rememberRecent(RecentFile(key, title, System.currentTimeMillis()))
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
            } catch (e: Exception) {
                show(R.string.error_unreadable)
            } finally {
                if (isActive) isLoading = false
            }
        }
    }

    private fun showText(request: OpenRequest.Text) {
        loadJob?.cancel()
        isLoading = true
        loadJob = viewModelScope.launch {
            try {
                val title = request.title ?: sharedText
                document = withContext(Dispatchers.Default) { ReaderDocument.from(null, title, request.text) }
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
        private const val KEY_FROM_OTHER_APP = "fromOtherApp"
    }
}
