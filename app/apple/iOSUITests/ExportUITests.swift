import XCTest

/// The Export menu of the reader (SumiApp Pro). The files themselves are
/// tested inside the app (iOSTests/ExportTests.swift); the system's save
/// sheet is another process.
final class ExportUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(pro: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SUMI_UITEST_RESET"] = "1"
        app.launchEnvironment["SUMI_UITEST_DOCUMENT"] = "# Guide\n\nSome text."
        app.launchEnvironment["SUMI_UITEST_NAME"] = "Guide.md"
        if pro { app.launchEnvironment["SUMI_UITEST_PRO"] = "unlocked" }
        app.launch()
        XCTAssertTrue(app.navigationBars["Guide.md"].waitForExistence(timeout: 20))
        return app
    }

    private func chooseExport(_ format: String, in app: XCUIApplication) {
        let menu = app.buttons["more"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "the reader has a menu with Export")
        menu.tap()
        let item = app.buttons["export-\(format)"]
        XCTAssertTrue(item.waitForExistence(timeout: 10), "the menu offers \(format):\n\(app.debugDescription)")
        item.tap()
    }

    func testOffersProWithoutPro() {
        let app = launch(pro: false)
        chooseExport("pdf", in: app)
        XCTAssertTrue(app.staticTexts["SumiApp Pro"].waitForExistence(timeout: 10), "the Pro sheet opens")
        app.buttons["proDone"].tap()
    }

    func testAsksWhereToSaveWithPro() {
        let app = launch(pro: true)
        chooseExport("html", in: app)
        // The system's save sheet comes up instead of the Pro sheet.
        XCTAssertFalse(app.staticTexts["SumiApp Pro"].waitForExistence(timeout: 5))
    }
}
