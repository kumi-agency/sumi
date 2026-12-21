import StoreKitTest
import XCTest

/// Buys, refunds and finds SumiApp Pro in a local test store
/// (SumiApp.storekit), so no App Store account is involved.
final class ProUITests: XCTestCase {
    private var session: SKTestSession!

    override func setUpWithError() throws {
        continueAfterFailure = false
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "SumiApp", withExtension: "storekit"))
        session = try SKTestSession(contentsOf: url)
        session.resetToDefaultState()
        session.clearTransactions()
        // Purchases go through without the system's confirmation sheet.
        session.disableDialogs = true
    }

    override func tearDown() {
        session?.clearTransactions()
    }

    private func openPro() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SUMI_UITEST_RESET"] = "1"
        app.launch()
        let button = app.buttons["pro"]
        XCTAssertTrue(button.waitForExistence(timeout: 20))
        button.tap()
        XCTAssertTrue(app.staticTexts["SumiApp Pro"].waitForExistence(timeout: 10), "the Pro sheet opens")
        return app
    }

    private func proStatus(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["proStatus"]
    }

    func testListsTheProFeatures() {
        let app = openPro()
        for title in ["Tabs and windows", "Search a whole folder", "Your own themes", "Export to PDF and HTML"] {
            XCTAssertTrue(
                app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch.exists,
                "\(title) is listed"
            )
        }
        app.buttons["proDone"].tap()
        XCTAssertTrue(app.buttons["openFile"].waitForExistence(timeout: 10), "Done closes the sheet")
    }

    func testBuysProAndLocksItAgainAfterARefund() throws {
        let app = openPro()
        let buy = app.buttons["proBuy"]
        XCTAssertTrue(buy.waitForExistence(timeout: 30), "the price loads:\n\(app.debugDescription)")
        XCTAssertTrue(buy.label.contains("6.99"), "the button shows the price: \(buy.label)")

        buy.tap()
        XCTAssertTrue(proStatus(in: app).waitForExistence(timeout: 30), "Pro unlocks:\n\(app.debugDescription)")
        XCTAssertFalse(buy.exists)
        let transactions = session.allTransactions()
        XCTAssertEqual(transactions.map(\.productIdentifier), ["agency.kumi.sumi.app.pro"])

        // A refund reaches the running app and takes Pro away.
        try session.refundTransaction(identifier: try XCTUnwrap(transactions.first).identifier)
        XCTAssertTrue(buy.waitForExistence(timeout: 30), "Pro is locked after the refund")
    }

    func testShowsProUnlockedWhenItWasBoughtBefore() throws {
        // Bought on another device with the same account, for instance.
        try session.buyProduct(productIdentifier: "agency.kumi.sumi.app.pro")
        let app = openPro()
        XCTAssertTrue(proStatus(in: app).waitForExistence(timeout: 30), "Pro is unlocked at launch")
        XCTAssertFalse(app.buttons["proBuy"].exists)
    }
}
