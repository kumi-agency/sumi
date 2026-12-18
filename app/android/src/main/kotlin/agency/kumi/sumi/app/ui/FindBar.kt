package agency.kumi.sumi.app.ui

import agency.kumi.sumi.app.R
import agency.kumi.sumi.app.reader.DocumentFind
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.isShiftPressed
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp

/**
 * The bar that takes the top bar's place while finding in the document:
 * the text to find, which match is shown, and buttons for the previous and
 * next match. Enter and Shift-Enter move between matches, Escape closes it.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun FindBar(find: DocumentFind, onClose: () -> Unit) {
    val focusRequester = remember { FocusRequester() }
    val keyboard = LocalSoftwareKeyboardController.current
    val label = stringResource(R.string.find)
    TopAppBar(
        navigationIcon = {
            IconButton(onClick = onClose) {
                Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = stringResource(R.string.find_close))
            }
        },
        title = {
            BasicTextField(
                value = find.query,
                onValueChange = find::updateQuery,
                singleLine = true,
                textStyle = MaterialTheme.typography.bodyLarge.copy(color = MaterialTheme.colorScheme.onSurface),
                cursorBrush = SolidColor(MaterialTheme.colorScheme.primary),
                // The keyboard's search key hides it, to show the match; Enter
                // on a hardware keyboard goes to the next match.
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                keyboardActions = KeyboardActions(onSearch = { keyboard?.hide() }),
                modifier = Modifier
                    .fillMaxWidth()
                    .focusRequester(focusRequester)
                    .onPreviewKeyEvent { event ->
                        val down = event.type == KeyEventType.KeyDown
                        when (event.key) {
                            Key.Enter, Key.NumPadEnter -> {
                                if (down) {
                                    if (event.isShiftPressed) find.previous() else find.next()
                                }
                                true
                            }
                            Key.Escape -> {
                                if (down) onClose()
                                true
                            }
                            else -> false
                        }
                    }
                    .semantics { contentDescription = label }
                    .testTag("find-field"),
                decorationBox = { field ->
                    Box(contentAlignment = Alignment.CenterStart) {
                        if (find.query.isEmpty()) {
                            Text(
                                label,
                                style = MaterialTheme.typography.bodyLarge,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                        field()
                    }
                },
            )
        },
        actions = {
            if (find.query.isNotEmpty()) FindCount(find)
            val hasMatches = find.matchCount > 0
            IconButton(onClick = find::previous, enabled = hasMatches) {
                Icon(Icons.Filled.KeyboardArrowUp, contentDescription = stringResource(R.string.find_previous))
            }
            IconButton(onClick = find::next, enabled = hasMatches) {
                Icon(Icons.Filled.KeyboardArrowDown, contentDescription = stringResource(R.string.find_next))
            }
        },
    )
    LaunchedEffect(find.focusRequests) { focusRequester.requestFocus() }
}

/** Which match is shown, as "3/12", read out as "Match 3 of 12". */
@Composable
private fun FindCount(find: DocumentFind) {
    val count = find.matchCount
    val position = find.currentIndex + 1
    val more = !find.result.complete
    val shown = when {
        count == 0 -> stringResource(R.string.find_count, 0, 0)
        more -> stringResource(R.string.find_count_more, position, count)
        else -> stringResource(R.string.find_count, position, count)
    }
    val spoken = when {
        count == 0 -> stringResource(R.string.find_no_matches)
        more -> stringResource(R.string.find_count_description_more, position, count)
        else -> stringResource(R.string.find_count_description, position, count)
    }
    Text(
        shown,
        style = MaterialTheme.typography.bodyMedium,
        color = if (count == 0) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier
            .padding(horizontal = 8.dp)
            .semantics {
                contentDescription = spoken
                liveRegion = LiveRegionMode.Polite
            }
            .testTag("find-count"),
    )
}
