## Streaming Markdown, natively 原生渲染 👩‍👩‍👧

This reply is streamed into the view a few characters at a time, the way a
chat model sends it. Finished paragraphs are **frozen**: they keep their
layout while new text arrives below, so nothing above the cursor *moves* or
flickers. Inline styles nest, for example **bold with [a link and `code`](https://github.com/kumi-agency/sumi)**,
and ~~struck out~~ text.

混合中英文的段落：Sumi 在 Rust 中把 Markdown 解析成扁平的块列表，所有偏移量都是 UTF-16，
所以表情符号 🧑🏽‍💻、🇯🇵 和汉字都不会错位。

### What happens on each chunk

1. The new text is appended to the stream parser.
2. Blocks that can no longer change are frozen.
3. Only the trailing blocks are parsed again:
   - an open code fence is extended in place;
   - unclosed `**`, `` ` `` and `[` are shown as if closed.
4. The view updates the rows whose blocks changed.

> Streaming any text in any chunk sizes produces exactly the blocks of a
> one-pass parse.
>
> - Block ids stay stable.
> - Frozen blocks are only revised when a reference link is defined later.

### A code block

```swift
let stream = SumiStream(options: ParseOptions(softBreak: .space, optimisticInline: true, highlightCode: true))
for await chunk in reply {
    stream.push(chunk)
}
stream.finish()
```

```kotlin
val stream = rememberSumiStreamState()
LaunchedEffect(reply) {
    reply.collect { stream.push(it) }
    stream.finish()
}
SumiDocument(stream.blocks)
```

### A table

| Platform | View | Text engine |
| :--- | :--- | :--- |
| iOS | `UICollectionView` | TextKit 2 |
| macOS | `NSTableView` | TextKit 2 |
| Android | `LazyColumn` | `AnnotatedString` |

| Step | Owner | Notes |
| :--- | :---: | ---: |
| Parse | Rust | Builds the flat block list with **stable ids** and UTF-16 spans, so the native side never converts offsets. |
| Render | Native | Maps each block to a reusable row; frozen rows are never redrawn while the reply streams in. |

### Tasks

- [x] Parse CommonMark and GFM in Rust
- [x] Stream with stable block ids
- [ ] Tables with adaptive columns

---

A reference link at the end: see the [project page][sumi], which is only
defined below, so this paragraph is revised once the definition arrives.

[sumi]: https://github.com/kumi-agency/sumi
