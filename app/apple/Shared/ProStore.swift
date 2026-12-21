import StoreKit
import SumiReaderKit
import SwiftUI

/// SumiApp Pro in the App Store: the product and its price, whether it is
/// unlocked, buying it and restoring it. One store for the whole app.
@MainActor
final class ProStore: ObservableObject {
    static let shared = ProStore()

    /// True in builds made with `SUMI_PRO_UNLOCKED=YES`, which unlocks Pro
    /// without the App Store (see the README). Debug builds also take
    /// `SUMI_UITEST_PRO=unlocked` from the UI tests, which cannot reach the
    /// local test store from their own process.
    nonisolated static var unlockedByBuild: Bool {
        #if SUMI_PRO_UNLOCKED_YES
        return true
        #elseif DEBUG
        return ProcessInfo.processInfo.environment["SUMI_UITEST_PRO"] == "unlocked"
        #else
        return false
        #endif
    }

    enum Phase: Equatable {
        case idle
        case loading
        case purchasing
        /// Waiting for someone to approve the purchase, such as a parent
        /// with Ask to Buy.
        case pending
        case failed(String)
    }

    @Published private(set) var status: ProStatus
    /// The product from the App Store, with its price in the buyer's
    /// currency. Nil until it loads, or when the store is out of reach.
    @Published private(set) var product: Product?
    @Published private(set) var phase: Phase = .idle

    var isUnlocked: Bool { status.isUnlocked }

    private let buildUnlocked: Bool
    private var updates: Task<Void, Never>?

    /// The app uses ``shared``; tests make stores of their own.
    init(buildUnlocked: Bool = ProStore.unlockedByBuild) {
        self.buildUnlocked = buildUnlocked
        status = buildUnlocked ? .unlockedByBuild : .locked
        guard !buildUnlocked else { return }
        // Purchases made on another device, approved later, refunded or
        // restored arrive here while the app runs.
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result { await transaction.finish() }
                await self?.refreshStatus()
            }
        }
        Task {
            await refreshStatus()
            await loadProduct()
        }
    }

    /// Loads the product and its price. Safe to call again after a failure.
    func loadProduct() async {
        guard !buildUnlocked, product == nil, phase != .loading else { return }
        phase = .loading
        do {
            product = try await Product.products(for: [ProProduct.id]).first
            phase = product == nil ? .failed(Self.unavailableMessage) : .idle
        } catch {
            phase = .failed(Self.unavailableMessage)
        }
    }

    /// Asks the App Store which purchases this Apple Account owns.
    func refreshStatus() async {
        var records: [ProEntitlementRecord] = []
        for await result in Transaction.currentEntitlements {
            switch result {
            case .verified(let transaction):
                records.append(ProEntitlementRecord(productID: transaction.productID, revocationDate: transaction.revocationDate))
            case .unverified(let transaction, _):
                records.append(ProEntitlementRecord(productID: transaction.productID, isVerified: false))
            }
        }
        status = ProStatus.resolve(buildUnlocked: buildUnlocked, entitlements: records)
    }

    func purchase() async {
        guard let product, phase != .purchasing else { return }
        phase = .purchasing
        do {
            switch try await product.purchase() {
            case .success(.verified(let transaction)):
                await transaction.finish()
                await refreshStatus()
                phase = .idle
            case .success(.unverified):
                phase = .failed("The App Store could not confirm this purchase. Try Restore Purchases.")
            case .pending:
                phase = .pending
            case .userCancelled:
                phase = .idle
            @unknown default:
                phase = .idle
            }
        } catch {
            phase = .failed("The purchase did not go through: \(error.localizedDescription)")
        }
    }

    /// Asks the App Store to send this account's purchases again, for
    /// someone who bought Pro and does not see it unlocked.
    func restore() async {
        phase = .loading
        do {
            try await AppStore.sync()
            await refreshStatus()
            phase = .idle
        } catch StoreKitError.userCancelled {
            phase = .idle
        } catch {
            phase = .failed("Purchases could not be restored: \(error.localizedDescription)")
        }
        if product == nil { await loadProduct() }
    }

    private static let unavailableMessage = "The App Store is not available right now."
}
