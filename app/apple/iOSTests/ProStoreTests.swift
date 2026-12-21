import StoreKitTest
import SumiReaderKit
import XCTest
@testable import SumiApp

/// ``ProStore`` against the local test store (SumiApp.storekit), inside the
/// app's process, where StoreKitTest works. No App Store account is used.
@MainActor
final class ProStoreTests: XCTestCase {
    private var session: SKTestSession!

    override func setUp() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "SumiApp", withExtension: "storekit"))
        session = try SKTestSession(contentsOf: url)
        session.resetToDefaultState()
        session.clearTransactions()
        // Purchases go through without the system's confirmation sheet.
        session.disableDialogs = true
    }

    /// The iOS 26.5 simulator, run from `xcodebuild test`, does not hand the
    /// test store to StoreKit (Apple's FB22237318): every change to the
    /// session fails with SKInternalErrorDomain code 3 and the products come
    /// from the real App Store. That is a fault of the simulator, not of
    /// ``ProStore``, so the tests are skipped there and run everywhere else.
    /// Any other error still fails the test.
    private func skipUnlessTheTestStoreWorks() throws {
        do {
            try session.buyProduct(productIdentifier: ProProduct.id)
            session.clearTransactions()
        } catch let error as NSError where error.domain == "SKInternalErrorDomain" && error.code == 3 {
            throw XCTSkip("This simulator can't use the local test store (Apple FB22237318): \(error)")
        }
    }

    override func tearDown() async throws {
        session?.clearTransactions()
    }

    /// Waits for `condition`, giving the store's tasks time to run.
    private func waitUntil(timeout: TimeInterval = 15, _ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return condition()
    }

    func testLoadsThePriceAndStartsLocked() async throws {
        try skipUnlessTheTestStoreWorks()
        let store = ProStore(buildUnlocked: false)
        await store.loadProduct()
        XCTAssertEqual(store.product?.id, ProProduct.id)
        XCTAssertEqual(store.product?.price, Decimal(string: "6.99"))
        XCTAssertEqual(store.status, .locked)
        XCTAssertEqual(store.phase, .idle)
    }

    func testBuyingUnlocksProAndARefundLocksItAgain() async throws {
        try skipUnlessTheTestStoreWorks()
        let store = ProStore(buildUnlocked: false)
        await store.loadProduct()
        await store.purchase()
        XCTAssertEqual(store.status, .purchased)
        XCTAssertEqual(store.phase, .idle)
        XCTAssertEqual(session.allTransactions().map(\.productIdentifier), [ProProduct.id])

        // A refund reaches the store while the app runs.
        try session.refundTransaction(identifier: XCTUnwrap(session.allTransactions().first).identifier)
        let locked = await waitUntil { store.status == .locked }
        XCTAssertTrue(locked, "Pro is locked after the refund")
    }

    func testFindsAnEarlierPurchase() async throws {
        try skipUnlessTheTestStoreWorks()
        // Bought on another device with the same account, for instance.
        try session.buyProduct(productIdentifier: ProProduct.id)
        let store = ProStore(buildUnlocked: false)
        let unlocked = await waitUntil { store.status == .purchased }
        XCTAssertTrue(unlocked, "an earlier purchase unlocks Pro")
    }

    func testTheBuildSwitchUnlocksProWithoutTheStore() async {
        let store = ProStore(buildUnlocked: true)
        await store.loadProduct()
        XCTAssertEqual(store.status, .unlockedByBuild)
        XCTAssertNil(store.product)
    }
}
