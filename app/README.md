# SumiApp

SumiApp is a native Markdown reader built on Sumi: open a `.md` file and
read it, laid out by the system's own text engine, with no WebView. It
lives in this repository next to the library so that both change together.

The macOS app came first, then the Android app; the iOS and iPadOS app is
the newest.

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
- Opens folders with File > Open Folder (Shift-Command-O), File > Open
  Recent Folder, by dropping a folder on a window or on the Dock icon, from
  Finder (Open With > SumiApp; Finder stays the default app for folders),
  or with `open -a SumiApp path/to/folder`. A folder that already has a
  window brings that window to the front. A folder window lists
  the Markdown files in the folder and its subfolders on the left, the
  outline of the file being read in the middle and the file on the right.
  The list follows files being added, renamed and deleted, and each folder
  remembers which file was read last. Links to other files in the folder
  open in the same window.
- Renders with `SumiAppKit`: tables, task lists, images, highlighted code
  with a copy button, math formulas (`$...$`, `$$...$$` and `math` code
  blocks), Mermaid diagrams (`mermaid` code blocks), selectable text.
- An outline of the headings in the sidebar, following the section being
  read; click a heading to go to it.
- Find in the document with the system's find bar: Edit > Find > Find…
  (Command-F), Find Next and Find Previous (Command-G, Shift-Command-G) and
  Use Selection for Find (Command-E). It searches paragraphs, headings,
  lists, code blocks and table cells, one block or cell at a time,
  highlights the matches and scrolls to each one, sideways too in wide code
  blocks and tables. The text of images is not
  searched. It keeps up when the file changes on disk or another file of a
  folder is shown. This finds within the document being read; searching
  across files is not part of it.
- Links: `#heading` links scroll to the heading (GitHub-style anchors),
  links to other Markdown files open them in the reader, other files and
  web links open in their own apps.
- Images next to the file (`![](images/a.png)`) and web images.
- Reloads when the file changes on disk, keeping the scroll position.
- Remembers where you were in each file.
- View menu and Settings: appearance (system, light or dark), high contrast
  text, and text size (Command-plus, Command-minus, Command-0).
- Quick Look: press the space bar on a Markdown file in Finder (or use
  Quick Look in an Open panel) to see it rendered by Sumi, without opening
  the app.

### App Sandbox

The app runs in the App Sandbox, as the Mac App Store requires
([`SumiApp.entitlements`](apple/SumiApp.entitlements)): it can read only
the files and folders the user opens, drops on it or chooses, write only
the files the user names in a save panel (File > Export, SumiApp Pro), and
load web images. It never writes a document it shows.

- Open Recent and windows that come back after a restart work as before;
  the system keeps access to those files.
- Opened folders, however they were opened, are saved as security-scoped
  bookmarks, so Open Recent Folder and folder windows restored after a
  restart can read them again.
- A file opened on its own gives no access to the files next to it. When
  such a document shows images or links to files the app may not read, a
  bar above it offers to allow access to their folder. The folder chosen
  there is also saved as a bookmark, so the images show right away the next
  time, in any document inside it. Inside a folder window everything in
  the folder is readable from the start.

CI checks that the built app is signed with exactly these entitlements and
starts inside its sandbox container
([`scripts/check-sandbox.sh`](apple/scripts/check-sandbox.sh)). It also
checks that the app declares folders, that Launch Services offers it for
them, and that `open -a` opens folder windows, at launch and while
running, without a second window for the same folder
([`scripts/check-open-folder.sh`](apple/scripts/check-open-folder.sh)). Local builds
are signed to run locally; a release build signs with a team.

### Quick Look

`SumiQuickLook.appex`, embedded in the app's `Contents/PlugIns`, is a Quick
Look preview extension for `net.daringfireball.markdown` files. It draws the
file with `SumiAppKit` and the reader's theme, follows the system's light or
dark mode and its Increase Contrast setting, and uses the default text size
(the app's own settings live in its sandbox container, which the extension
cannot read).

The extension runs in its own App Sandbox
([`SumiQuickLook.entitlements`](apple/SumiQuickLook.entitlements)), with
read access to the previewed file only and no network:

- It reads at most the first 512 KB of a file. A longer file is cut where a
  paragraph ends, an open code block is closed, and a line at the end says
  how much of the file is shown. This keeps a preview within the memory and
  time Quick Look gives an extension.
- Images show when they are `data:` URLs or files the extension may read;
  web images are never loaded, so looking at a file tells no server about
  it. Images next to the file usually stay hidden, because Quick Look grants
  access to the file alone.
- Web and mail links open in their apps; links to other files do nothing.

There is no thumbnail extension yet: Finder keeps showing its own icon or
text thumbnail for Markdown files.

The extension appears once the app has been opened from a location the
system indexes, such as Applications; `qlmanage -r` reloads Quick Look
after a new build. CI checks that the extension is embedded and declared
correctly, is signed with exactly its entitlements, and can be registered
([`scripts/check-quicklook.sh`](apple/scripts/check-quicklook.sh)).

## Android

Requires Android 8.0 (API 26) or later. To build it, you need the Android
SDK, the NDK and `cargo-ndk`, as for the
[Android library](../README.md#android):

```sh
scripts/build-android.sh            # from the repository root, once
cd android && ./gradlew :sumi-app:installDebug
```

CI also keeps the debug APK of each run as an artifact (`SumiApp-debug-apk`).

What it does today:

- Opens Markdown and plain text files from the system's file picker (the
  Open file button), from other apps with Open with (a file manager, a
  mail attachment, Drive), and from Share: a shared file, or shared text,
  which is shown as it is.
- Recent files on the home screen, newest first. Files picked in the file
  picker stay readable after a restart; a file another app opened only
  lends access while the app runs, so when it can no longer be read the
  app says so and drops it from the list.
- Opens folders with the Open folder button (or Open folder… in the
  menu), through the system's folder picker. A folder lists the Markdown
  files in it and its subfolders as a tree, folders first, sorted as file
  managers sort names; hidden files and folders, `node_modules` and
  folders without Markdown files are left out, as on macOS, and at most
  5,000 files are listed. On phones the list is a screen of its own and a
  file opens over it, Back returning to the list; on screens 840 dp wide or
  more the list stays beside the file being read (and the outline joins
  them from 1,200 dp), and the file read last, or else a README or index
  file, is shown at once. Each folder remembers which file was read last.
  The list is read again when you come back to the app and with its
  refresh button. Recent folders are on the home screen and stay readable
  after a restart; one that is gone or can no longer be read is dropped.
- Renders with `sumi-compose`: tables, task lists, highlighted code with a
  copy button, math formulas (`$...$`, `$$...$$` and `math` code blocks),
  Mermaid diagrams (`mermaid` code blocks), selectable text. Images over HTTPS and `data:` images
  are shown, and so are images next to a file of an opened folder
  (`![](images/a.png)`). A file opened on its own gives no access to the
  files next to it, so its images show their alternative text.
- Contents: the headings of the file, in a drawer from the toolbar on
  phones and beside the text on screens 840 dp wide or more, marking the
  section being read; tap a heading to go to it.
- Find in the document: the search button in the toolbar (or Ctrl-F on a
  keyboard) puts a find bar in its place. It searches paragraphs,
  headings, lists, code blocks and table cells as you type, ignoring
  case, one block or cell at a time, highlights every match, shows which
  match is current ("3/12"), and the arrows (or Enter and Shift-Enter,
  Ctrl-G, F3) go to the next and previous match, scrolling to it, sideways
  too in wide code blocks and tables. The text of images is not searched.
  Back or Escape closes it. It keeps up when the file is read again, and
  it finds within the document being read only.
- Links: `#heading` links go to the heading (GitHub-style anchors, as on
  macOS), web and mail links open in their apps. In an opened folder,
  links to other Markdown files of the folder open them in its place, at
  the linked heading (a link starting with `/` starts at the top of the
  folder, as on GitHub); files opened on their own do not follow links to
  other files.
- Light and dark as the system is, with the wallpaper colors of Android 12
  and later; text sizes follow the system font size.
- Remembers where you were in each file, and reads the file again when
  you come back to the app, keeping the place.
- Files are read up to 16 MB, as UTF-8, UTF-16 with a byte order mark, or
  Windows-1252 when they are not valid UTF-8, like the macOS app.

Not yet on Android: links to files that are not Markdown, text size and
high contrast settings.

The app has no permissions but the network, for web images. CI builds the
release APK with R8 and checks that it holds the native library for every
ABI, declares Open with and Share for Markdown and text, and asks for no
other permission ([`scripts/check-apk.sh`](android/scripts/check-apk.sh)).

## iOS and iPadOS

Requires iOS or iPadOS 17 or later, Xcode and
[XcodeGen](https://github.com/yonaskolb/XcodeGen). One app runs on iPhone and
iPad, from the same XcodeGen project as the macOS app:

```sh
scripts/build-xcframework.sh        # from the repository root, once
cd app/apple && xcodegen && open SumiApp.xcodeproj   # scheme SumiApp-iOS
```

What it does today:

- Opens Markdown and plain text files from Open File on the home screen
  (the system's file picker: iCloud Drive, On My iPhone, other file
  providers), and from other apps: Open in SumiApp from the share sheet of
  Files, Mail and others. Files open where they are, without a copy, and
  are only read. A file in iCloud Drive that is not on the device yet is
  downloaded first.
- Recent files on the home screen, newest first. Each is kept as a
  bookmark, so it opens again after a restart, also once it was moved or
  renamed; one that is gone is dropped from the list. Swipe to remove one,
  or clear them all from the menu.
- Opens folders with Open Folder on the home screen, through the system's
  folder picker. A folder lists the Markdown files in it and its
  subfolders as a tree, folders first, sorted as Finder sorts names;
  hidden files and folders, `node_modules` and folders without Markdown
  files are left out, as on macOS and Android, and at most 5,000 files are
  listed. On an iPhone, and in narrow iPad windows, the list is a screen
  of its own and a file opens over it, Back returning to the list; on an
  iPad the list stays beside the file, and the outline joins them when
  the window is wide enough. The file read last, or else a README or
  index file, is shown at once on an iPad. Each folder remembers which
  file was read last. The list is read again when you come back to the
  app, and with pull to refresh or the refresh button. Recent folders are
  on the home screen above recent files and stay readable after a
  restart; one that is gone says so and can be removed.
- Renders with `SumiUIKit`: tables, task lists, highlighted code with a
  copy button, math formulas (`$...$`, `$$...$$` and `math` code blocks),
  Mermaid diagrams (`mermaid` code blocks), selectable text, web and `data:` images.
- Contents: the headings of the file. On an iPhone, and in narrow iPad
  windows, the Contents button opens them in a sheet; on an iPad (any
  window with the regular width) they stay beside the text, and the same
  button hides or shows them. The section being read is marked; tap a
  heading to go to it.
- Find in the document with the system's find navigator: the search
  button in the toolbar, or Command-F on a keyboard. It finds as you type,
  ignoring case unless asked to match it, also at the start of words or
  whole words only, in paragraphs, headings, lists, code blocks and table
  cells, one block or cell at a time (at most 10,000 matches). Every match
  is marked, the navigator shows which one is current and its arrows (or
  Return) go to the next and previous one, scrolling to it, sideways too
  in wide code blocks and tables. The text of images is not searched. It
  starts at the first match from the text being read, keeps up when the
  file is read again, and finds within the document being read only.
- Links: `#heading` links go to the heading (GitHub-style anchors, as on
  macOS), web and mail links open in their apps. In an opened folder,
  links to other Markdown files of the folder open them in its place, at
  the linked heading, and images next to a file are shown; files opened
  on their own do not follow links to other files.
- Light and dark as the system is, with stronger text and syntax colors
  when Increase Contrast is on; text sizes follow Dynamic Type.
- Remembers where you were in each file, and reads the file again when
  you come back to the app, keeping the place.
- Several windows on iPad, each with its own file, with SumiApp Pro.
- Files are read up to 16 MB, as UTF-8, UTF-16 with a byte order mark, or
  Windows-1252 when they are not valid UTF-8, like the other apps.

Not yet on iOS and iPadOS: links to files that are not Markdown, and text
shared as text rather than as a file (that needs a share extension).

CI tests the app on an iPhone and an iPad simulator: `SumiReaderKit` and
the `SumiUIKit` scrolling it relies on, and UI tests that open a document,
go to a heading from the contents, find a word in it, list it in the
recent files and come back to the same place after a restart, and open a
folder and follow a link between its files
([`iOSUITests`](apple/iOSUITests)).

## SumiApp Pro

Reading is free. SumiApp Pro is one in-app purchase, with no subscription
and no account, that adds features for people who read a lot: tabs and
windows, search across a folder, their own themes, and export to PDF and
HTML. The features come one pull request at a time; this part is the
purchase itself.

### Mac, iPhone and iPad

- SumiApp > SumiApp Pro… on the Mac, and the Pro button at the top of the
  home screen on iPhone and iPad, show what Pro adds, its price in the
  buyer's currency, Buy, and Restore Purchases.
- The purchase is the non-consumable `agency.kumi.sumi.app.pro`, bought
  and kept with StoreKit 2. The Mac and iOS apps share their bundle
  identifier, so they can be one App Store app with Universal Purchase:
  bought once, Pro is unlocked on every Mac, iPhone and iPad with the same
  Apple Account. Purchases from another device, approvals of Ask to Buy,
  refunds and restores reach the app while it runs.
- Run from Xcode, both schemes buy from a local test store,
  [`SumiApp.storekit`](apple/SumiApp.storekit) (6.99 USD), and never reach
  the App Store. Xcode's Debug > StoreKit > Manage Transactions shows and
  refunds those purchases.
- In App Store Connect the product needs to exist with the same
  identifier before a TestFlight or App Store build can sell it; its price
  and any launch price are set there, not in the code.

The tests buy Pro in the local test store inside the app, where
StoreKitTest works: the price loads, Buy unlocks Pro, a refund locks it
again and an earlier purchase is found
([`ProStoreTests.swift`](apple/iOSTests/ProStoreTests.swift)). The iOS
26.5 simulator that CI has does not hand the test store to StoreKit
(Apple's FB22237318), so these tests are skipped on exactly that error and
fail on any other; they run where the simulator works. UI tests check the
Pro sheet, locked and unlocked; debug builds take
`SUMI_UITEST_PRO=unlocked` from them, since they run in a process of their
own. The rules that decide whether Pro is unlocked are tested in
`SumiReaderKit`.

### Android

- The star button at the top of the home screen opens SumiApp Pro: what it
  adds, its price in the buyer's currency from Google Play, Buy, and
  Restore purchase.
- The purchase is the one-time product `agency.kumi.sumi.app.pro`, bought
  with Google Play Billing (Play Billing Library 8). It unlocks Pro on the
  Android devices of the same Google account. Google Play and the App
  Store cannot share a purchase without an account of our own, which the
  plan rules out, so Android is bought separately from the Apple devices.
- The app asks Google Play for its purchases when it starts and when it
  comes back, so purchases from another device, payments that complete
  later (cash at a shop, for instance) and refunds are seen. A completed
  purchase is acknowledged at once, as Google Play requires within three
  days.
- In Play Console the product needs to exist with the same identifier
  before a test or store build can sell it; its price and any launch
  price are set there. License testers can buy it without being charged.

Tests use a store in memory in place of Google Play, which Robolectric
does not have: buying, a cancelled purchase screen, a pending payment, an
earlier purchase, a refund and Google Play being unavailable
([`ProStoreTest`](android/src/test/kotlin/agency/kumi/sumi/app/pro/ProStoreTest.kt),
[`ProAppTest`](android/src/test/kotlin/agency/kumi/sumi/app/ProAppTest.kt)).

### Search a whole folder

In a folder, the search field (in the sidebar on the Mac, at the top of
the folder on iPhone and iPad, and the search button on Android) finds
words in every Markdown file of the folder, as find in a document does:
in paragraphs, headings, lists, quotes, code blocks and table cells, one
block or cell at a time, ignoring case (and, on Apple devices, accents).
The results replace the file list, file by file in the list's order, each
hit with the heading of its section and the line around the match; a hit
opens its file there. At most 20 hits are listed per file, with a count of
the rest, and the search stops at 2,000 matches. Each file is read and
parsed once and kept until it changes, so typing a longer word does not
read the folder again.

Without Pro the search field is there and says what Pro adds, with a way to
the Pro screen; find in a document stays free. CI searches a folder in the
iOS UI tests and in the Android tests, with Pro and without.

### Export to HTML and PDF

- **HTML:** File > Export as HTML… (Shift-Command-E) on the Mac, the
  More menu of the reader on iPhone and iPad, and Export as HTML… in the
  reader's menu on Android save the document as one HTML page made by
  Sumi in Rust ([`sumi-html`](../crates/sumi-html)): the same Markdown
  reading as the reader, headings with GitHub-style anchors so that
  `#heading` links work, code highlighted by Sumi's highlighter, a small
  style sheet with the reader's light and dark looks, Mermaid diagrams
  drawn as SVG, and formulas kept as
  their LaTeX source (with the `\(...\)` and `\[...\]` delimiters that
  KaTeX's and MathJax's auto-render read). Links to images stay relative to
  the document, so the page shows them when it is saved next to it.
- **PDF:** File > Export as PDF… on the Mac and Export as PDF… on iPhone and
  iPad lay that page out on Letter pages with the system's print system
  (`DocumentPDF` in `SumiReaderKit`), in the light look as on paper. On
  Android, Print or save as PDF… opens the system's print dialog, whose
  Save as PDF makes the file.

Without Pro the menu items show what Pro adds instead. CI checks the HTML
in Rust, through the C and Kotlin bindings and in the apps, makes PDFs on
macOS and the iOS simulator and reads their text back, and the iOS and
Android tests export from the reader's menu.

### Tabs and windows

Without Pro the app keeps one window; with Pro, as many as you like.

- **Mac:** document and folder windows (`ContentWindows`). Without Pro a
  new window takes the place of the one before, and a bar in it says so
  and offers Pro. With Pro the system's tabs are on
  (`NSWindow.allowsAutomaticWindowTabbing`): Window > Merge All Windows,
  the tab bar, and documents opening in tabs when System Settings >
  Desktop & Dock asks for tabs.
- **iPad:** windows (`SceneWindows`). Without Pro, a window that opens
  closes the app's other windows on screen and says why.
- **Android:** with Pro, a file opened while another is shown gets a tab
  of its own, in a row under the top bar; a file that has a tab goes back
  to it, Back or the tab's close button closes a tab, and opening a folder
  closes the tabs. Open in new window in the reader's menu opens the file
  in another window of the app, beside this one in split screen or as a
  window of its own on a tablet or in desktop windowing.

CI checks on the Mac that, without Pro, opening a folder and a file keeps
one window, and with Pro opens more (`check-open-folder.sh`). The Android
tests open files in tabs, close them, and open a new window, with Pro and
without. iPad windows are not tested: the simulator in CI opens one.

### Your own themes

A theme sets the font (the system's, serif, rounded or monospaced), the
line spacing, how many characters a line may hold, and the colors of text,
page, links and code, with colors of its own for dark mode or SumiApp's
dark colors. Themes are in Settings > Themes on the Mac, Themes… in the
reader's More menu on iPhone and iPad, and Themes… in the reader's menu on
Android: pick the one documents use, make a new one from a sepia starting
point, change, duplicate or delete one, or share one as a `.sumitheme`
file. The file is a small JSON file (`format` `sumi-theme`, `version` 1)
that every platform reads the same way, so a theme made on a Mac works on
Android; a file written by hand works too, with values out of range brought
into range.

A line length makes the side margins of a wide window grow (`readableWidth`
of the AppKit and UIKit document views), so the scroller stays at the edge.
With Increase Contrast on, documents keep the theme's font and spacing but
use the high contrast colors. Without Pro the themes stay saved, documents
use SumiApp's own look, and the themes screen says what Pro adds. CI tests
reading theme files on both platforms, how a theme turns into the
document's look, and making and choosing a theme in the iOS UI tests and
the Android tests.

### Building with Pro unlocked

The code of Pro is open source like the rest of the app. A build from
source can unlock it without buying:

```sh
# Mac, iPhone and iPad
cd app/apple && xcodegen
xcodebuild -project SumiApp.xcodeproj -scheme SumiApp SUMI_PRO_UNLOCKED=YES
# Android
cd android && ./gradlew :sumi-app:installDebug -PsumiProUnlocked=true
```

The Pro screen then says that Pro is unlocked in this build. The SumiApp
name and icon are not part of the open source license; a build published
by someone else needs a name and icon of its own.

## Layout

| Path | Contents |
| :--- | :--- |
| `apple/project.yml` | XcodeGen project for the app. |
| `apple/Shared` | SwiftUI code shared by macOS, iOS and iPadOS: the document type, the document and folder models, the reader's theme, image loading, file and folder watching, the outline and the file list, and SumiApp Pro (its App Store purchase and screen). |
| `apple/SumiApp.storekit` | The local test store for SumiApp Pro, used when running from Xcode and by the UI tests. |
| `apple/macOS` | The macOS app: windows, the Sumi view, menus, settings, and the folders the user gave access to. |
| `apple/iOS` | The iOS and iPadOS app: the home screen with recent files and folders, a folder's file list, the reader with its contents and find, and the Sumi view. |
| `apple/iOSTests` | Tests that run inside the iOS app: buying SumiApp Pro in the local test store. |
| `apple/iOSUITests` | UI tests of the iOS and iPadOS app, run on an iPhone and an iPad simulator. |
| `apple/SumiReaderKit` | Logic that draws nothing on screen (reading and decoding files, resolving links and images, heading anchors, reading positions, recent files, listing folders, folder bookmarks and access, the part of a file a preview shows, whether Pro is unlocked, folder search, PDF export), tested with `swift test --package-path app/apple/SumiReaderKit`, on macOS and on the iOS simulator. |
| `apple/QuickLook` | The Quick Look preview extension. |
| `apple/SumiApp.entitlements` | The App Sandbox entitlements of the app. |
| `apple/SumiQuickLook.entitlements` | The App Sandbox entitlements of the Quick Look extension. |
| `android` | The Android app, a Gradle module (`:sumi-app`) of the build in [`android`](../android), next to the library and the demo. |
| `android/src/main/kotlin/agency/kumi/sumi/app/reader` | Logic that draws nothing (decoding files, reading them through the content resolver, listing folders, paths and links inside them, heading anchors, the outline, recent files and folders, the file read last in each folder, reading positions, whether Pro is unlocked), tested on the JVM and with Robolectric. |
| `android/src/main/kotlin/agency/kumi/sumi/app/pro` | SumiApp Pro: Google Play Billing behind an interface, and the store the screens read. |
| `android/src/main/kotlin/agency/kumi/sumi/app/ui` | The Compose screens: home with recent files and folders, a folder's file list, the reader, the outline and images. |


## How the app sits in this repository

- The app is not part of the root `Package.swift`. Projects that add Sumi
  as a Swift package get the library products only; the app is a separate
  XcodeGen project with its own small package, `SumiReaderKit`.
- CI builds the app and runs the `SumiReaderKit` tests in the `apple` job,
  after the library tests, on every pull request. The app build reuses the
  library's XCFramework from that job, and a change to the library alone
  can break the app, so the app is checked on every change rather than only
  when files under `app/` change.
- The Android app is a module of the Gradle build in `android/`, so the
  `android` CI job tests it with Robolectric, lints it and builds its APKs
  on every pull request, with the library it is built on. It is not
  published with the library.
- The `ios` CI job builds the library for the simulator and runs the
  `SumiUIKit` tests, the `SumiReaderKit` tests and the app's UI tests on an
  iPhone and an iPad simulator, on every pull request.
- The macOS and iOS apps share the bundle identifier
  `agency.kumi.sumi.app`, so that they can be one App Store app.
- The app has its own version numbers. Library releases are tagged
  `vX.Y.Z`; app releases are tagged `app-vX.Y.Z`, starting with `app-v0.1.0`, for
  macOS, iOS, iPadOS and Android alike.
