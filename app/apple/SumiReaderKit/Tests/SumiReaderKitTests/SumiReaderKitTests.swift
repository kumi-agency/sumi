import Foundation
import SumiReaderKit
import XCTest

final class TextDecodingTests: XCTestCase {
    func testUTF8WithAndWithoutByteOrderMark() {
        XCTAssertEqual(TextDecoding.string(from: Data("# 標題 🎉".utf8)), "# 標題 🎉")
        XCTAssertEqual(TextDecoding.string(from: Data([0xEF, 0xBB, 0xBF]) + Data("# Hi".utf8)), "# Hi")
    }

    func testUTF16WithByteOrderMark() throws {
        let little = try XCTUnwrap("# Hi ✓".data(using: .utf16LittleEndian))
        XCTAssertEqual(TextDecoding.string(from: Data([0xFF, 0xFE]) + little), "# Hi ✓")
        let big = try XCTUnwrap("# Hi ✓".data(using: .utf16BigEndian))
        XCTAssertEqual(TextDecoding.string(from: Data([0xFE, 0xFF]) + big), "# Hi ✓")
    }

    func testInvalidUTF8FallsBackToWindows1252() {
        XCTAssertEqual(TextDecoding.string(from: Data([0x63, 0x61, 0x66, 0xE9])), "café")
    }
}

final class LinkTargetTests: XCTestCase {
    private let document = URL(fileURLWithPath: "/Users/me/docs/guide/README.md")

    private func target(_ link: String, in document: URL? = nil) -> LinkTarget? {
        LinkTarget(url: URL(string: link)!, documentURL: document ?? self.document)
    }

    func testWebAndMailLinksAreExternal() {
        XCTAssertEqual(target("https://example.com/a#b"), .external(URL(string: "https://example.com/a#b")!))
        XCTAssertEqual(target("mailto:me@example.com"), .external(URL(string: "mailto:me@example.com")!))
    }

    func testFragmentOnlyIsAHeading() {
        XCTAssertEqual(target("#getting-started"), .heading(fragment: "getting-started"))
        XCTAssertNil(target("#"))
    }

    func testRelativeMarkdownLinkOpensInTheReader() {
        XCTAssertEqual(
            target("../CHANGELOG.md#v0.2"),
            .document(URL(fileURLWithPath: "/Users/me/docs/CHANGELOG.md"), fragment: "v0.2"))
        XCTAssertEqual(
            target("notes/Plan.MARKDOWN"),
            .document(URL(fileURLWithPath: "/Users/me/docs/guide/notes/Plan.MARKDOWN"), fragment: nil))
        XCTAssertEqual(
            target("my%20notes.md"),
            .document(URL(fileURLWithPath: "/Users/me/docs/guide/my notes.md"), fragment: nil))
    }

    func testOtherFilesOpenInTheSystem() {
        XCTAssertEqual(target("spec.pdf"), .file(URL(fileURLWithPath: "/Users/me/docs/guide/spec.pdf")))
        XCTAssertEqual(target("file:///tmp/a.md"), .document(URL(fileURLWithPath: "/tmp/a.md"), fragment: nil))
    }

    func testRelativeLinkWithoutAFileIsUnresolved() {
        XCTAssertNil(LinkTarget(url: URL(string: "other.md")!, documentURL: nil))
        XCTAssertEqual(LinkTarget(url: URL(string: "#top")!, documentURL: nil), .heading(fragment: "top"))
    }

    func testImageSources() {
        XCTAssertEqual(
            ResourceURL.resolve(URL(string: "images/cat.png")!, documentURL: document),
            URL(fileURLWithPath: "/Users/me/docs/guide/images/cat.png"))
        XCTAssertEqual(
            ResourceURL.resolve(URL(string: "https://example.com/cat.png")!, documentURL: document),
            URL(string: "https://example.com/cat.png"))
        XCTAssertNil(ResourceURL.resolve(URL(string: "javascript:alert(1)")!, documentURL: document))
        XCTAssertNil(ResourceURL.resolve(URL(string: "cat.png")!, documentURL: nil))
    }

    func testMarkdownExtensions() {
        XCTAssertTrue(MarkdownFiles.isMarkdown(URL(fileURLWithPath: "/a/README.md")))
        XCTAssertTrue(MarkdownFiles.isMarkdown(URL(fileURLWithPath: "/a/b.Markdown")))
        XCTAssertFalse(MarkdownFiles.isMarkdown(URL(fileURLWithPath: "/a/b.txt")))
    }
}

final class HeadingAnchorTests: XCTestCase {
    func testSlugsLikeGitHub() {
        XCTAssertEqual(HeadingAnchor.slug("Getting Started"), "getting-started")
        XCTAssertEqual(HeadingAnchor.slug("What's new in v0.2?"), "whats-new-in-v02")
        XCTAssertEqual(HeadingAnchor.slug("snake_case and kebab-case"), "snake_case-and-kebab-case")
        XCTAssertEqual(HeadingAnchor.slug("安装 Sumi 🚀"), "安装-sumi-")
    }

    func testRepeatedHeadingsGetNumbers() {
        XCTAssertEqual(HeadingAnchor.anchors(for: ["Usage", "Notes", "Usage", "Usage"]), ["usage", "notes", "usage-1", "usage-2"])
    }

    func testFindsTheHeadingOfAFragment() {
        let titles = ["Sumi", "Getting Started", "Usage", "Usage", "安装"]
        XCTAssertEqual(HeadingAnchor.index(of: "getting-started", in: titles), 1)
        XCTAssertEqual(HeadingAnchor.index(of: "usage-1", in: titles), 3)
        XCTAssertEqual(HeadingAnchor.index(of: "Getting-Started", in: titles), 1)
        XCTAssertEqual(HeadingAnchor.index(of: "%E5%AE%89%E8%A3%85", in: titles), 4)
        XCTAssertNil(HeadingAnchor.index(of: "missing", in: titles))
    }
}

final class ReadingPositionsTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "SumiReaderKitTests.ReadingPositions"

    override func setUp() {
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        UserDefaults().removePersistentDomain(forName: suite)
    }

    func testSavesAndForgetsPositions() {
        let positions = ReadingPositions(defaults: defaults)
        let file = URL(fileURLWithPath: "/tmp/a.md")
        XCTAssertNil(positions.position(for: file))
        positions.setPosition(UInt64.max - 1, for: file)
        XCTAssertEqual(ReadingPositions(defaults: defaults).position(for: file), UInt64.max - 1)
        positions.setPosition(nil, for: file)
        XCTAssertNil(positions.position(for: file))
    }

    func testKeepsOnlyTheMostRecentFiles() {
        let positions = ReadingPositions(defaults: defaults, limit: 2)
        for (index, name) in ["a", "b", "c"].enumerated() {
            positions.setPosition(UInt64(index), for: URL(fileURLWithPath: "/tmp/\(name).md"))
        }
        XCTAssertNil(positions.position(for: URL(fileURLWithPath: "/tmp/a.md")))
        XCTAssertEqual(positions.position(for: URL(fileURLWithPath: "/tmp/c.md")), 2)
    }

    func testNearestBlockAfterAnEdit() {
        XCTAssertEqual(ReadingPositions.nearest(to: 500, in: [0, 256, 768, 1024]), 768)
        XCTAssertEqual(ReadingPositions.nearest(to: 256, in: [0, 256, 768]), 256)
        XCTAssertEqual(ReadingPositions.nearest(to: 5000, in: [0, 256]), 256)
        XCTAssertNil(ReadingPositions.nearest(to: 1, in: []))
    }
}

final class OutlineTests: XCTestCase {
    func testCurrentHeading() {
        let headings = [2, 10, 25]
        XCTAssertNil(Outline.currentHeading(headingPositions: headings, top: 0))
        XCTAssertEqual(Outline.currentHeading(headingPositions: headings, top: 2), 0)
        XCTAssertEqual(Outline.currentHeading(headingPositions: headings, top: 24), 1)
        XCTAssertEqual(Outline.currentHeading(headingPositions: headings, top: 100), 2)
        XCTAssertNil(Outline.currentHeading(headingPositions: [], top: 3))
    }
}
