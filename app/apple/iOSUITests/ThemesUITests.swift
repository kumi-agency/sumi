import XCTest

/// Themes of the user's own (SumiApp Pro), from the reader's menu.
final class ThemesUITests: XCTestCase {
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

    private func openThemes(in app: XCUIApplication) {
        let menu = app.buttons["more"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        menu.tap()
        let item = app.buttons["themes-open"]
        XCTAssertTrue(item.waitForExistence(timeout: 10), "the menu offers Themes:\n\(app.debugDescription)")
        item.tap()
        XCTAssertTrue(app.buttons["theme-standard"].waitForExistence(timeout: 10), "the themes open")
    }

    func testOffersProWithoutPro() {
        let app = launch(pro: false)
        openThemes(in: app)
        let showPro = app.buttons["themesShowPro"]
        XCTAssertTrue(showPro.waitForExistence(timeout: 5), "the themes say they come with Pro")
        app.buttons["themeNew"].tap()
        XCTAssertTrue(app.staticTexts["SumiApp Pro"].waitForExistence(timeout: 10), "a new theme needs Pro")
    }

    func testMakesAThemeAndUsesIt() {
        let app = launch(pro: true)
        openThemes(in: app)
        XCTAssertFalse(app.buttons["themesShowPro"].exists)
        XCTAssertTrue(app.buttons["theme-standard"].isSelected)

        app.buttons["themeNew"].tap()
        let save = app.buttons["themeSave"]
        XCTAssertTrue(save.waitForExistence(timeout: 10), "the editor opens")
        save.tap()

        let made = app.buttons["theme-My Theme"]
        XCTAssertTrue(made.waitForExistence(timeout: 10), "the new theme is listed:\n\(app.debugDescription)")
        XCTAssertTrue(made.isSelected, "and in use")
        XCTAssertFalse(app.buttons["theme-standard"].isSelected)

        app.buttons["theme-standard"].tap()
        XCTAssertTrue(app.buttons["theme-standard"].isSelected)
        app.buttons["themesDone"].tap()
        XCTAssertTrue(app.navigationBars["Guide.md"].waitForExistence(timeout: 10))
    }
}
