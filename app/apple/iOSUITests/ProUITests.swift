import XCTest

/// The SumiApp Pro sheet. Buying is tested inside the app with the local
/// test store (iOSTests/ProStoreTests.swift): StoreKitTest cannot reach the
/// app from the UI tests' process.
final class ProUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func openPro(unlocked: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SUMI_UITEST_RESET"] = "1"
        if unlocked { app.launchEnvironment["SUMI_UITEST_PRO"] = "unlocked" }
        app.launch()
        let button = app.buttons["pro"]
        XCTAssertTrue(button.waitForExistence(timeout: 20))
        button.tap()
        XCTAssertTrue(app.staticTexts["SumiApp Pro"].waitForExistence(timeout: 10), "the Pro sheet opens")
        return app
    }

    func testListsTheProFeatures() {
        let app = openPro()
        for title in ["Tabs and windows", "Search a whole folder", "Your own themes", "Export to PDF and HTML"] {
            XCTAssertTrue(
                app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch.exists,
                "\(title) is listed"
            )
        }
        XCTAssertTrue(app.buttons["proRestore"].exists)
        app.buttons["proDone"].tap()
        XCTAssertTrue(app.buttons["openFile"].waitForExistence(timeout: 10), "Done closes the sheet")
    }

    func testSaysWhenProIsUnlocked() {
        let app = openPro(unlocked: true)
        let status = app.descendants(matching: .any)["proStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        XCTAssertTrue(status.label.contains("unlocked"), status.label)
        XCTAssertFalse(app.buttons["proBuy"].exists)
        XCTAssertFalse(app.buttons["proRestore"].exists)
    }
}
