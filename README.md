# Sumi

Sumi is a native Markdown rendering library for Apple platforms (UIKit and
AppKit) and Android (Jetpack Compose). A Rust core parses CommonMark and
GitHub Flavored Markdown into a flat, render-oriented representation, and each
platform renders it with its own text engine. There is no WebView.

Sumi is built for AI chat interfaces: text that arrives in small chunks is
parsed incrementally, settled blocks are frozen, and only the trailing blocks
are recomputed, so lists do not jump and finished paragraphs are not redrawn.

> **Status:** early development (v0.1). The Rust core, the bindings (a C
> interface for Swift, JNI for Android), the Apple and Compose renderers and the demo apps are in place.

## Crates

| Crate | Description |
| :--- | :--- |
| [`sumi-core`](crates/sumi-core) | Parser, flat IR, UTF-16 offsets, table of contents and the streaming parser. Pure Rust, no I/O. |
| [`sumi-highlight`](crates/sumi-highlight) | Small syntax highlighter for code blocks: semantic tokens with UTF-16 offsets, one Cargo feature per language. No dependencies. |
| [`sumi-math`](crates/sumi-math) | Lays out LaTeX formulas (KaTeX syntax) with [RaTeX](https://github.com/erweixin/RaTeX) as a list of glyphs, rules and paths that each platform draws. |
| [`sumi-diagram`](crates/sumi-diagram) | Lays out Mermaid diagrams with [mermaid-svg](https://github.com/xmiksay/mermaid) as a list of paths and lines of text that each platform draws. |
| [`sumi-html`](crates/sumi-html) | Exports a document as one HTML page: heading anchors, highlighted code and a light and dark style sheet. |
| [`sumi-ffi`](crates/sumi-ffi) | Bindings: a C interface for Swift, JNI for Android, both with hand-written wrappers. |

## The IR

A `Document` is a flat list of `Block`s. Block quotes, lists and list items
are container blocks; their children follow them and point back through
`parent_id`. Every block has:

- `id`: stable across re-parses, derived from the block's start offset and
  depth, so it can key cell reuse in `UICollectionView`, `NSCollectionView`
  or `LazyColumn`;
- `depth` and `parent_id` for indentation and decorations;
- `kind`: paragraph, heading, list, list item (with task state), block quote,
  code block (with language), HTML block, thematic break, table, math block
  or diagram;
- `text`: a `StyledText`, the plain text plus styled spans (emphasis, strong,
  strikethrough, code, link, image, inline HTML) whose offsets are in UTF-16
  code units, matching `NSRange` and `AnnotatedString` indices directly.

Visual styles are not part of the IR; fonts, colors and spacing belong to the
platform theme.

## Usage (Rust)

```rust
let doc = sumi_core::parse("# Hello\n\nSome **bold** text.");
assert_eq!(doc.toc[0].text, "Hello");
```

Streaming:

```rust
use sumi_core::StreamParser;

let mut parser = StreamParser::default();
let mut blocks = Vec::new();
for chunk in ["# Hel", "lo\n\nSome **bo", "ld** text."] {
    parser.push_delta(chunk).unwrap().apply(&mut blocks);
}
parser.finish().unwrap().apply(&mut blocks);
assert_eq!(blocks, sumi_core::parse("# Hello\n\nSome **bold** text.").blocks);
```

Each `StreamPatch` says how many leading blocks are unchanged, which blocks
replace the rest, how many blocks are frozen (they will never change again),
and which frozen blocks were revised because a link reference definition
appeared later in the stream. When text is only added to the block being
written, the patch carries a `TextEdit` with just the end of that block's
text that changed, instead of the whole block. Streaming any text in any
chunking produces exactly the blocks of a one-pass `parse()`.

A long fenced code block that is still open is extended in place rather
than re-parsed on every chunk. With `ParseOptions::highlight_code` in the
bindings, code blocks carry their syntax tokens, and an open code block is
highlighted incrementally: each patch carries only the tokens of the new
code.

Set `ParseOptions::optimistic_inline` to render unclosed `**`, `` ` ``, `[`
and similar markers in the block being written as if they were closed, so
raw syntax does not flash on screen; frozen blocks and the final result are
unaffected.

## Bindings

```sh
scripts/test-c-bindings.sh          # the C interface, with sanitizers
scripts/test-kotlin-bindings.sh     # JVM smoke test of the JNI bindings
scripts/bench-kotlin-bindings.sh    # streaming through the JNI bindings
scripts/bench-swift-bindings.sh     # streaming through the Swift bindings
scripts/build-xcframework.sh        # macOS only: SumiFFIC.xcframework
scripts/build-android.sh            # Android NDK: jniLibs
```

Both platforms receive results in the same small binary format (described in
`crates/sumi-ffi/src/flat.rs`, with golden files in
`crates/sumi-ffi/tests/golden`) and decode them in hand-written code into the
same public types and functions:

- Swift: `sumi-ffi` with the default `capi` feature exports the C functions
  declared in `crates/sumi-ffi/include/sumi_ffi.h`, and
  `apple/Sources/SumiFFI` wraps them.
- Android: `sumi-ffi` built with the `jni` feature exports JNI functions, and
  the Kotlin in `agency.kumi.sumi.ffi` (android/sumi-compose) wraps them.

Every result is returned as one buffer that the caller frees, Rust panics are
caught at the boundary, and a `StreamParser` can be shared across threads. To
change the IR, change `flat.rs`, both decoders and the golden files together
(both wrappers check the format version).

## Apple platforms

The root `Package.swift` provides four libraries for iOS 16 and macOS 13 or
later:

| Product | Description |
| :--- | :--- |
| `SumiCore` | Bindings, theme, attributed strings, `SumiBlockStore`, `SumiStream` and `SumiTextIndex` (the searchable text of rendered rows). |
| `SumiUIKit` | `SumiDocumentView`, a `UICollectionView` of TextKit 2 cells, with the system find navigator (`presentFindNavigator()`, or `performFind(_:)` for a find bar of your own). |
| `SumiAppKit` | `SumiDocumentView`, a view-based `NSTableView` of TextKit 2 rows, with the system find bar (`performTextFinderAction(_:)`). |
| `SumiSwiftUI` | `SumiView`, wrapping the UIKit or AppKit view. |

```swift
import SumiSwiftUI

struct ChatMessage: View {
    @StateObject private var stream = SumiStream(
        options: ParseOptions(softBreak: .space, optimisticInline: true, highlightCode: true))

    var body: some View {
        SumiView(blocks: stream.blocks, onLinkTap: { url in
            NSWorkspace.shared.open(url) // UIApplication.shared.open(url) on iOS
        })
        .task {
            for await chunk in replyChunks() { stream.push(chunk) }
            stream.finish()
        }
    }
}
```

`SumiStream` parses on a background queue and publishes blocks on the main
queue. For a finished document, use `SumiView(markdown:)` or
`SumiDocumentView.setMarkdown(_:)`. Rows are keyed by block id, so only the
blocks that changed are reconfigured.

Until a release is published, build the Rust library first and point the
package at it:

```sh
scripts/build-xcframework.sh
SUMI_LOCAL_FFI=1 swift build
```

`SumiTheme.default` uses system fonts and colors, which follow light and
dark mode and Increase Contrast. `.light` and `.dark` keep one look whatever
the appearance, and `.highContrast` uses black or white text with stronger
lines and syntax colors. On iOS, fonts and spacing follow the reader's
Dynamic Type size, including SwiftUI's `dynamicTypeSize`; set
`adjustsFontForContentSizeCategory` to `false` to turn that off, or call
`theme.scaled(for:)` when you use `SumiRenderer` directly.

Tables size their columns to their content. When a table is too wide,
columns with long text wrap first, down to their longest word, and past
that the table scrolls horizontally; the Android renderer does the same.

Task list boxes are read only until you pass `onTaskToggle`. The view does
not change the box by itself: it reports the list item's block id and the new
state, and `setTaskChecked` rewrites that one box in the Markdown source.

```swift
SumiView(markdown: note, onTaskToggle: { itemId, _, checked in
    if let updated = setTaskChecked(markdown: note, blockId: itemId, checked: checked) {
        note = updated
    }
})
```

Sumi does not download images. Pass an `imageLoader` (for example one built
on `URLSession`, Kingfisher or SDWebImage) to show them: a paragraph that
holds only an image becomes a full-width row, and other images are drawn in
the line, one line high. `onImageTap` reports taps on image rows. Without a
loader, images show as their alternative text.

Code blocks are highlighted when their language is one of C and C++
(including Objective-C), C#, Go, Java, JavaScript and TypeScript, JSON,
Kotlin, Python, Ruby, Rust, shell, SQL, Swift, TOML or YAML. The
`sumi-highlight` crate turns code into semantic tokens (keyword, string,
comment and so on) and the theme's `syntaxColors` colors them; set it to
`nil` (`null` on Android) for plain code. All languages together add about
40 KiB to the native library. To leave some out, build with
`SUMI_CARGO_ARGS="--no-default-features --features sumi-highlight/swift,sumi-highlight/kotlin"`
set for `scripts/build-xcframework.sh` or `scripts/build-android.sh`;
`scripts/size-report.sh` prints the size for each Android ABI.

### Math

With `ParseOptions.math`, LaTeX formulas in the syntax of KaTeX are drawn
natively: `$inline$`, `$$display$$` and fenced code blocks with the language
`math`, as on GitHub. A dollar amount such as `$5 and $10` stays text, and the
option is off by default, so that dollar signs are text unless a host asks
for math. In the IR an inline formula is one U+FFFC character with a `Math`
span that holds its source, and a formula on a line of its own is a `Math`
block. `sumi-math` lays a formula out once, as KaTeX would, with
[RaTeX](https://github.com/erweixin/RaTeX), and the views draw the result
with Core Graphics or an Android `Canvas` in the KaTeX fonts, which both
packages ship (about 530 KiB, SIL Open Font License). Formulas wider than the
view are shrunk to fit; a formula that cannot be laid out shows its source.

### Diagrams

With `ParseOptions.diagrams`, fenced code blocks with the language `mermaid`
are drawn as [Mermaid](https://mermaid.js.org) diagrams, natively and without
a WebView or JavaScript. In the IR such a block is a `Diagram` block that
holds the source; while streaming it is a code block until its fence closes.
`sumi-diagram` lays it out with
[mermaid-svg](https://github.com/xmiksay/mermaid), in colors taken from the
theme, and the views draw the result with Core Graphics or an Android
`Canvas` and the system font. A diagram wider than the view shrinks a little
and then scrolls sideways. Find searches its labels, screen readers read its
kind and labels, and a long press or right click copies the source.

- **Drawn:** flowchart, sequence, class, state, entity relationship, user
  journey, Gantt, pie, quadrant, requirement, Git graph, C4, mindmap,
  timeline, ZenUML, Sankey, XY chart, block, packet, kanban, architecture,
  radar and treemap.
- **Shown as code:** other kinds, a diagram with a mistake, and one that is
  too large (over 32 KiB of source or 500 lines between nodes).
- **Left out:** links and clicks on nodes, animations, shadows, gradients,
  the hand-drawn look and the ELK layout. Positions differ a little from Mermaid's own.

Diagrams are the `diagrams` feature of `sumi-ffi`, on by default. They add
about 2 MB to the native library for each ABI; leave the feature out of
`SUMI_CARGO_ARGS` to build without it, and diagrams show as code.

## Android

`android/sumi-compose` is a Jetpack Compose library for Android 8.0 (API 26)
or later:

```kotlin
@Composable
fun ChatMessage(reply: Flow<String>) {
    val stream = rememberSumiStreamState()
    LaunchedEffect(reply) {
        reply.collect { stream.push(it) }
        stream.finish()
    }
    SumiColumn(stream.blocks, onLinkTap = { url -> /* open url */ })
}
```

- `SumiDocument` lays blocks out in a `LazyColumn` keyed by block id, for
  long documents.
- `SumiColumn` lays them out in a plain `Column`, for short messages; one
  selection can span the whole message.
- `SumiStreamState` parses on a background thread and publishes blocks as
  Compose state.
- `SumiTheme.Light`, `SumiTheme.Dark`, `SumiTheme.HighContrastLight`,
  `SumiTheme.HighContrastDark` and `defaultSumiTheme(highContrast = ...)`
  set text styles, colors and spacing. Text sizes are in `sp`, so they
  follow the system font size.
- `SumiFindIndex` finds text in the rows of a document (paragraphs,
  headings, lists, code blocks and table cells, ignoring case);
  `findHighlights` highlights the matches and, with a new `revealId`,
  scrolls the current one into view, sideways too in code blocks and
  tables. The find colors are part of `SumiTheme`.
- `onTaskToggle` makes task list boxes toggleable; update the Markdown with
  `setTaskChecked`, as on Apple platforms.
- `imageContent` draws images with the image loader of your choice, for
  example Coil:

```kotlin
SumiColumn(
    markdown,
    imageContent = { image, modifier ->
        AsyncImage(model = image.url, contentDescription = null, modifier = modifier)
    },
    onImageTap = { url, alt -> /* show the image */ },
)
```

Build the native libraries, then the library:

```sh
scripts/build-android.sh            # needs the Android NDK and cargo-ndk
cd android && ./gradlew assembleRelease testDebugUnitTest
```

Unit tests run on the host JVM against the Rust library built for the host.

## Demo apps

The demo apps for iOS, macOS and Android have two pages:

- **Streaming** sends a chat-style reply into the view at a set rate (100
  tokens per second by default, adjustable) and shows the frame rate.
  Scroll while it streams: finished blocks stay where they are.
- **Long document** parses a document of about 14,000 lines off the main
  thread and shows it in a virtualized view.

Both use the text in [`demo/content`](demo/content).

```sh
# iOS and macOS (needs XcodeGen)
scripts/build-xcframework.sh
cd demo/apple && xcodegen && open SumiDemo.xcodeproj

# Android
scripts/build-android.sh
cd android && ./gradlew :demo:installDebug
```

## SumiApp

[`app`](app) holds SumiApp, a Markdown reader built on Sumi, for macOS
and Android; see [app/README.md](app/README.md) to build it.

## Development

```sh
cargo fmt --all --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
cargo run --release -p sumi-core --example bench
```

The streaming equivalence tests can be run against any folder of Markdown
files:

```sh
SUMI_CORPUS_DIR=/path/to/markdown cargo test --release -p sumi-core --test corpus -- --ignored
```

## License

Licensed under either of

- Apache License, Version 2.0 ([LICENSE-APACHE](LICENSE-APACHE))
- MIT license ([LICENSE-MIT](LICENSE-MIT))

at your option.

Unless you explicitly state otherwise, any contribution intentionally
submitted for inclusion in the work by you, as defined in the Apache-2.0
license, shall be dual licensed as above, without any additional terms or
conditions.
