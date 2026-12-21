import StoreKitTest
import XCTest

/// Search in a folder (SumiApp Pro), with Pro bought in the local test store
/// or not.
final class FolderSearchUITests: XCTestCase {
    private var session: SKTestSession!

    private let folder = [
        "README.md": "# Read me\n\nSee [the intro](guide/intro.md#usage).",
        "guide/intro.md": "# Intro\n\nBack to the [read me](../README.md).\n\n## Usage\n\nUse it well.",
    ]

    override func setUpWithError() throws {
        continueAfterFailure = false
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "SumiApp", withExtension: "storekit"))
        session = try SKTestSession(contentsOf: url)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
    }

    override func tearDown() {
        session?.clearTransactions()
    }

    private func launchFolder() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SUMI_UITEST_RESET"] = "1"
        let json = try! JSONSerialization.data(withJSONObject: folder)
        app.launchEnvironment["SUMI_UITEST_FOLDER"] = String(decoding: json, as: UTF8.self)
        app.launch()
        XCTAssertTrue(app.buttons["README.md"].waitForExistence(timeout: 20), "the folder opens")
        return app
    }

    private func search(_ text: String, in app: XCUIApplication) {
        let field = app.searchFields.firstMatch
        if !field.waitForExistence(timeout: 5) {
            // The search bar shows once the list is pulled down a little.
            app.collectionViews.firstMatch.swipeDown()
        }
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the folder has a search field:\n\(app.debugDescription)")
        field.tap()
        field.typeText(text)
    }

    func testFindsWordsInEveryFileAndOpensAResult() throws {
        try session.buyProduct(productIdentifier: "agency.kumi.sumi.app.pro")
        let app = launchFolder()
        search("use it", in: app)

        let summary = app.staticTexts["searchSummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 20), "results show:\n\(app.debugDescription)")
        XCTAssertEqual(summary.label, "1 match in 1 file")
        let hit = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Use it well'")).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 10))
        XCTAssertTrue(hit.label.contains("Usage"), "the hit names its section: \(hit.label)")

        hit.tap()
        XCTAssertTrue(app.navigationBars["intro.md"].waitForExistence(timeout: 20), "the file of the hit opens")
    }

    func testSaysWhenNothingIsFound() throws {
        try session.buyProduct(productIdentifier: "agency.kumi.sumi.app.pro")
        let app = launchFolder()
        search("zebra", in: app)
        XCTAssertTrue(app.descendants(matching: .any)["searchEmpty"].waitForExistence(timeout: 20))
    }

    func testShowsWhatProAddsWithoutPro() {
        let app = launchFolder()
        search("use it", in: app)
        XCTAssertTrue(app.descendants(matching: .any)["searchLocked"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.staticTexts["searchSummary"].exists)

        app.buttons["searchShowPro"].tap()
        XCTAssertTrue(app.staticTexts["SumiApp Pro"].waitForExistence(timeout: 10), "the Pro sheet opens")
    }
}
