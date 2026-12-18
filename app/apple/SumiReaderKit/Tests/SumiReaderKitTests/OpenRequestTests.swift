import Foundation
import SumiReaderKit
import XCTest

final class OpenRequestTests: XCTestCase {
    private func url(_ path: String) -> URL { URL(fileURLWithPath: path) }

    func testSortsFoldersFromFilesInOrder() {
        let folders: Set<String> = ["/notes", "/docs"]
        let request = OpenRequest([url("/notes"), url("/a.md"), url("/docs"), url("/b.txt")]) { item in
            folders.contains(item.path) ? .folder : .file
        }
        XCTAssertEqual(request.folders, [url("/notes"), url("/docs")])
        XCTAssertEqual(request.files, [url("/a.md"), url("/b.txt")])
        XCTAssertFalse(request.isEmpty)
    }

    func testKeepsAnItemThatComesTwiceOnce() {
        // Finder sends folders with a trailing slash, `open` without.
        let request = OpenRequest([url("/notes/"), url("/notes"), url("/notes/./")]) { _ in .folder }
        XCTAssertEqual(request.folders.count, 1)
        XCTAssertTrue(OpenRequest([]).isEmpty)
    }

    func testTellsFoldersFromFilesAndPackagesOnDisk() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("notes", isDirectory: true)
        let file = root.appendingPathComponent("README.md")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("# Hi\n".utf8).write(to: file)

        XCTAssertEqual(OpenRequest.kind(folder), .folder)
        XCTAssertEqual(OpenRequest.kind(URL(fileURLWithPath: folder.path)), .folder)
        XCTAssertEqual(OpenRequest.kind(file), .file)
        XCTAssertEqual(OpenRequest.kind(root.appendingPathComponent("missing")), .file)

        #if os(macOS)
        // A package is a folder on disk that Finder shows as one file.
        let package = root.appendingPathComponent("Notes.rtfd", isDirectory: true)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        try Data("{\\rtf1 hi}".utf8).write(to: package.appendingPathComponent("TXT.rtf"))
        XCTAssertEqual(OpenRequest.kind(package), .file)
        #endif

        let request = OpenRequest([file, folder])
        XCTAssertEqual(request.folders, [folder])
        XCTAssertEqual(request.files, [file])
    }
}

final class PendingWorkTests: XCTestCase {
    func testKeepsWorkUntilAHandlerIsAttached() {
        let work = PendingWork<String>()
        work.submit("a")
        work.submit("b")
        XCTAssertEqual(work.waiting, ["a", "b"])

        var done: [String] = []
        work.attach { done.append($0) }
        XCTAssertEqual(done, ["a", "b"])
        XCTAssertTrue(work.waiting.isEmpty)

        work.submit("c")
        XCTAssertEqual(done, ["a", "b", "c"])
    }

    func testANewHandlerReplacesTheOldOne() {
        let work = PendingWork<Int>()
        var first: [Int] = []
        var second: [Int] = []
        work.attach { first.append($0) }
        work.submit(1)
        work.attach { second.append($0) }
        work.submit(2)
        XCTAssertEqual(first, [1])
        XCTAssertEqual(second, [2])
    }
}

final class FolderWindowRegistryTests: XCTestCase {
    private final class Window {
        var isOpen = true
    }

    func testFindsTheWindowOfAFolder() {
        let registry = FolderWindowRegistry<Window> { $0.isOpen }
        let notes = Window()
        let journal = Window()
        registry.add(notes, path: "/u/Notes")
        registry.add(journal, path: "/u/Journal")
        XCTAssertTrue(registry.window(for: "/u/Notes") === notes)
        XCTAssertTrue(registry.window(for: "/u/Notes/") === notes)
        XCTAssertTrue(registry.window(for: "/u/Journal") === journal)
        XCTAssertNil(registry.window(for: "/u/Notes/guide"))
    }

    func testAClosedOrReleasedWindowDoesNotCount() {
        let registry = FolderWindowRegistry<Window> { $0.isOpen }
        let closed = Window()
        registry.add(closed, path: "/u/Notes")
        closed.isOpen = false
        XCTAssertNil(registry.window(for: "/u/Notes"))

        var released: Window? = Window()
        registry.add(released!, path: "/u/Journal")
        released = nil
        XCTAssertNil(registry.window(for: "/u/Journal"))
    }

    func testAWindowThatShowsAnotherFolderLeavesTheFirst() {
        let registry = FolderWindowRegistry<Window>()
        let window = Window()
        registry.add(window, path: "/u/Notes")
        registry.add(window, path: "/u/Journal")
        XCTAssertNil(registry.window(for: "/u/Notes"))
        XCTAssertTrue(registry.window(for: "/u/Journal") === window)

        registry.remove(window)
        XCTAssertNil(registry.window(for: "/u/Journal"))
    }
}
