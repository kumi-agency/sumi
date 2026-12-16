package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.Block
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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.selection.DisableSelection
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp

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
) {
    val items = remember(blocks) { sumiItems(blocks) }
    val actions = rememberActions(onLinkTap, onCodeCopy)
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
) {
    val blocks = remember(markdown, options) { parse(markdown, options).blocks }
    SumiDocument(blocks, modifier, theme, state, contentPadding, selectable, onLinkTap, onCodeCopy)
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
) {
    val items = remember(blocks) { sumiItems(blocks) }
    val actions = rememberActions(onLinkTap, onCodeCopy)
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
) {
    val blocks = remember(markdown, options) { parse(markdown, options).blocks }
    SumiColumn(blocks, modifier, theme, selectable, onLinkTap, onCodeCopy)
}

/**
 * Callbacks with a stable identity, so that rows are not recomposed when the
 * caller passes new lambdas.
 */
private class Actions(
    private val link: () -> ((String) -> Unit)?,
    private val copy: () -> ((String, String?) -> Unit)?,
    private val clipboard: (String) -> Unit,
) {
    val hasLinkHandler: Boolean get() = link() != null

    fun onLinkTap(url: String) {
        link()?.invoke(url)
    }

    fun onCodeCopy(code: String, language: String?) {
        copy()?.invoke(code, language) ?: clipboard(code)
    }
}

@Composable
private fun rememberActions(
    onLinkTap: ((String) -> Unit)?,
    onCodeCopy: ((String, String?) -> Unit)?,
): Actions {
    val link = rememberUpdatedState(onLinkTap)
    val copy = rememberUpdatedState(onCodeCopy)
    val clipboard = LocalClipboardManager.current
    return remember(clipboard) {
        Actions({ link.value }, { copy.value }, { clipboard.setText(AnnotatedString(it)) })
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
            BasicText(
                text = item.marker!!,
                style = theme.textStyle.copy(color = theme.textColor, textAlign = TextAlign.End),
                modifier = Modifier.widthIn(min = theme.indentWidth).padding(end = 6.dp),
            )
        }
        Box(Modifier.weight(1f)) {
            when (val kind = item.kind) {
                SumiItemKind.Paragraph -> TextBlock(item, theme.textStyle, theme, actions)
                is SumiItemKind.Heading -> TextBlock(item, theme.headingStyle(kind.level), theme, actions)
                SumiItemKind.Html -> BasicText(
                    text = item.text.raw,
                    style = theme.codeTextStyle.copy(color = theme.secondaryTextColor),
                )
                is SumiItemKind.Code -> CodeBlock(item.text.raw, kind.language, theme, actions)
                is SumiItemKind.Table -> TableBlock(kind, theme, actions)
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
    val text = remember(item.text, style, theme, hasLinkHandler) {
        item.text.toAnnotatedString(theme, style, if (hasLinkHandler) actions::onLinkTap else null)
    }
    BasicText(text = text, style = style.copy(color = theme.textColor))
}

@Composable
private fun CodeBlock(code: String, language: String?, theme: SumiTheme, actions: Actions) {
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
        BasicText(
            text = code,
            style = theme.codeTextStyle.copy(color = theme.textColor),
            softWrap = false,
            modifier = Modifier
                .horizontalScroll(rememberScrollState())
                .padding(start = theme.codePadding, end = theme.codePadding, bottom = theme.codePadding),
        )
    }
}

@Composable
private fun TableBlock(kind: SumiItemKind.Table, theme: SumiTheme, actions: Actions) {
    val hasLinkHandler = actions.hasLinkHandler
    val text = remember(kind, theme, hasLinkHandler) {
        tableText(kind.header, kind.rows, theme, if (hasLinkHandler) actions::onLinkTap else null)
    }
    BasicText(
        text = text,
        style = theme.codeTextStyle.copy(color = theme.textColor),
        softWrap = false,
        modifier = Modifier.horizontalScroll(rememberScrollState()),
    )
}
