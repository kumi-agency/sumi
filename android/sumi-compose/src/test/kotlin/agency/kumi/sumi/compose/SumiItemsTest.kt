package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.StreamParser
import agency.kumi.sumi.ffi.parse
import agency.kumi.sumi.ffi.setTaskChecked
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SumiItemsTest {
    @Test
    fun containersBecomeMarkersIndentAndQuoteBars() {
        val markdown = """
            # Title

            - one
            - two
              1. nested
              2. second

            > quote
            > - in quote

            - [x] done
            -

            ```kotlin
            val x = 1
            ```

            ---
        """.trimIndent()
        val items = sumiItems(parse(markdown).blocks)
        val summary = items.map { Triple(it.text.raw, it.marker, it.indent) }
        assertEquals(
            listOf(
                Triple("Title", null, 0),
                Triple("one", "•", 1),
                Triple("two", "•", 1),
                Triple("nested", "1.", 2),
                Triple("second", "2.", 2),
                Triple("quote", null, 1),
                Triple("in quote", "•", 2),
                Triple("done", "☑", 1),
                Triple("", "•", 1),
                Triple("val x = 1", null, 0),
                Triple("", null, 0),
            ),
            summary,
        )
        assertEquals(SumiItemKind.Heading(1), items[0].kind)
        assertEquals(SumiSpacing.None, items[0].spacing)
        assertEquals(SumiSpacing.Block, items[1].spacing)
        assertEquals(SumiSpacing.Tight, items[2].spacing)
        assertEquals(listOf(0), items[5].quoteBars)
        assertEquals(listOf(0), items[6].quoteBars)
        assertEquals(SumiItemKind.Code("kotlin"), items[9].kind)
        assertEquals(SumiItemKind.Rule, items[10].kind)
        assertTrue(items.map { it.id }.toSet().size == items.size)
    }

    @Test
    fun orderedListsStartAtTheirStartNumber() {
        val items = sumiItems(parse("7. seven\n8. eight\n").blocks)
        assertEquals(listOf("7.", "8."), items.map { it.marker })
    }

    @Test
    fun nestedBulletsAlternate() {
        val items = sumiItems(parse("- a\n  - b\n    - c\n      - d\n").blocks)
        assertEquals(listOf("•", "◦", "▪", "•"), items.map { it.marker })
    }

    @Test
    fun streamingKeepsIdsOfUnchangedItems() {
        val markdown = "# Head\n\nFirst paragraph.\n\n- item one\n- item two\n\nLast **bold** words.\n"
        val parser = StreamParser()
        val store = SumiBlockStore()
        var previous = emptyList<SumiItem>()
        for (ch in markdown) {
            store.apply(parser.pushDelta(ch.toString()))
            val items = sumiItems(store.blocks)
            // Items of frozen blocks never change.
            val frozenIds = store.blocks.take(store.frozenCount).map { it.id }.toSet()
            for (item in previous.filter { it.id in frozenIds }) {
                assertEquals(item, items.first { it.id == item.id })
            }
            previous = items
        }
        store.apply(parser.finish())
        assertEquals(sumiItems(parse(markdown).blocks), sumiItems(store.blocks))
        parser.close()
    }

    @Test
    fun openCodeStreamsAsTextEdits() {
        val markdown = "Intro\n\n```kotlin\nfun main() {\n    val s = \"a\nb\" // é 😀\n    /* long\n comment */\n}\n```\n\nEnd"
        val options = SumiStreamState.DEFAULT_OPTIONS
        val parser = StreamParser(options)
        val store = SumiBlockStore()
        var edits = 0
        for (ch in codePoints(markdown)) {
            val patch = parser.pushDelta(ch)
            patch.textEdit?.let { edit ->
                edits++
                assertTrue(patch.tail.isEmpty())
                // Only new text: a line's indentation comes with its first character.
                assertTrue(edit.insert.length <= 5)
            }
            assertTrue(store.apply(patch))
        }
        assertTrue(store.apply(parser.finish()))
        assertTrue(edits > 40)
        assertEquals(parse(markdown, options).blocks, store.blocks)
        parser.close()
    }

    @Test
    fun codeHighlighterKeepsColorsWhileStreaming() {
        val markdown = "```kotlin\nval s = \"a\" // é 😀\nfun f() {\n    /* multi\n line */ return 1\n}\n"
        val parser = StreamParser(SumiStreamState.DEFAULT_OPTIONS)
        val store = SumiBlockStore()
        val colors = SumiSyntaxColors.Light
        val highlighter = CodeHighlighter("kotlin", colors)
        for (ch in codePoints(markdown)) {
            store.apply(parser.pushDelta(ch))
            val block = store.blocks.lastOrNull() ?: continue
            val streamed = highlighter.text(block.text.raw, block.codeTokens)
            val fresh = highlightedCode(block.text.raw, "kotlin", colors)
            assertEquals(fresh.text, streamed.text)
            assertEquals(
                fresh.spanStyles.map { Triple(it.start, it.end, it.item) },
                streamed.spanStyles.map { Triple(it.start, it.end, it.item) },
            )
        }
        parser.close()
    }

    @Test
    fun emptyDocumentHasNoItems() {
        assertTrue(sumiItems(parse("").blocks).isEmpty())
        assertNull(sumiItems(parse("text").blocks).single().marker)
    }

    @Test
    fun tasksCarryTheirItemPositionAndState() {
        val markdown = "- [ ] a\n- [x] b\n  - [ ] c\n- plain\n"
        val items = sumiItems(parse(markdown).blocks)
        assertEquals(
            listOf(false to 0, true to 1, false to 0),
            items.mapNotNull { item -> item.task?.let { it.checked to it.index } },
        )
        assertNull(items.last().task)
        val first = items.first().task!!
        assertEquals("- [x] a\n- [x] b\n  - [ ] c\n- plain\n", setTaskChecked(markdown, first.itemId, true))
        assertNull(setTaskChecked(markdown, items.last().id, true))
    }

    @Test
    fun imageParagraphsBecomeImageRowsWhenAsked() {
        val markdown = "![cat](cat.png)\n\n[![logo](logo.png \"Logo\")](https://example.com)\n\ntext ![i](i.png) more\n"
        val blocks = parse(markdown).blocks
        assertTrue(sumiItems(blocks).all { it.kind == SumiItemKind.Paragraph })
        assertEquals(
            listOf(
                SumiItemKind.Image(SumiImage("cat.png", "cat", "")),
                SumiItemKind.Image(SumiImage("logo.png", "logo", "Logo", "https://example.com")),
                SumiItemKind.Paragraph,
            ),
            sumiItems(blocks, blockImages = true).map { it.kind },
        )
        val inline = inlineImages(blocks.last().text).single()
        assertEquals(SumiImage("i.png", "i", ""), inline.image)
        assertEquals("i", blocks.last().text.raw.substring(inline.start, inline.end))
    }
}

/** [text] split into single characters, keeping surrogate pairs whole. */
private fun codePoints(text: String): List<String> =
    text.codePoints().toArray().map { String(Character.toChars(it)) }
