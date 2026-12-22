// Smoke test for the hand-written Kotlin bindings, run on the JVM through JNI
// against the host build of libsumi_ffi. See scripts/test-kotlin-bindings.sh.
import agency.kumi.sumi.ffi.Block
import agency.kumi.sumi.ffi.CodeTokenKind
import agency.kumi.sumi.ffi.BlockKind
import agency.kumi.sumi.ffi.ParseOptions
import agency.kumi.sumi.ffi.SoftBreak
import agency.kumi.sumi.ffi.SpanStyle
import agency.kumi.sumi.ffi.StreamParser
import agency.kumi.sumi.ffi.StyledText
import agency.kumi.sumi.ffi.DiagramException
import agency.kumi.sumi.ffi.DiagramItem
import agency.kumi.sumi.ffi.DiagramPalette
import agency.kumi.sumi.ffi.diagramLayout
import agency.kumi.sumi.ffi.SumiException
import agency.kumi.sumi.ffi.highlightCode
import agency.kumi.sumi.ffi.highlightLanguages
import agency.kumi.sumi.ffi.MathException
import agency.kumi.sumi.ffi.MathFont
import agency.kumi.sumi.ffi.MathItem
import agency.kumi.sumi.ffi.mathLayout
import agency.kumi.sumi.ffi.parse
import agency.kumi.sumi.ffi.renderHtml
import agency.kumi.sumi.ffi.setTaskChecked

fun check(condition: Boolean, message: String) {
    if (!condition) throw AssertionError(message)
}

fun main(args: Array<String>) {
    checkGolden(java.io.File(args[0]))

    val source = "# 标题 👩‍💻\n\nSome **bold [link](https://example.com)** text.\n\n- [x] done\n- [ ] todo\n\n| a | b |\n|---|:-:|\n| 1 | 2 |\n"

    val doc = parse(source)
    check(doc.toc.size == 1 && doc.toc[0].text == "标题 👩‍💻", "toc")
    check(doc.blocks[0].kind == BlockKind.Heading(1u), "heading kind")
    val strong = doc.blocks[1].text.spans[0]
    check(strong.style == SpanStyle.Strong, "strong span")
    // UTF-16 offsets line up with Kotlin's String indices.
    val raw = doc.blocks[1].text.raw
    check(raw.substring(strong.utf16Start.toInt(), strong.utf16End.toInt()) == "bold link", "utf16 range")

    val parser = StreamParser()
    val blocks = mutableListOf<Block>()
    var lastSeq = 0uL
    fun apply(patch: agency.kumi.sumi.ffi.StreamPatch) {
        check(patch.seq > lastSeq, "seq increases")
        lastSeq = patch.seq
        while (blocks.size > patch.unchangedPrefixLen.toInt()) blocks.removeAt(blocks.size - 1)
        patch.textEdit?.let { edit ->
            // Only the end of the last kept block's text changed.
            val last = blocks.last()
            check(last.id == edit.blockId, "text edit targets the last kept block")
            val raw = last.text.raw
            val kept = raw.substring(0, raw.length - edit.removeUtf16.toInt())
            blocks[blocks.size - 1] = last.copy(text = StyledText(kept + edit.insert, edit.spans))
        }
        blocks.addAll(patch.tail)
        for (r in patch.revised) {
            val i = blocks.indexOfFirst { it.id == r.id }
            blocks[i] = r
        }
    }
    var i = 0
    while (i < source.length) {
        val end = minOf(i + 3, source.length)
        // Do not split a surrogate pair: chunks are passed as Kotlin strings.
        val cut = if (end < source.length && Character.isHighSurrogate(source[end - 1])) end + 1 else end
        apply(parser.pushDelta(source.substring(i, cut)))
        i = cut
    }
    apply(parser.finish())
    check(blocks == doc.blocks, "streamed blocks equal parse()")

    check(parser.document().blocks == doc.blocks, "document() snapshot")

    try {
        parser.pushDelta("more")
        throw AssertionError("expected an error after finish")
    } catch (e: SumiException.AlreadyFinished) {
        // expected
    }
    parser.close()
    parser.close() // closing twice is harmless
    try {
        parser.pushDelta("more")
        throw AssertionError("expected an error after close")
    } catch (e: IllegalStateException) {
        // expected
    }

    // Optimistic inline markers: the open `**` renders as bold while streaming.
    val optimistic = StreamParser(ParseOptions(softBreak = SoftBreak.SPACE, optimisticInline = true))
    val open = optimistic.pushDelta("Some **bold").tail.last()
    check(open.text.raw == "Some bold" && open.text.spans[0].style == SpanStyle.Strong, "optimistic inline")
    // The block already exists, so only its changed text is sent.
    val restored = optimistic.finish().textEdit ?: throw AssertionError("finish sends a text edit")
    val literal = open.text.raw.dropLast(restored.removeUtf16.toInt()) + restored.insert
    check(restored.blockId == open.id && literal == "Some **bold", "finish restores literal markers")
    optimistic.close()

    // Toggling a task list box rewrites only that box.
    val tasks = "- [ ] 买菜\n- [x] done\n"
    val item = parse(tasks).blocks.first { it.kind is BlockKind.ListItem }
    check(setTaskChecked(tasks, item.id, true) == "- [x] 买菜\n- [x] done\n", "setTaskChecked")
    // Highlighting, with UTF-16 offsets.
    val tokens = highlightCode("let 名 = \"👋\";", "rust")
    check(tokens.map { it.kind } == listOf(CodeTokenKind.KEYWORD, CodeTokenKind.STRING), "highlightCode kinds")
    check(tokens[1].utf16Start == 8u && tokens[1].utf16End == 12u, "highlightCode offsets")
    check("kotlin" in highlightLanguages(), "highlightLanguages")
    // An HTML page with highlighted code.
    val page = renderHtml("# Hi\n\n```kotlin\nval x = 1\n```\n", "Notes 👋")
    check("<title>Notes 👋</title>" in page && "<h1 id=\"hi\">Hi</h1>" in page, "renderHtml page")
    check("<span class=\"tok-keyword\">val</span>" in page, "renderHtml code")
    check("body { margin: 0; }" in renderHtml("text", "t", css = "body { margin: 0; }"), "renderHtml css")
    check("prefers-color-scheme: dark" !in renderHtml("text", "t", forPrint = true), "renderHtml print")
    check(highlightCode("x", "no-such-language").isEmpty(), "unknown language")

    // A lone surrogate is replaced instead of failing.
    check(parse("a\uD83D").blocks[0].text.raw == "a?", "lone surrogate")

    // Parsers used from several threads at once, and parsers left to the
    // cleaner instead of being closed.
    val threads = (1..8).map { n ->
        Thread {
            repeat(50) {
                val p = StreamParser(ParseOptions(softBreak = SoftBreak.SPACE, highlightCode = true))
                // Chunks may split surrogate pairs here; the halves are replaced.
                for (piece in source.chunked(5 + n)) p.pushDelta(piece)
                p.finish()
                if (it % 2 == 0) p.close()
            }
        }
    }
    threads.forEach { it.start() }
    threads.forEach { it.join() }
    val shared = StreamParser()
    val pushers = (1..4).map { Thread { repeat(200) { shared.pushDelta("word ") } } }
    pushers.forEach { it.start() }
    pushers.forEach { it.join() }
    shared.finish()
    check(shared.document().blocks[0].text.raw == List(800) { "word" }.joinToString(" "), "shared parser")
    shared.close()
    repeat(3) {
        System.gc()
        Thread.sleep(50)
    }

    // Math: opt-in parsing, and layouts.
    val mathSource = "Area \$\\pi r^2\$, costs \$5\n\n\$\$\n\\frac{a}{b}\n\$\$\n"
    check(parse(mathSource).blocks[0].text.raw == "Area \$\\pi r^2\$, costs \$5", "math is off by default")
    val math = parse(mathSource, ParseOptions(softBreak = SoftBreak.SPACE, math = true))
    check(math.blocks[0].text.raw == "Area \uFFFC, costs \$5", "inline math placeholder")
    check(math.blocks[0].text.spans[0].style == SpanStyle.Math("\\pi r^2", false), "inline math span")
    check(math.blocks[1].kind == BlockKind.Math && math.blocks[1].text.raw == "\\frac{a}{b}", "math block")
    val layout = mathLayout("\\frac{a}{b}", display = true)
    check(layout.width > 0f && layout.depth > 0f, "math layout size")
    check(layout.items.any { it is MathItem.Line }, "fraction bar")
    check(layout.items.any { it is MathItem.Glyph && it.font == MathFont.MATH_ITALIC && it.char == 'a'.code.toUInt() }, "glyph")
    check(mathLayout("\\text{速}", display = false).items.any { it is MathItem.Glyph && it.font == MathFont.SYSTEM }, "system font")
    try {
        mathLayout("\\frac{a}{", display = false)
        throw AssertionError("an invalid formula laid out")
    } catch (e: MathException) {
        // expected
    }

    // Diagrams: opt-in parsing, and layouts.
    val diagramSource = "```mermaid\nflowchart LR\n  A[开始] --> B{OK?}\n```\n"
    check(parse(diagramSource).blocks[0].kind is BlockKind.CodeBlock, "diagrams are off by default")
    val block = parse(diagramSource, ParseOptions(softBreak = SoftBreak.SPACE, diagrams = true)).blocks[0]
    check(block.kind == BlockKind.Diagram, "diagram block")
    val palette = DiagramPalette(0xFFFFFFFFu, 0xAAAAAAFFu, 0x101010FFu, 0x66AAFFFFu, 0x808080FFu)
    val diagram = diagramLayout(block.text.raw, palette)
    check(diagram.kind == "Flowchart" && diagram.width > 0f && diagram.height > 0f, "diagram size")
    check(diagram.items.any { it is DiagramItem.Text && it.text == "开始" }, "diagram label")
    check(diagram.background == palette.background, "colors keep their high bit")
    try {
        diagramLayout("nope", palette)
        throw AssertionError("an invalid diagram laid out")
    } catch (e: DiagramException) {
        // expected
    }

    println("Kotlin bindings OK: ${doc.blocks.size} blocks, ${lastSeq} patches")
}
