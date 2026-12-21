import Foundation

/// SumiApp Pro: one purchase, kept by the App Store, that unlocks the Pro
/// features on Mac, iPhone and iPad. Builds from source can unlock it with
/// a build setting instead; the README says how.
public enum ProProduct {
    /// The non-consumable in-app purchase in App Store Connect. The Mac and
    /// iOS apps are one App Store app, so one purchase covers both.
    public static let id = "agency.kumi.sumi.app.pro"
}

/// The features that SumiApp Pro unlocks, in the order the Pro screen lists
/// them.
public enum ProFeature: String, CaseIterable, Identifiable, Sendable {
    case tabsAndWindows
    case folderSearch
    case customThemes
    case export

    public var id: Self { self }

    public var title: String {
        switch self {
        case .tabsAndWindows: return "Tabs and windows"
        case .folderSearch: return "Search a whole folder"
        case .customThemes: return "Your own themes"
        case .export: return "Export to PDF and HTML"
        }
    }

    public var detail: String {
        switch self {
        case .tabsAndWindows: return "Keep several files open side by side."
        case .folderSearch: return "Find words across every Markdown file in a folder."
        case .customThemes: return "Choose the font, line width, line spacing and colors."
        case .export: return "Save a document to share or print."
        }
    }

    public var systemImage: String {
        switch self {
        case .tabsAndWindows: return "square.on.square"
        case .folderSearch: return "text.magnifyingglass"
        case .customThemes: return "paintpalette"
        case .export: return "square.and.arrow.up"
        }
    }
}

/// An entitlement as the store reports it, without StoreKit types, so that
/// the rules below can be tested anywhere.
public struct ProEntitlementRecord: Equatable, Sendable {
    public var productID: String
    /// Set when the purchase was refunded or otherwise taken back.
    public var revocationDate: Date?
    /// False when the store could not verify the transaction's signature.
    public var isVerified: Bool

    public init(productID: String, revocationDate: Date? = nil, isVerified: Bool = true) {
        self.productID = productID
        self.revocationDate = revocationDate
        self.isVerified = isVerified
    }
}

/// Whether Pro is unlocked, and why.
public enum ProStatus: Equatable, Sendable {
    case locked
    /// Bought in the App Store, on this device or another with the same
    /// Apple Account.
    case purchased
    /// Built from source with Pro switched on.
    case unlockedByBuild

    public var isUnlocked: Bool { self != .locked }

    /// Pro is unlocked by the build, or by a verified purchase of the Pro
    /// product that has not been revoked.
    public static func resolve(buildUnlocked: Bool, entitlements: [ProEntitlementRecord]) -> ProStatus {
        if buildUnlocked { return .unlockedByBuild }
        let owned = entitlements.contains { record in
            record.productID == ProProduct.id && record.isVerified && record.revocationDate == nil
        }
        return owned ? .purchased : .locked
    }
}
