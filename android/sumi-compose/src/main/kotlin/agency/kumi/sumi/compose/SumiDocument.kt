package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.Block
import agency.kumi.sumi.ffi.CodeToken
import agency.kumi.sumi.ffi.ParseOptions
import agency.kumi.sumi.ffi.parse
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.InlineTextContent
import androidx.compose.foundation.text.selection.DisableSelection
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.Placeholder
import androidx.compose.ui.text.PlaceholderVerticalAlign
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em

/**
 * A lazily laid out Markdown document, for long text.
 *
 * Rows are keyed by block id, so while streaming only the blocks that
 * changed are recomposed. Like any [LazyColumn], it scrolls by itself and
 * must not be placed inside another vertically scrolling container; for a
 * short message in a chat bubble, use [SumiColumn].
 *
 * @param blocks the blocks to show, from `parse(...)` or [SumiStreamState.blocks].
 * @param onLinkTap called with a link's URL; when `null`, links open with the platform URI handler.
 * @param onCodeCopy called by a code block's copy button with the code and its language;
 *   when `null`, the code is copied to the clipboard.
 * @param onTaskToggle called when a task list box is tapped, with the list item's
 *   block id, its position in its list and the new state. The document does not
 *   change by itself: update the Markdown, for example with `setTaskChecked`.
 *   When `null`, task boxes are read only.
 * @param onImageTap called with an image's URL and alternative text when it is
 *   tapped; when `null`, a tap on an image inside a link opens the link.
 * @param imageContent draws an image, for example with an async image loader.
 *   It is given the image and a modifier that handles taps and accessibility.
 *   A paragraph that holds only an image becomes a full-width row; other images
 *   sit in the line as a square one line high. When `null`, images are shown as
 *   their alternative text.
 * @param selectable whether text can be selected.
 */
@Composable
fun SumiDocument(
    blocks: List<Block>,
    modifier: Modifier = Modifier,
    theme: SumiTheme = defaultSumiTheme(),
    state: LazyListState = rememberLazyListState(),
    contentPadding: PaddingValues = PaddingValues(0.dp),
    selectable: Boolean = true,
    onLinkTap: ((String) -> Unit)? = null,
    onCodeCopy: ((code: String, language: String?) -> Unit)? = null,
    onTaskToggle: ((itemId: ULong, index: Int, checked: Boolean) -> Unit)? = null,
    onImageTap: ((url: String, alt: String) -> Unit)? = null,
    imageContent: (@Composable (image: SumiImage, modifier: Modifier) -> Unit)? = null,
) {
    val blockImages = imageContent != null
    val items = remember(blocks, blockImages) { sumiItems(blocks, blockImages) }
    val actions = rememberActions(onLinkTap, onCodeCopy, onTaskToggle, onImageTap, imageContent)
    MaybeSelectable(selectable) {
        LazyColumn(modifier = modifier, state = state, contentPadding = contentPadding) {
            items(items, key = { it.id.toLong() }, contentType = { it.kind.contentType }) { item ->
                SumiItemRow(item, theme, actions)
            }
        }
    }
}

/** Parses [markdown] once per change and shows it with [SumiDocument]. */
@Composable
fun SumiDocument(
    markdown: String,
    modifier: Modifier = Modifier,
    theme: SumiTheme = defaultSumiTheme(),
    options: ParseOptions? = null,
    state: LazyListState = rememberLazyListState(),
    contentPadding: PaddingValues = PaddingValues(0.dp),
    selectable: Boolean = true,
    onLinkTap: ((String) -> Unit)? = null,
    onCodeCopy: ((code: String, language: String?) -> Unit)? = null,
    onTaskToggle: ((itemId: ULong, index: Int, checked: Boolean) -> Unit)? = null,
    onImageTap: ((url: String, alt: String) -> Unit)? = null,
    imageContent: (@Composable (image: SumiImage, modifier: Modifier) -> Unit)? = null,
) {
    val blocks = remember(markdown, options) { parse(markdown, options).blocks }
    SumiDocument(
        blocks, modifier, theme, state, contentPadding, selectable,
        onLinkTap, onCodeCopy, onTaskToggle, onImageTap, imageContent,
    )
}

/**
 * A Markdown document laid out in a plain [Column], for short text such as
 * a chat message. Every block is composed, and one selection can span all
 * of them. It does not scroll by itself, so it can sit inside a scrolling
 * list. Parameters are as for [SumiDocument].
 */
@Composable
fun SumiColumn(
    blocks: List<Block>,
    modifier: Modifier = Modifier,
    theme: SumiTheme = defaultSumiTheme(),
    selectable: Boolean = true,
    onLinkTap: ((String) -> Unit)? = null,
    onCodeCopy: ((code: String, language: String?) -> Unit)? = null,
    onTaskToggle: ((itemId: ULong, index: Int, checked: Boolean) -> Unit)? = null,
    onImageTap: ((url: String, alt: String) -> Unit)? = null,
    imageContent: (@Composable (image: SumiImage, modifier: Modifier) -> Unit)? = null,
) {
    val blockImages = imageContent != null
    val items = remember(blocks, blockImages) { sumiItems(blocks, blockImages) }
    val actions = rememberActions(onLinkTap, onCodeCopy, onTaskToggle, onImageTap, imageContent)
    MaybeSelectable(selectable) {
        Column(modifier) {
            for (item in items) {
                key(item.id) {
                    SumiItemRow(item, theme, actions)
                }
            }
        }
    }
}

/** Parses [markdown] once per change and shows it with [SumiColumn]. */
@Composable
fun SumiColumn(
    markdown: String,
    modifier: Modifier = Modifier,
    theme: SumiTheme = defaultSumiTheme(),
    options: ParseOptions? = null,
    selectable: Boolean = true,
    onLinkTap: ((String) -> Unit)? = null,
    onCodeCopy: ((code: String, language: String?) -> Unit)? = null,
    onTaskToggle: ((itemId: ULong, index: Int, checked: Boolean) -> Unit)? = null,
    onImageTap: ((url: String, alt: String) -> Unit)? = null,
    imageContent: (@Composable (image: SumiImage, modifier: Modifier) -> Unit)? = null,
) {
    val blocks = remember(markdown, options) { parse(markdown, options).blocks }
    SumiColumn(blocks, modifier, theme, selectable, onLinkTap, onCodeCopy, onTaskToggle, onImageTap, imageContent)
}

/**
 * Callbacks with a stable identity, so that rows are not recomposed when the
 * caller passes new lambdas.
 */
private class Actions(
    private val link: State<((String) -> Unit)?>,
    private val copy: State<((String, String?) -> Unit)?>,
    private val task: State<((ULong, Int, Boolean) -> Unit)?>,
    private val imageTap: State<((String, String) -> Unit)?>,
    private val image: State<(@Composable (SumiImage, Modifier) -> Unit)?>,
    private val clipboard: (String) -> Unit,
    private val openUri: (String) -> Unit,
) {
    val hasLinkHandler: Boolean get() = link.value != null
    val tasksEnabled: Boolean get() = task.value != null
    val imageContent: (@Composable (SumiImage, Modifier) -> Unit)? get() = image.value

    fun onLinkTap(url: String) {
        link.value?.invoke(url)
    }

    fun onCodeCopy(code: String, language: String?) {
        copy.value?.invoke(code, language) ?: clipboard(code)
    }

    fun onTaskToggle(task: SumiTask) {
        this.task.value?.invoke(task.itemId, task.index, !task.checked)
    }

    /** Whether tapping [image] does anything. */
    fun canTap(image: SumiImage): Boolean = imageTap.value != null || image.link != null

    fun onImageTap(image: SumiImage) {
        val tap = imageTap.value
        when {
            tap != null -> tap(image.url, image.alt)
            image.link != null -> link.value?.invoke(image.link) ?: runCatching { openUri(image.link) }
        }
    }
}

@Composable
private fun rememberActions(
    onLinkTap: ((String) -> Unit)?,
    onCodeCopy: ((String, String?) -> Unit)?,
    onTaskToggle: ((ULong, Int, Boolean) -> Unit)?,
    onImageTap: ((String, String) -> Unit)?,
    imageContent: (@Composable (SumiImage, Modifier) -> Unit)?,
): Actions {
    val link = rememberUpdatedState(onLinkTap)
    val copy = rememberUpdatedState(onCodeCopy)
    val task = rememberUpdatedState(onTaskToggle)
    val imageTap = rememberUpdatedState(onImageTap)
    val image = rememberUpdatedState(imageContent)
    val clipboard = LocalClipboardManager.current
    val uriHandler = LocalUriHandler.current
    return remember(clipboard, uriHandler) {
        Actions(link, copy, task, imageTap, image, { clipboard.setText(AnnotatedString(it)) }, uriHandler::openUri)
    }
}

@Composable
private fun MaybeSelectable(selectable: Boolean, content: @Composable () -> Unit) {
    if (selectable) SelectionContainer(content = content) else content()
}

private val SumiItemKind.contentType: Int
    get() = when (this) {
        SumiItemKind.Paragraph, is SumiItemKind.Heading, SumiItemKind.Html -> 0
        is SumiItemKind.Code -> 1
        is SumiItemKind.Table -> 2
        SumiItemKind.Rule -> 3
        is SumiItemKind.Image -> 4
    }

@Composable
private fun SumiItemRow(item: SumiItem, theme: SumiTheme, actions: Actions) {
    val top = when (item.spacing) {
        SumiSpacing.None -> 0.dp
        SumiSpacing.Tight -> theme.blockSpacing / 4
        SumiSpacing.Block -> theme.blockSpacing
        SumiSpacing.Heading -> theme.blockSpacing + theme.headingSpacing
    }
    Row(
        Modifier
            .fillMaxWidth()
            .quoteBars(item.quoteBars, theme)
            .padding(top = top),
    ) {
        val markerColumns = if (item.marker != null && item.indent > 0) 1 else 0
        val leading = theme.indentWidth * (item.indent - markerColumns)
        if (leading > 0.dp) Spacer(Modifier.width(leading))
        if (markerColumns == 1) {
            Marker(item, theme, actions)
        }
        Box(Modifier.weight(1f)) {
            when (val kind = item.kind) {
                SumiItemKind.Paragraph -> TextBlock(item, theme.textStyle, theme, actions)
                is SumiItemKind.Heading -> TextBlock(item, theme.headingStyle(kind.level), theme, actions)
                SumiItemKind.Html -> BasicText(
                    text = item.text.raw,
                    style = theme.codeTextStyle.copy(color = theme.secondaryTextColor),
                )
                is SumiItemKind.Code -> CodeBlock(item.text.raw, kind.language, kind.tokens, theme, actions)
                is SumiItemKind.Table -> TableBlock(kind, theme, if (actions.hasLinkHandler) actions::onLinkTap else null)
                is SumiItemKind.Image -> ImageBlock(item, kind.image, theme, actions)
                SumiItemKind.Rule -> Box(
                    Modifier
                        .fillMaxWidth()
                        .padding(vertical = theme.blockSpacing / 2)
                        .height(1.dp)
                        .background(theme.ruleColor),
                )
            }
        }
    }
}

private fun Modifier.quoteBars(levels: List<Int>, theme: SumiTheme): Modifier {
    if (levels.isEmpty()) return this
    return drawBehind {
        val width = theme.quoteBarWidth.toPx()
        for (level in levels) {
            val x = (theme.indentWidth * level).toPx() + width / 2
            drawLine(theme.quoteBarColor, Offset(x, 0f), Offset(x, size.height), strokeWidth = width)
        }
    }
}

@Composable
private fun TextBlock(
    item: SumiItem,
    style: TextStyle,
    theme: SumiTheme,
    actions: Actions,
) {
    val hasLinkHandler = actions.hasLinkHandler
    val imageContent = actions.imageContent
    val images = remember(item.text, imageContent != null) {
        if (imageContent != null) inlineImages(item.text) else emptyList()
    }
    val text = remember(item.text, style, theme, hasLinkHandler, images) {
        item.text.toAnnotatedString(theme, style, if (hasLinkHandler) actions::onLinkTap else null)
            .withInlineImages(images)
    }
    val inlineContent = if (imageContent == null || images.isEmpty()) {
        emptyMap()
    } else {
        val size = 1.2.em
        images.withIndex().associate { (n, inline) ->
            inlineImageId(n) to InlineTextContent(Placeholder(size, size, PlaceholderVerticalAlign.TextCenter)) {
                imageContent(inline.image, Modifier.fillMaxSize().imageModifier(inline.image, actions))
            }
        }
    }
    BasicText(text = text, style = style.copy(color = theme.textColor), inlineContent = inlineContent)
}

/** The list bullet, number or task box before an item's first line. */
@Composable
private fun Marker(item: SumiItem, theme: SumiTheme, actions: Actions) {
    val task = item.task
    var modifier = Modifier.widthIn(min = theme.indentWidth).padding(end = 6.dp)
    if (task != null) {
        val state = if (task.checked) "Checked" else "Unchecked"
        modifier = if (actions.tasksEnabled) {
            Modifier
                .toggleable(value = task.checked, role = Role.Checkbox) { actions.onTaskToggle(task) }
                .then(modifier)
        } else {
            modifier.semantics { stateDescription = state }
        }
        modifier = modifier.testTag("sumi-task")
    }
    DisableSelection {
        BasicText(
            text = item.marker!!,
            style = theme.textStyle.copy(color = theme.textColor, textAlign = TextAlign.End),
            modifier = modifier,
        )
    }
}

/** A paragraph that holds only an image, drawn by the host across the row. */
@Composable
private fun ImageBlock(item: SumiItem, image: SumiImage, theme: SumiTheme, actions: Actions) {
    val content = actions.imageContent
    if (content == null) {
        TextBlock(item, theme.textStyle, theme, actions)
        return
    }
    content(image, Modifier.fillMaxWidth().imageModifier(image, actions).testTag("sumi-image"))
}

private fun Modifier.imageModifier(image: SumiImage, actions: Actions): Modifier {
    val tappable = if (actions.canTap(image)) {
        clickable(role = Role.Image, onClickLabel = image.link?.let { "Open link" }) { actions.onImageTap(image) }
    } else {
        this
    }
    return tappable.semantics { contentDescription = image.alt }
}

@Composable
private fun CodeBlock(code: String, language: String?, tokens: List<CodeToken>?, theme: SumiTheme, actions: Actions) {
    val label = theme.codeTextStyle.copy(color = theme.secondaryTextColor, fontSize = theme.codeTextStyle.fontSize * 0.85f)
    Column(
        Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(theme.codeCornerRadius))
            .background(theme.codeBackgroundColor)
            .testTag("sumi-code"),
    ) {
        Row(
            Modifier.fillMaxWidth().padding(start = theme.codePadding, end = theme.codePadding / 2),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            BasicText(text = language.orEmpty(), style = label)
            DisableSelection {
                BasicText(
                    text = "Copy",
                    style = label.copy(color = theme.linkColor),
                    modifier = Modifier
                        .clickable(role = Role.Button, onClickLabel = "Copy code") {
                            actions.onCodeCopy(code, language)
                        }
                        .padding(theme.codePadding / 2)
                        .testTag("sumi-code-copy"),
                )
            }
        }
        // Kept across streaming updates, so that only new code is colored.
        val highlighter = remember(language, theme.syntaxColors) { CodeHighlighter(language, theme.syntaxColors) }
        val text = remember(highlighter, code, tokens) { highlighter.text(code, tokens) }
        BasicText(
            text = text,
            style = theme.codeTextStyle.copy(color = theme.textColor),
            softWrap = false,
            modifier = Modifier
                .horizontalScroll(rememberScrollState())
                .padding(start = theme.codePadding, end = theme.codePadding, bottom = theme.codePadding),
        )
    }
}
