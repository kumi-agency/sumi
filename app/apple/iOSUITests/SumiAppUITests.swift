import UIKit
import XCTest

/// Drives the app on an iPhone or an iPad simulator. The file picker is
/// another process, so the tests hand the app a document in its
/// environment instead (debug builds only).
final class SumiAppUITests: XCTestCase {
    private let sectionCount = 12

    /// A document with numbered sections, long enough to scroll.
    private var document: String {
        let text = String(repeating: "A sentence that fills part of a line, to make the section long. ", count: 14)
        return "# Guide\n\n" + (1...sectionCount).map { number in
            // A word found nowhere else, in a short paragraph, for find.
            let extra = number == 11 ? "\n\nThe zebra line." : ""
            return "## Section \(number)\n\n\(text)\n\n\(text)\(extra)"
        }.joined(separator: "\n\n")
    }

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    override func setUp() {
        continueAfterFailure = false
    }

    /// A folder, by path in it: two Markdown files that link to each other,
    /// and a file that is not Markdown.
    private let folder = [
        "README.md": "# Read me\n\nSee [the intro](guide/intro.md#usage).",
        "guide/intro.md": "# Intro\n\nBack to the [read me](../README.md).\n\n## Usage\n\nUse it well.",
        "notes.txt": "Not Markdown.",
    ]

    private func launch(folder: [String: String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SUMI_UITEST_RESET"] = "1"
        let json = try! JSONSerialization.data(withJSONObject: folder)
        app.launchEnvironment["SUMI_UITEST_FOLDER"] = String(decoding: json, as: UTF8.self)
        app.launch()
        return app
    }

    private func launch(document: String? = nil, reset: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        if reset { app.launchEnvironment["SUMI_UITEST_RESET"] = "1" }
        if let document {
            app.launchEnvironment["SUMI_UITEST_DOCUMENT"] = document
            app.launchEnvironment["SUMI_UITEST_NAME"] = "Guide.md"
        }
        app.launch()
        return app
    }

    /// The heading's row in the outline, opening the outline first on an
    /// iPhone.
    private func outlineRow(_ title: String, in app: XCUIApplication) -> XCUIElement {
        let row = app.buttons[title]
        if !isPad {
            let contents = app.buttons["contents"]
            XCTAssertTrue(contents.waitForExistence(timeout: 10))
            contents.tap()
            let bar = app.navigationBars["Contents"]
            // A tap while the reader is still settling after launch can go
            // nowhere on a slow simulator; tap once more.
            if !bar.waitForExistence(timeout: 5), contents.isHittable { contents.tap() }
            XCTAssertTrue(bar.waitForExistence(timeout: 10), "the outline opens")
            // The sheet opens at half height; drag it up to show every
            // heading.
            if !row.waitForExistence(timeout: 2) { bar.swipeUp() }
        }
        // Rows past the end of the list are not there until it scrolls.
        let list = app.collectionViews.matching(NSPredicate(format: "identifier != 'document'")).firstMatch
        for _ in 0..<6 where !row.waitForExistence(timeout: 2) {
            if list.exists { list.swipeUp(velocity: .slow) }
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "\(title) is in the outline:\n\(app.debugDescription)")
        // A tap on a list that still glides after a swipe only stops it, so
        // wait until the row stands still.
        waitUntilStill(row)
        return row
    }

    /// Waits until `element` stays in the same place for a moment.
    private func waitUntilStill(_ element: XCUIElement, timeout: TimeInterval = 5) {
        var last = element.frame
        _ = waitUntil(timeout: timeout) {
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
            let now = element.frame
            defer { last = now }
            return now == last
        }
    }

    /// Goes to a heading from the outline.
    private func choose(_ title: String, in app: XCUIApplication) {
        let row = outlineRow(title, in: app)
        row.tap()
        if isPad {
            // The outline stays beside the document; the row turns current
            // once the document is there.
            if !waitUntil(timeout: 5, { row.isSelected }), row.isHittable { row.tap() }
        } else {
            // Choosing a heading closes the outline. A tap while the sheet
            // still grows can miss the row; tap once more.
            if !row.waitForNonExistence(timeout: 5), row.isHittable { row.tap() }
            XCTAssertTrue(row.waitForNonExistence(timeout: 10), "the outline closes")
        }
    }

    func testHomeOffersToOpenAFile() {
        let app = launch()
        XCTAssertTrue(app.buttons["openFile"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Markdown files you open appear here."].exists)
    }

    func testShowsADocumentAndGoesToAHeadingFromTheOutline() {
        let app = launch(document: document)
        XCTAssertTrue(app.navigationBars["Guide.md"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.collectionViews["document"].waitForExistence(timeout: 10))

        if isPad {
            // On an iPad the outline is beside the document from the start.
            XCTAssertTrue(app.buttons["Section 1"].waitForExistence(timeout: 10))
        }
        choose("Section 6", in: app)

        // The outline marks the section now at the top of the document.
        let row = outlineRow("Section 6", in: app)
        XCTAssertTrue(waitUntil { row.isSelected }, "Section 6 is the current section")
    }

    func testOpenedFilesAreListedOnTheHomeScreen() {
        let app = launch(document: document)
        XCTAssertTrue(app.navigationBars["Guide.md"].waitForExistence(timeout: 20))
        app.navigationBars["Guide.md"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["openFile"].waitForExistence(timeout: 10))
        let recent = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Guide.md'")).firstMatch
        XCTAssertTrue(recent.waitForExistence(timeout: 10))

        recent.tap()
        XCTAssertTrue(app.navigationBars["Guide.md"].waitForExistence(timeout: 10))
    }

    func testComesBackToWhereTheReaderWas() {
        var app = launch(document: document)
        XCTAssertTrue(app.navigationBars["Guide.md"].waitForExistence(timeout: 20))
        choose("Section 7", in: app)
        let row = outlineRow("Section 7", in: app)
        XCTAssertTrue(waitUntil { row.isSelected })
        // Give the system a moment to write the reading position.
        Thread.sleep(forTimeInterval: 1)
        app.terminate()

        app = launch(document: document, reset: false)
        XCTAssertTrue(app.navigationBars["Guide.md"].waitForExistence(timeout: 20))
        let restored = outlineRow("Section 7", in: app)
        XCTAssertTrue(waitUntil { restored.isSelected }, "the file opens where it was left")
    }

    func testGoesToTheLastHeading() {
        let app = launch(document: document)
        XCTAssertTrue(app.navigationBars["Guide.md"].waitForExistence(timeout: 20))
        choose("Section \(sectionCount)", in: app)
        _ = outlineRow("Section \(sectionCount)", in: app)
        // The last sections are shorter than a tall screen, so the document
        // stops at its end with one of them at the top.
        XCTAssertTrue(waitUntil {
            (8...self.sectionCount).contains { number in
                let row = app.buttons["Section \(number)"]
                return row.exists && row.isSelected
            }
        }, "one of the last sections is the current one:\n\(app.debugDescription)")
    }

    func testFindsInTheDocument() {
        let app = launch(document: document)
        XCTAssertTrue(app.navigationBars["Guide.md"].waitForExistence(timeout: 20))
        let line = app.textViews.matching(NSPredicate(format: "value CONTAINS 'zebra'")).firstMatch
        XCTAssertFalse(line.exists && line.isHittable, "the match starts out of view")

        app.buttons["find"].tap()
        let field = findField(in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the find navigator opens:\n\(app.debugDescription)")
        field.typeText("zebra")
        XCTAssertTrue(waitUntil { line.exists && line.isHittable }, "the document scrolls to the match:\n\(app.debugDescription)")
    }

    /// The text field of the system's find navigator.
    private func findField(in app: XCUIApplication) -> XCUIElement {
        let search = app.searchFields.firstMatch
        if search.waitForExistence(timeout: 5) { return search }
        return app.textFields.firstMatch
    }

    func testOpensAFolderAndFollowsLinksBetweenItsFiles() {
        let app = launch(folder: folder)
        let readme = app.buttons["README.md"]
        XCTAssertTrue(readme.waitForExistence(timeout: 20), "the folder lists its files:\n\(app.debugDescription)")
        XCTAssertTrue(app.staticTexts["guide"].exists || app.buttons["guide"].exists, "subfolders are listed")
        XCTAssertFalse(app.buttons["notes.txt"].exists, "files that are not Markdown are left out")

        if isPad {
            // The list stays beside the file, and the README is shown at once.
            XCTAssertTrue(app.navigationBars["README.md"].waitForExistence(timeout: 10))
            XCTAssertTrue(waitUntil { readme.isSelected })
        } else {
            XCTAssertTrue(app.navigationBars["Docs"].exists)
            readme.tap()
            XCTAssertTrue(app.navigationBars["README.md"].waitForExistence(timeout: 10))
        }

        let link = app.links["the intro"]
        XCTAssertTrue(link.waitForExistence(timeout: 10), "the link is shown:\n\(app.debugDescription)")
        link.tap()
        // The linked file opens in place, at the linked heading.
        XCTAssertTrue(app.navigationBars["intro.md"].waitForExistence(timeout: 10), "the linked file opens")
        if isPad {
            XCTAssertTrue(waitUntil { app.buttons["intro.md"].exists && app.buttons["intro.md"].isSelected })
        }
    }

    func testOpenedFoldersAreListedOnTheHomeScreen() {
        let app = launch(folder: folder)
        XCTAssertTrue(app.buttons["README.md"].waitForExistence(timeout: 20))
        let bar = app.navigationBars.firstMatch
        bar.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["openFolder"].waitForExistence(timeout: 10))
        let recent = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Docs'")).firstMatch
        XCTAssertTrue(recent.waitForExistence(timeout: 10), "the folder is a recent folder")

        recent.tap()
        XCTAssertTrue(app.buttons["README.md"].waitForExistence(timeout: 10))
    }

    func testOutlineCanBeHiddenOnAnIPad() throws {
        try XCTSkipUnless(isPad, "the outline is a sheet on an iPhone")
        let app = launch(document: document)
        XCTAssertTrue(app.buttons["Section 1"].waitForExistence(timeout: 20))
        app.buttons["contents"].tap()
        XCTAssertTrue(app.buttons["Section 1"].waitForNonExistence(timeout: 10))
        app.buttons["contents"].tap()
        XCTAssertTrue(app.buttons["Section 1"].waitForExistence(timeout: 10))
    }

    private func waitUntil(timeout: TimeInterval = 10, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        return condition()
    }
}
