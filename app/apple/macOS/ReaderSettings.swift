import AppKit
import Combine
import SumiCore
import SumiReaderKit

/// How documents look, shared by every window and kept in user defaults.
final class ReaderSettings: ObservableObject {
    static let shared = ReaderSettings()

    enum Appearance: String, CaseIterable, Identifiable {
        case system, light, dark

        var id: Self { self }

        var title: String {
            switch self {
            case .system: return "Use System Setting"
            case .light: return "Light"
            case .dark: return "Dark"
            }
        }
    }

    static let textSizes: ClosedRange<Double> = 10...32
    static let defaultTextSize = ReaderTheme.defaultTextSize

    /// Light, dark or following the system.
    @Published var appearance: Appearance {
        didSet {
            defaults.set(appearance.rawValue, forKey: Keys.appearance)
            applyAppearance()
        }
    }

    /// Black or white text with stronger lines and syntax colors.
    @Published var highContrast: Bool {
        didSet {
            defaults.set(highContrast, forKey: Keys.highContrast)
            updateTheme()
        }
    }

    /// The size of body text, in points. Headings and code scale with it.
    @Published var textSize: Double {
        didSet {
            let clamped = min(max(textSize, Self.textSizes.lowerBound), Self.textSizes.upperBound)
            // Setting the property inside its own observer does not call
            // the observer again.
            if clamped != textSize { textSize = clamped }
            defaults.set(textSize, forKey: Keys.textSize)
            updateTheme()
        }
    }

    /// The user's own theme in use (SumiApp Pro), or `nil`.
    @Published private(set) var customTheme: CustomTheme? = nil {
        didSet {
            guard customTheme != oldValue else { return }
            updateTheme()
        }
    }

    /// The theme for the current settings. Built once per change, so that
    /// views can compare it cheaply.
    @Published private(set) var theme: SumiTheme = .default
    /// The page behind documents: the custom theme's, or `nil` for the
    /// system's.
    @Published private(set) var background: NSColor? = nil
    /// The widest that lines of text may run, in points, or `nil`.
    @Published private(set) var readableWidth: CGFloat? = nil

    private var themeSubscription: AnyCancellable?

    private let defaults: UserDefaults

    private enum Keys {
        static let appearance = "Appearance"
        static let highContrast = "HighContrast"
        static let textSize = "TextSize"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        appearance = defaults.string(forKey: Keys.appearance).flatMap(Appearance.init) ?? .system
        highContrast = defaults.bool(forKey: Keys.highContrast)
        let size = defaults.double(forKey: Keys.textSize)
        textSize = size == 0 ? Self.defaultTextSize : min(max(size, Self.textSizes.lowerBound), Self.textSizes.upperBound)
        updateTheme()
    }

    /// Uses the theme chosen in `themes` while Pro is unlocked.
    @MainActor
    func follow(themes: ThemeLibrary, pro: ProStore) {
        // Published values arrive before the properties change, so the
        // theme comes from the values themselves.
        themeSubscription = themes.$selectedID
            .combineLatest(themes.$themes, pro.$status)
            .map { id, list, status in status.isUnlocked ? list.first { $0.id == id } : nil }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] theme in self?.customTheme = theme }
    }

    func increaseTextSize() { textSize += 1 }
    func decreaseTextSize() { textSize -= 1 }
    func resetTextSize() { textSize = Self.defaultTextSize }

    var canIncreaseTextSize: Bool { textSize < Self.textSizes.upperBound }
    var canDecreaseTextSize: Bool { textSize > Self.textSizes.lowerBound }

    /// Sets the app's appearance. The windows and Sumi's system colors follow
    /// it.
    func applyAppearance() {
        switch appearance {
        case .system: NSApplication.shared.appearance = nil
        case .light: NSApplication.shared.appearance = NSAppearance(named: .aqua)
        case .dark: NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        }
    }

    private func updateTheme() {
        theme = ReaderTheme.make(highContrast: highContrast, textSize: textSize, custom: customTheme)
        background = ReaderTheme.background(customTheme, highContrast: highContrast)
        readableWidth = ReaderTheme.readableWidth(customTheme, textSize: textSize)
    }
}
