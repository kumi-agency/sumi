import Foundation
import SumiReaderKit
import XCTest

final class ProAccessTests: XCTestCase {
    func testIsLockedWithoutAPurchase() {
        XCTAssertEqual(ProStatus.resolve(buildUnlocked: false, entitlements: []), .locked)
        XCTAssertFalse(ProStatus.locked.isUnlocked)
    }

    func testAVerifiedPurchaseUnlocksPro() {
        let status = ProStatus.resolve(buildUnlocked: false, entitlements: [ProEntitlementRecord(productID: ProProduct.id)])
        XCTAssertEqual(status, .purchased)
        XCTAssertTrue(status.isUnlocked)
    }

    func testARefundedPurchaseDoesNotUnlockPro() {
        let refunded = ProEntitlementRecord(productID: ProProduct.id, revocationDate: Date())
        XCTAssertEqual(ProStatus.resolve(buildUnlocked: false, entitlements: [refunded]), .locked)
    }

    func testAnUnverifiedPurchaseDoesNotUnlockPro() {
        let unverified = ProEntitlementRecord(productID: ProProduct.id, isVerified: false)
        XCTAssertEqual(ProStatus.resolve(buildUnlocked: false, entitlements: [unverified]), .locked)
    }

    func testOtherProductsDoNotUnlockPro() {
        let other = ProEntitlementRecord(productID: "agency.kumi.sumi.app.tip")
        XCTAssertEqual(ProStatus.resolve(buildUnlocked: false, entitlements: [other]), .locked)
    }

    func testOneGoodPurchaseIsEnoughAmongOthers() {
        let records = [
            ProEntitlementRecord(productID: ProProduct.id, revocationDate: Date()),
            ProEntitlementRecord(productID: ProProduct.id),
        ]
        XCTAssertEqual(ProStatus.resolve(buildUnlocked: false, entitlements: records), .purchased)
    }

    func testTheBuildSwitchUnlocksProWithoutAPurchase() {
        XCTAssertEqual(ProStatus.resolve(buildUnlocked: true, entitlements: []), .unlockedByBuild)
        XCTAssertTrue(ProStatus.unlockedByBuild.isUnlocked)
    }

    func testEveryFeatureHasWordsAndAnIcon() {
        XCTAssertEqual(ProFeature.allCases.count, 4)
        for feature in ProFeature.allCases {
            XCTAssertFalse(feature.title.isEmpty)
            XCTAssertFalse(feature.detail.isEmpty)
            XCTAssertFalse(feature.systemImage.isEmpty)
        }
    }
}
