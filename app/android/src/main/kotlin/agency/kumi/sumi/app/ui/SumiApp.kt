package agency.kumi.sumi.app.ui

import agency.kumi.sumi.app.ReaderViewModel
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext

/**
 * The types the file picker offers. Many apps report Markdown files as
 * `application/octet-stream`, so those are offered too.
 */
val pickerTypes = arrayOf("text/*", "application/octet-stream")

/** The app: the home screen with recent files, or the document being read. */
@Composable
fun SumiApp(viewModel: ReaderViewModel) {
    AppTheme {
        val context = LocalContext.current
        val snackbarHostState = remember { SnackbarHostState() }
        val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
            if (uri != null) viewModel.openPicked(uri)
        }
        val openFile = { picker.launch(pickerTypes) }

        val message = viewModel.message
        var shownMessage by rememberSaveable { mutableLongStateOf(0L) }
        LaunchedEffect(message) {
            if (message != null && message.id != shownMessage) {
                shownMessage = message.id
                snackbarHostState.showSnackbar(context.getString(message.text))
            }
        }

        val document = viewModel.document
        if (document == null) {
            HomeScreen(
                recentFiles = viewModel.recentFiles,
                isLoading = viewModel.isLoading,
                snackbarHostState = snackbarHostState,
                onOpenFile = openFile,
                onOpenRecent = viewModel::openRecent,
                onRemoveRecent = viewModel::removeRecent,
            )
        } else {
            ReaderScreen(
                document = document,
                showBack = !viewModel.openedFromOtherApp,
                snackbarHostState = snackbarHostState,
                onBack = viewModel::close,
                onOpenFile = openFile,
                onSavePosition = viewModel::savePosition,
            )
        }
    }
}
