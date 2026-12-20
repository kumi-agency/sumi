import Foundation
import SumiReaderKit
import XCTest

final class FolderPathsTests: XCTestCase {
    private func url(_ path: String) -> URL { URL(fileURLWithPath: path) }

    func testContainsComparesWholeComponents() {
        XCTAssertTrue(FolderPaths.contains(url("/a/b"), url("/a/b/c/d.md")))
        XCTAssertTrue(FolderPaths.contains(url("/a/b/"), url("/a/b")))
        XCTAssertTrue(FolderPaths.contains(url("/"), url("/a")))
        XCTAssertFalse(FolderPaths.contains(url("/a/b"), url("/a/bc/d.md")))
        XCTAssertFalse(FolderPaths.contains(url("/a/b/c"), url("/a/b")))
        XCTAssertTrue(FolderPaths.contains(url("/a/b"), url("/a/b/c/../d.md")))
    }

    func testRelativePath() {
        XCTAssertEqual(FolderPaths.relativePath(of: url("/docs/guide/intro.md"), in: url("/docs")), "guide/intro.md")
        XCTAssertEqual(FolderPaths.relativePath(of: url("/docs"), in: url("/docs")), "")
        XCTAssertNil(FolderPaths.relativePath(of: url("/other/a.md"), in: url("/docs")))
    }

    func testCommonAncestor() {
        XCTAssertEqual(FolderPaths.path(FolderPaths.commonAncestor(url("/u/docs/guide"), url("/u/docs/assets"))), "/u/docs")
        XCTAssertEqual(FolderPaths.path(FolderPaths.commonAncestor(url("/u/docs"), url("/u/docs/img"))), "/u/docs")
        XCTAssertEqual(FolderPaths.path(FolderPaths.commonAncestor(url("/a"), url("/b"))), "/")
    }
}

/// Bookmarks that hold a path, resolved through a table so that tests can
/// move folders.
private final class FakeBookmarks {
    var moved: [String: String] = [:]
    var stale: Set<String> = []
    var broken: Set<String> = []

    func make(_ url: URL) throws -> Data { Data(FolderPaths.path(url).utf8) }

    func resolve(_ data: Data) throws -> (url: URL, isStale: Bool) {
        let path = String(decoding: data, as: UTF8.self)
        if broken.contains(path) { throw CocoaError(.fileNoSuchFile) }
        return (URL(fileURLWithPath: moved[path] ?? path, isDirectory: true), stale.contains(path))
    }
}

final class FolderBookmarksTests: XCTestCase {
    private let suite = "SumiReaderKitTests.FolderBookmarks"
    private var defaults: UserDefaults!
    private var fake: FakeBookmarks!

    override func setUp() {
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite)
        fake = FakeBookmarks()
    }

    override func tearDown() {
        UserDefaults().removePersistentDomain(forName: suite)
    }

    private func store(_ key: String = "Folders", limit: Int = 10) -> FolderBookmarks {
        let fake = self.fake!
        return FolderBookmarks(
            defaults: defaults, key: key, limit: limit,
            makeBookmark: { try fake.make($0) }, resolveBookmark: { try fake.resolve($0) })
    }

    func testKeepsTheMostRecentFoldersFirst() throws {
        let folders = store(limit: 2)
        try folders.add(URL(fileURLWithPath: "/u/a"))
        try folders.add(URL(fileURLWithPath: "/u/b"))
        try folders.add(URL(fileURLWithPath: "/u/a/"))
        XCTAssertEqual(store().entries.map(\.path), ["/u/a", "/u/b"])
        try folders.add(URL(fileURLWithPath: "/u/c"))
        XCTAssertEqual(folders.entries.map(\.path), ["/u/c", "/u/a"])
        XCTAssertEqual(folders.entries.first?.name, "c")
        folders.touch(path: "/u/a")
        XCTAssertEqual(folders.entries.map(\.path), ["/u/a", "/u/c"])
        folders.remove(path: "/u/a")
        XCTAssertEqual(folders.entries.map(\.path), ["/u/c"])
        folders.removeAll()
        XCTAssertTrue(folders.entries.isEmpty)
    }

    func testFindsTheFoldersThatHoldAFile() throws {
        let folders = store()
        try folders.add(URL(fileURLWithPath: "/u/docs"))
        try folders.add(URL(fileURLWithPath: "/u/docs/guide"))
        try folders.add(URL(fileURLWithPath: "/u/doc"))
        XCTAssertEqual(
            folders.entries(covering: URL(fileURLWithPath: "/u/docs/guide/a.md")).map(\.path),
            ["/u/docs/guide", "/u/docs"])
        XCTAssertEqual(folders.entries(covering: URL(fileURLWithPath: "/u/docs")).map(\.path), ["/u/docs"])
        XCTAssertTrue(folders.entries(covering: URL(fileURLWithPath: "/u/other.md")).isEmpty)
    }

    func testRefreshReplacesAStaleBookmarkInPlace() throws {
        let folders = store()
        try folders.add(URL(fileURLWithPath: "/u/old"))
        try folders.add(URL(fileURLWithPath: "/u/b"))
        let entry = try XCTUnwrap(folders.entries.last)
        folders.refresh(entry, with: URL(fileURLWithPath: "/u/new"))
        XCTAssertEqual(folders.entries.map(\.path), ["/u/b", "/u/new"])
        XCTAssertEqual(folders.entries.last?.bookmark, Data("/u/new".utf8))
    }
}

final class FolderAccessTests: XCTestCase {
    private let suite = "SumiReaderKitTests.FolderAccess"
    private var defaults: UserDefaults!
    private var fake: FakeBookmarks!
    private var started: [String] = []

    override func setUp() {
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite)
        fake = FakeBookmarks()
        started = []
    }

    override func tearDown() {
        UserDefaults().removePersistentDomain(forName: suite)
    }

    private func store(_ key: String) -> FolderBookmarks {
        let fake = self.fake!
        return FolderBookmarks(
            defaults: defaults, key: key, limit: 10,
            makeBookmark: { try fake.make($0) }, resolveBookmark: { try fake.resolve($0) })
    }

    private func access(_ stores: [FolderBookmarks], allow: Bool = true) -> FolderAccess {
        FolderAccess(stores: stores) { [unowned self] url in
            self.started.append(FolderPaths.path(url))
            return allow
        }
    }

    func testStartsAccessToTheDeepestSavedFolderOnce() throws {
        let recent = store("Recent")
        let granted = store("Granted")
        try recent.add(URL(fileURLWithPath: "/u/docs"))
        try granted.add(URL(fileURLWithPath: "/u/docs/guide"))
        // A new session: nothing is accessible until asked for.
        let folders = access([recent, granted])
        XCTAssertTrue(folders.startAccess(covering: URL(fileURLWithPath: "/u/docs/guide/img/a.png")))
        XCTAssertEqual(started, ["/u/docs/guide"])
        XCTAssertTrue(folders.startAccess(covering: URL(fileURLWithPath: "/u/docs/guide/b.md")))
        XCTAssertEqual(started, ["/u/docs/guide"])
        XCTAssertTrue(folders.startAccess(covering: URL(fileURLWithPath: "/u/docs/README.md")))
        XCTAssertEqual(started, ["/u/docs/guide", "/u/docs"])
        XCTAssertFalse(folders.startAccess(covering: URL(fileURLWithPath: "/u/elsewhere/a.md")))
    }

    func testAGrantedFolderIsAccessibleRightAway() throws {
        let granted = store("Granted")
        let folders = access([granted])
        try folders.grant(URL(fileURLWithPath: "/u/notes"), in: granted)
        XCTAssertTrue(folders.startAccess(covering: URL(fileURLWithPath: "/u/notes/a.md")))
        XCTAssertEqual(started, [])
        XCTAssertEqual(granted.entries.map(\.path), ["/u/notes"])
    }

    func testFallsBackWhenABookmarkNoLongerWorks() throws {
        let granted = store("Granted")
        try granted.add(URL(fileURLWithPath: "/u"))
        try granted.add(URL(fileURLWithPath: "/u/gone"))
        fake.broken = ["/u/gone"]
        XCTAssertTrue(access([granted]).startAccess(covering: URL(fileURLWithPath: "/u/gone/a.md")))
        XCTAssertEqual(started, ["/u"])
    }

    func testRefusedAccessIsNotAccess() throws {
        let granted = store("Granted")
        try granted.add(URL(fileURLWithPath: "/u/a"))
        let folders = access([granted], allow: false)
        XCTAssertFalse(folders.startAccess(covering: URL(fileURLWithPath: "/u/a/b.md")))
    }

    func testAStaleBookmarkIsSavedAgain() throws {
        let granted = store("Granted")
        try granted.add(URL(fileURLWithPath: "/u/old"))
        fake.stale = ["/u/old"]
        fake.moved = ["/u/old": "/u/new"]
        let folders = access([granted])
        // The folder moved, so it no longer holds the old path...
        XCTAssertFalse(folders.startAccess(covering: URL(fileURLWithPath: "/u/old/a.md")))
        // ...but it is saved under its new path and is now accessible.
        XCTAssertEqual(granted.entries.map(\.path), ["/u/new"])
        XCTAssertTrue(folders.startAccess(covering: URL(fileURLWithPath: "/u/new/a.md")))
        XCTAssertEqual(started, ["/u/new"])
    }
}

final class FileAccessTests: XCTestCase {
    func testTellsRefusedFromMissing() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let readable = folder.appendingPathComponent("a.md")
        try Data("# A".utf8).write(to: readable)
        let locked = folder.appendingPathComponent("b.md")
        try Data("# B".utf8).write(to: locked)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: locked.path) }

        XCTAssertFalse(FileAccess.isDenied(readable))
        XCTAssertFalse(FileAccess.isDenied(folder))
        XCTAssertFalse(FileAccess.isDenied(folder.appendingPathComponent("missing.md")))
        if getuid() != 0 {
            XCTAssertTrue(FileAccess.isDenied(locked))
        }
    }
}

final class FolderListingTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func write(_ path: String) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("# \(path)".utf8).write(to: url)
    }

    private func names(_ nodes: [FileNode]) -> [String] {
        nodes.map { node in
            guard let children = node.children else { return node.name }
            return "\(node.name)/[\(names(children).joined(separator: ", "))]"
        }
    }

    func testListsMarkdownFilesFoldersFirst() throws {
        for path in [
            "b.md", "A.markdown", "notes.txt", "README.md", "file10.md", "file9.md",
            "guide/intro.md", "guide/deep/more.mdown", "images/cat.png",
            ".hidden/secret.md", ".draft.md", "node_modules/pkg/README.md",
            "Bundle.app/Contents/x.md", "empty/sub/notes.txt",
        ] {
            try write(path)
        }
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("link"), withDestinationURL: root.appendingPathComponent("guide"))

        let listing = FolderListing.scan(root)
        XCTAssertEqual(
            names(listing.nodes),
            ["guide/[deep/[more.mdown], intro.md]", "A.markdown", "b.md", "file9.md", "file10.md", "README.md"])
        XCTAssertFalse(listing.truncated)
        XCTAssertEqual(listing.files.count, 7)
        XCTAssertEqual(listing.defaultFile?.lastPathComponent, "README.md")

        let intro = root.appendingPathComponent("guide/intro.md")
        XCTAssertEqual(listing.file(matching: URL(fileURLWithPath: intro.path)), listing.files[1])
        XCTAssertNil(listing.file(matching: root.appendingPathComponent("notes.txt")))
        XCTAssertTrue(listing.isFolder(root.appendingPathComponent("guide")))
        XCTAssertFalse(listing.isFolder(intro))
        XCTAssertEqual(
            listing.folders(containing: root.appendingPathComponent("guide/deep/more.mdown")).map(\.lastPathComponent),
            ["guide", "deep"])
    }

    func testDefaultFileWithoutAReadme() throws {
        try write("z.md")
        try write("sub/a.md")
        try write("index.md")
        XCTAssertEqual(FolderListing.scan(root).defaultFile?.lastPathComponent, "index.md")
        try FileManager.default.removeItem(at: root.appendingPathComponent("index.md"))
        XCTAssertEqual(FolderListing.scan(root).defaultFile?.lastPathComponent, "a.md")
        XCTAssertNil(FolderListing.empty.defaultFile)
    }

    func testStopsAtTheLimit() throws {
        for index in 0..<5 { try write("f\(index).md") }
        let listing = FolderListing.scan(root, limit: 3)
        XCTAssertEqual(listing.files.count, 3)
        XCTAssertTrue(listing.truncated)
        XCTAssertFalse(FolderListing.scan(root, limit: 5).truncated)
    }

    func testAMissingFolderIsEmpty() {
        XCTAssertEqual(FolderListing.scan(root.appendingPathComponent("missing")), .empty)
    }
}

final class FolderSelectionsTests: XCTestCase {
    private let suite = "SumiReaderKitTests.FolderSelections"
    private var defaults: UserDefaults!

    override func setUp() {
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        UserDefaults().removePersistentDomain(forName: suite)
    }

    func testRemembersTheLastFileOfEachFolder() {
        let selections = FolderSelections(defaults: defaults, limit: 2)
        let docs = URL(fileURLWithPath: "/u/docs", isDirectory: true)
        selections.setFile(URL(fileURLWithPath: "/u/docs/guide/intro.md"), in: docs)
        XCTAssertEqual(FolderSelections(defaults: defaults).file(in: docs)?.path, "/u/docs/guide/intro.md")
        selections.setFile(URL(fileURLWithPath: "/elsewhere/a.md"), in: docs)
        XCTAssertNil(selections.file(in: docs))
        selections.setFile(URL(fileURLWithPath: "/a/1.md"), in: URL(fileURLWithPath: "/a"))
        selections.setFile(URL(fileURLWithPath: "/b/1.md"), in: URL(fileURLWithPath: "/b"))
        selections.setFile(URL(fileURLWithPath: "/c/1.md"), in: URL(fileURLWithPath: "/c"))
        XCTAssertNil(selections.file(in: URL(fileURLWithPath: "/a")))
        XCTAssertEqual(selections.file(in: URL(fileURLWithPath: "/c"))?.path, "/c/1.md")
    }
}

final class RecentFilesTests: XCTestCase {
    private let suite = "SumiReaderKitTests.RecentFiles"
    private var defaults: UserDefaults!
    private var fake: FakeBookmarks!
    private var started: [String] = []

    override func setUp() {
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite)
        fake = FakeBookmarks()
        started = []
    }

    override func tearDown() {
        UserDefaults().removePersistentDomain(forName: suite)
    }

    private func recent() -> RecentFiles {
        let fake = self.fake!
        let store = FolderBookmarks(
            defaults: defaults, key: "RecentFiles", limit: 3,
            makeBookmark: { try fake.make($0) }, resolveBookmark: { try fake.resolve($0) })
        return RecentFiles(store: store) { [unowned self] url in
            self.started.append(FolderPaths.path(url))
            return true
        }
    }

    func testOpeningPutsTheFileFirstAndStartsAccess() throws {
        let files = recent()
        files.add(URL(fileURLWithPath: "/u/a.md"))
        files.add(URL(fileURLWithPath: "/u/b.md"))
        XCTAssertEqual(files.entries.map(\.path), ["/u/b.md", "/u/a.md"])

        let a = try XCTUnwrap(files.entries.last)
        XCTAssertEqual(files.open(a).map(FolderPaths.path), "/u/a.md")
        XCTAssertEqual(started, ["/u/a.md"])
        XCTAssertEqual(recent().entries.map(\.path), ["/u/a.md", "/u/b.md"])
    }

    func testKeepsOnlyTheNewest() {
        let files = recent()
        for name in ["a", "b", "c", "d"] { files.add(URL(fileURLWithPath: "/u/\(name).md")) }
        XCTAssertEqual(files.entries.map(\.path), ["/u/d.md", "/u/c.md", "/u/b.md"])
    }

    func testAMovedFileOpensFromItsNewPlace() throws {
        let files = recent()
        files.add(URL(fileURLWithPath: "/u/old.md"))
        files.add(URL(fileURLWithPath: "/u/other.md"))
        fake.moved["/u/old.md"] = "/u/new.md"
        fake.stale.insert("/u/old.md")
        let old = try XCTUnwrap(files.entries.last)
        XCTAssertEqual(files.open(old).map(FolderPaths.path), "/u/new.md")
        XCTAssertEqual(files.entries.map(\.path), ["/u/new.md", "/u/other.md"])
    }

    func testAFileThatIsGoneIsForgotten() throws {
        let files = recent()
        files.add(URL(fileURLWithPath: "/u/gone.md"))
        fake.broken.insert("/u/gone.md")
        let gone = try XCTUnwrap(files.entries.first)
        XCTAssertNil(files.open(gone))
        XCTAssertTrue(files.entries.isEmpty)
        XCTAssertTrue(started.isEmpty)
    }

    func testRealBookmarkToAFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("notes.md")
        try Data("# Notes".utf8).write(to: file)

        // Plain bookmarks: the test runs outside the App Sandbox on macOS.
        let store = FolderBookmarks(
            defaults: defaults, key: "Real", limit: 5,
            makeBookmark: { try $0.bookmarkData() },
            resolveBookmark: { data in
                var isStale = false
                let url = try URL(resolvingBookmarkData: data, bookmarkDataIsStale: &isStale)
                return (url, isStale)
            })
        let files = RecentFiles(store: store) { _ in true }
        files.add(file)
        let entry = try XCTUnwrap(files.entries.first)
        let opened = try XCTUnwrap(files.open(entry))
        XCTAssertEqual(try DocumentReading.read(opened), "# Notes")
    }
}

final class DocumentReadingTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    func testReadsAndDecodes() throws {
        let file = folder.appendingPathComponent("a.md")
        try Data([0x63, 0x61, 0x66, 0xE9]).write(to: file)
        XCTAssertEqual(try DocumentReading.read(file), "café")
    }

    func testRefusesLargeFiles() throws {
        let file = folder.appendingPathComponent("big.md")
        try Data(repeating: 0x61, count: 101).write(to: file)
        XCTAssertEqual(try DocumentReading.read(file, limit: 101).count, 101)
        XCTAssertThrowsError(try DocumentReading.read(file, limit: 100)) { error in
            XCTAssertEqual(error as? DocumentReading.Failure, .tooLarge(bytes: 101))
        }
    }

    func testRefusesFoldersAndMissingFiles() {
        XCTAssertThrowsError(try DocumentReading.read(folder)) { error in
            XCTAssertEqual(error as? DocumentReading.Failure, .notAFile)
        }
        XCTAssertThrowsError(try DocumentReading.read(folder.appendingPathComponent("missing.md")))
    }
}
