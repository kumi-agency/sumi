# Sumi Requirements Specification

> **What Sumi is**: a native Markdown rendering library for Apple platforms (UIKit / AppKit) and Android (Jetpack Compose). A Rust core handles parsing, flat IR construction, and incremental streaming diffs; each platform renders the result with its own native text engine, with no WebView in between.
>
> **License**: dual-licensed under `MIT OR Apache-2.0`.

---

## 1. Goals and Non-Goals

### 1.1 Goals

1. **Single source of truth for parsing**: Rust parses CommonMark + GFM once, so iOS, macOS, and Android produce identical results.
2. **Native typography (no WebView, no Electron)**: rendering is built on TextKit 2 (UIKit / AppKit) and Jetpack Compose `AnnotatedString`, keeping system font rendering, Dynamic Type / `sp` scaling, dark mode, native text selection, and accessibility (VoiceOver / TalkBack).
3. **First-class support for AI streaming output**: high-frequency incremental input from LLMs (30–50 ms micro-batches) is supported natively. Settled blocks are frozen and only the trailing active blocks are recomputed, so lists do not jitter and layout is not repeated.
4. **Virtualization for long documents**: the nested AST is flattened into a list of blocks with UTF-16-aligned inline spans, which maps directly onto `UICollectionView` / `NSCollectionView` / `LazyColumn` cell reuse.
5. **Simple integration with no heavy dependencies**: the Rust core is pure in-memory computation (no network, no file I/O) and ships through SwiftPM (XCFramework) and Maven Central (`.aar`).

### 1.2 Non-Goals

* **No rich-text / WYSIWYG editing**: Sumi focuses on fast **read-only rendering and interaction** (links, copy, annotation anchors). It does not manage editing state.
* **No built-in image downloading or caching**: image loading is injected by the host app (for example Kingfisher, SDWebImage, or Coil), keeping the core small.
* **No hard-coded visual styles in Rust**: font sizes, colors, spacing, and corner radii are all supplied by the native `SumiTheme`. Rust only emits semantic structure and highlight token types.

---

## 2. Functional Requirements

### 2.1 Rust core (`sumi-core`)

| ID | Requirement | Specification |
| :--- | :--- | :--- |
| **FR-CORE-01** | **CommonMark and GFM syntax** | Built on `pulldown-cmark`. Supports headings (H1–H6), paragraphs, bold, italic, strikethrough, inline code, links, images, ordered / unordered / task lists, block quotes, fenced code blocks (with language tag), thematic breaks, and GFM tables (with column alignment). |
| **FR-CORE-02** | **Flat, render-oriented IR** | Converts the nested event stream into a two-level structure: `Document { blocks: Vec<Block> }`. Each `Block` carries a stable `id: u64` (used for diffing and cell reuse on all platforms) and inline content as `StyledText { raw: String, spans: Vec<TextSpan> }`. |
| **FR-CORE-03** | **UTF-16 offsets** | Every `TextSpan` carries `utf16_start` and `utf16_end`, computed in Rust. This removes character-index conversion on the main thread in Swift (`NSRange`) and Kotlin (`AnnotatedString`) and prevents misaligned styles or out-of-bounds crashes with emoji and CJK text. |
| **FR-CORE-04** | **Incremental streaming parser (`StreamParser`)** | See section 2.1.1. |
| **FR-CORE-05** | **Syntax highlighting (optional feature)** | Provided as a separate `sumi-highlight` feature. Code blocks are tokenized into semantic spans (keyword, string, comment, and so on) off the main thread. Tokens carry no colors; the native theme maps them to colors. |
| **FR-CORE-06** | **Table of contents** | Parsing a `Document` also produces a heading outline (level, plain text, and the matching `block_id`) for sidebars and anchor navigation. |

#### 2.1.1 Streaming parser specification

**API**

- `StreamParser::new(options) -> StreamParser`
- `push_delta(&mut self, chunk: &str) -> StreamPatch`
- `finish(&mut self) -> StreamPatch` (calling `push_delta` after `finish` returns an error)

**`StreamPatch`**

- `seq: u64`: strictly increasing; the host must apply patches in order.
- `unchanged_prefix_len: u32`: the first N blocks of the previous document are unchanged.
- `text_edit: Option<TextEdit>`: a change to the text of the last kept block (block N), when text was only added to the block being written. It holds the number of UTF-16 code units removed from the end of the text (usually 0), the text appended, and the block's new spans, so only the new text crosses the boundary instead of the whole block. The bindings also carry the syntax tokens of the new code of an open code block when `highlight_code` is set.
- `tail: Vec<Block>`: replaces every block after the first N.
- `frozen_len: u32`: the first M blocks are permanently frozen and will never appear in `tail` again. It is guaranteed that `unchanged_prefix_len >= previous frozen_len`, so a freeze is never retracted.
- `revised: Vec<Block>`: used only for back-filling reference links (see "Reference definitions"). Replaces the inline content of already frozen blocks in place, matched by `id`. A revision must not change a block's kind or `id`.

Applying a patch: `new_document = old_document[0..unchanged_prefix_len]`, apply `text_edit` to its last block, append `tail`, then apply `revised` by `id`.

**Block IDs**

- A block's `id` is derived deterministically from its starting byte offset in the source and its nesting depth (for example `(start_offset << 8) | depth`).
- The same input yields the same `id`s whether it is streamed or parsed in one pass with `parse()`. When a setext underline turns a paragraph into a heading, the `id` stays the same and only the kind changes.

**Flattening nested structures**

- Each block carries `depth: u8` and `parent_id: Option<u64>`. Containers such as block quotes and list items are expressed as parent/child relationships, which the renderer uses for indentation and decorations.

**Freezing rules** (a block is frozen only when all of these hold)

1. A blank line has appeared after the block, and a new top-level block has started after it.
2. No pending structure can retroactively change it. In particular:
   - Paragraph: the next line is known not to be a setext underline (`===` / `---`).
   - List: the whole list is closed. Whether a list is tight or loose affects every item, so no item is frozen until the list closes.
   - Table: the delimiter row has appeared, or is known not to appear.
   - Fenced code block: the closing fence has appeared.
   - Block quotes and other containers: the container is closed.

**Reference definitions**

- A block containing unresolved reference-style links (such as `[foo]`) is frozen as usual but marked as pending back-fill.
- When a matching definition appears in any later patch (including the one from `finish()`), the affected blocks are back-filled through `revised`.
- References still unresolved after `finish()` fall back to plain text, as CommonMark specifies.

**Optimistic rendering of unclosed inline markers (optional)**

- With `options.optimistic_inline = true`, unclosed markers such as `**`, `` ` ``, and `[` in blocks that are not yet frozen are rendered as if closed, so raw syntax does not flash on screen while an LLM is still writing.
- This option only affects blocks that are not yet frozen. Frozen results still match `parse()` exactly.

**Chunk boundaries**

- A chunk may end anywhere and must be handled correctly, including in the middle of `\r\n`, in the middle of a compound emoji (ZWJ sequence), and in the middle of a ``` fence.

**Performance constraints**

- Each `push_delta` only recomputes text after the last freeze point.
- A long, still-open code block is extended in append mode instead of re-parsing the whole block. Highlighting, if enabled, only processes new lines.
- The performance targets in section 3.1 are reported twice: once excluding FFI and once including the cost of copying data across the FFI boundary.

**Threading**

- `StreamParser` is `Send` and locks internally so that it can be shared across threads through the C interface (Swift) and JNI (Android). The host serializes calls on a single instance.

### 2.2 FFI bridge (`sumi-ffi`)

| ID | Requirement | Specification |
| :--- | :--- | :--- |
| **FR-FFI-01** | **Coarse-grained data transfer** | Swift calls a C interface and Android calls JNI; both receive results in one compact binary format and decode them in hand-written, idiomatic wrappers. Only a whole `Document` or an incremental `StreamPatch` crosses the boundary; per-AST-node callbacks across the FFI are not allowed. |
| **FR-FFI-02** | **Async use and thread safety** | Full parsing and `StreamParser` instances can be used safely from background threads, so the main thread is never blocked. |
| **FR-FFI-03** | **Binary channel** | The interface leaves room for a compact binary serialization channel. If FFI object allocation becomes a bottleneck in very high-frequency streaming, the implementation can switch to it without changing the public API. Android uses it: the JNI functions return a versioned little-endian format that the Kotlin side decodes. |

### 2.3 Native rendering (Apple and Android)

| ID | Requirement | Specification |
| :--- | :--- | :--- |
| **FR-UI-01** | **Shared Apple rich-text layer (`SumiCore`)** | UIKit and AppKit share at least 80% of their logic: a common `SumiTheme` (`PlatformColor` / `PlatformFont`) and the `StyledText -> NSAttributedString` conversion layer. |
| **FR-UI-02** | **iOS (`SumiUIKit` + `SumiSwiftUI`)** | Built on `UICollectionView` (compositional layout + diffable data source) with read-only TextKit 2 `UITextView`s. A thin `SumiView` wrapper is provided for SwiftUI. |
| **FR-UI-03** | **macOS (`SumiAppKit` + `SumiSwiftUI`)** | Built on `NSCollectionView` or a view-based `NSTableView` with read-only TextKit 2 `NSTextView`s. Supports context menus, native text selection, and copy shortcuts. |
| **FR-UI-04** | **Android (`sumi-compose`)** | Built on `LazyColumn` (keyed by `block.id`) with `@Immutable` models and `AnnotatedString`s cached with `remember`. A lightweight `Column` mode is provided for short chat bubbles so that a single `SelectionContainer` can select across blocks. |
| **FR-UI-05** | **Complex block components** | Code blocks support horizontal scrolling, a language label, and a copy-button callback. Tables support adaptive column widths and horizontal scrolling. Images are rendered through an async loading closure injected by the host, with a tap callback for zooming. |
| **FR-UI-06** | **Interaction callbacks** | Unified callbacks: `onLinkTap(url)`, `onCodeCopy(code, language)`, `onImageTap(url, alt)`, `onTaskToggle(blockId, index, checked)` (with read-only and interactive modes). |

---

## 3. Non-Functional Requirements

### 3.1 Performance

* **Full parse time**: a typical 100 KB technical document parses in Rust in **< 5 ms** on a mid-range mobile chip.
* **Streaming latency**: a single `push_delta` (30–50 ms micro-batch) takes **< 1 ms** on a background thread. Diffing and display on the main thread hold a steady **60/120 fps** with no visible flicker or scroll jumps.
* **Memory**: long documents (10,000+ lines) instantiate native views on demand through virtualized scrolling. Peak memory growth stays bounded and well below a WebView-based approach.

### 3.2 Quality and compatibility

* **Minimum OS versions**:
  * iOS 16.0+ (stable TextKit 2)
  * macOS 13.0+ (Ventura)
  * Android API 26+ (Android 8.0), with the latest stable Jetpack Compose BOM
* **Testing and consistency**:
  * `sumi-core` has thorough unit tests and snapshot tests (`insta`) covering CommonMark / GFM edge cases, emoji / CJK UTF-16 offset checks, and **strict equivalence** between random streaming splits (byte by byte, word by word, micro-batch) and full parsing.
* **Binary size**: with debug symbols stripped, the dynamic library adds a modest amount per ABI (< 1 MB for the core without heavy syntax-highlighting grammars).

### 3.3 Open source and distribution

* **License**: `MIT OR Apache-2.0`.
* **Distribution**:
  * Rust: `crates.io` (`sumi-md` / `sumi-core`)
  * Apple: `SumiCore.xcframework.zip` hosted on GitHub Releases, with a root `Package.swift` for one-step SwiftPM integration
  * Android: Maven Central (`agency.kumi:sumi-compose`)

---

## 4. Roadmap

### v0.1 — Core loop (MVP)

* [ ] `sumi-core`: CommonMark + GFM flat IR, UTF-16 offsets, a basic `StreamParser`, and equivalence snapshot tests.
* [ ] `sumi-ffi`: bindings (C interface for Swift, JNI for Android) and automated build scripts (XCFramework + Android `.so` / Kotlin).
* [ ] Basic rendering on all three platforms: paragraphs, headings, inline styles, links, lists, block quotes, code blocks (plain monospaced text), and thematic breaks.
* [ ] Demo apps for iOS, macOS, and Android, including an "LLM streaming stress test" page and a "long document scrolling" page.

### v0.2 — Complete layout, production ready

* [ ] GFM tables with adaptive layout and horizontal scrolling, task lists, and inline / block image injection APIs.
* [ ] `sumi-highlight` syntax highlighting, with per-language trimming to control binary size.
* [ ] `SumiTheme` presets (light, dark, high contrast) and Dynamic Type support.
* [ ] Real-world load testing in production apps.

### v0.3+ — Extensions

* [ ] Optional extensions: LaTeX math rendering (done, behind `ParseOptions.math`), Mermaid diagrams (done, behind `ParseOptions.diagrams`), footnotes, and custom callout blocks (such as GitHub Alerts).

---

## 5. v0.1 Definition of Done

1. Any test document fed into `StreamParser` in random chunk sizes (including byte by byte), with every `StreamPatch` applied in order, produces a `Document` that is **100% identical** to the output of a one-pass `parse()`, including block `id`, `depth`, `parent_id`, and all spans. No frozen block is ever modified except through `revised` back-fills.
2. Documents mixing Chinese and English, compound emoji (ZWJ sequences), and nested inline styles (such as a bold link containing inline code) render on iOS, macOS, and Android with no misaligned styles and no crashes.
3. In the demo apps on all three platforms, simulated streaming at 100 tokens/s keeps scrolling and reading at a steady frame rate, and already-rendered paragraphs do not redraw or flicker.
4. An external developer can integrate Sumi with only a SwiftPM URL or a Gradle dependency and render a first document within 5 minutes.
