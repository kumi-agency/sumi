# SumiApp

SumiApp is a native Markdown reader built on Sumi: open a `.md` file and
read it, laid out by the system's own text engine, with no WebView. It
lives in this repository next to the library so that both change together.

The macOS app comes first; iOS, iPadOS and Android follow.

## macOS

Requires macOS 13 or later, Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
scripts/build-xcframework.sh        # from the repository root, once
cd app/apple && xcodegen && open SumiApp.xcodeproj
```

What it does today:

- Opens Markdown files from File > Open, File > Open Recent, Finder (Open
  With, or as the default app for `.md`), the Dock icon, or by dropping them
  on a window. Plain text files open too.
- Renders with `SumiAppKit`: tables, task lists, images, highlighted code
  with a copy button, selectable text.
- An outline of the headings in the sidebar, following the section being
  read; click a heading to go to it.
- Links: `#heading` links scroll to the heading (GitHub-style anchors),
  links to other Markdown files open them in the reader, other files and
  web links open in their own apps.
- Images next to the file (`![](images/a.png)`) and web images.
- Reloads when the file changes on disk, keeping the scroll position.
- Remembers where you were in each file.
- View menu and Settings: appearance (system, light or dark), high contrast
  text, and text size (Command-plus, Command-minus, Command-0).

The app is not sandboxed yet, so links and images next to the file work
without asking for folder access. The Mac App Store build will need the
sandbox and an "open folder" flow that grants access to a folder.

## Layout

| Path | Contents |
| :--- | :--- |
| `apple/project.yml` | XcodeGen project for the app. |
| `apple/Shared` | SwiftUI code meant to be shared with iOS and iPadOS: the document type, the document model and file watching, the outline. |
| `apple/macOS` | The macOS app: windows, the Sumi view, menus and settings. |
| `apple/SumiReaderKit` | Logic that draws nothing (decoding files, resolving links and images, heading anchors, reading positions), tested with `swift test --package-path app/apple/SumiReaderKit`. |


## How the app sits in this repository

- The app is not part of the root `Package.swift`. Projects that add Sumi
  as a Swift package get the library products only; the app is a separate
  XcodeGen project with its own small package, `SumiReaderKit`.
- CI builds the app and runs the `SumiReaderKit` tests in the `apple` job,
  after the library tests, on every pull request. The app build reuses the
  library's XCFramework from that job, and a change to the library alone
  can break the app, so the app is checked on every change rather than only
  when files under `app/` change.
- The app has its own version numbers. Library releases are tagged
  `vX.Y.Z`; app releases are tagged `app-vX.Y.Z`, starting with `app-v0.1.0`.
