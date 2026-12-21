import Foundation

/// A theme of the user's own (SumiApp Pro): the font, the line spacing, how
/// wide lines may run, and the colors for light and dark mode. Saved as a
/// small JSON file (`.sumitheme`) that SumiApp reads the same way on every
/// platform, so a theme made on a Mac also works on Android.
public struct CustomTheme: Codable, Hashable, Identifiable, Sendable {
    /// The kind of type for body text. The app picks the system's font of
    /// that kind, so a theme needs no fonts installed.
    public enum Font: String, Codable, CaseIterable, Identifiable, Sendable {
        public var id: Self { self }

        case system, serif, rounded, monospaced

        public var title: String {
            switch self {
            case .system: return "System"
            case .serif: return "Serif"
            case .rounded: return "Rounded"
            case .monospaced: return "Monospaced"
            }
        }
    }

    /// Colors as `#RRGGBB` text.
    public struct Colors: Codable, Hashable, Sendable {
        public var text: String
        public var background: String
        /// Links, and the marks of the current search match.
        public var accent: String
        /// The background of code blocks and inline code.
        public var code: String

        public init(text: String, background: String, accent: String, code: String) {
            self.text = text
            self.background = background
            self.accent = accent
            self.code = code
        }
    }

    public static let lineSpacingRange: ClosedRange<Double> = 1.0...2.4
    public static let lineWidthRange: ClosedRange<Int> = 40...140
    /// The extension of theme files.
    public static let fileExtension = "sumitheme"

    /// Tells a theme file from other JSON.
    public var format = "sumi-theme"
    public var version = 1
    public var id: UUID
    public var name: String
    public var font: Font
    /// The distance from one line to the next, as a multiple of the text
    /// size.
    public var lineSpacing: Double
    /// The most characters a line holds, roughly; `nil` for the width of the
    /// window.
    public var lineWidth: Int?
    public var light: Colors
    /// The colors in dark mode; `nil` uses the reader's own dark colors.
    public var dark: Colors?

    public init(
        id: UUID = UUID(),
        name: String,
        font: Font = .system,
        lineSpacing: Double = 1.5,
        lineWidth: Int? = 80,
        light: Colors,
        dark: Colors? = nil
    ) {
        self.id = id
        self.name = name
        self.font = font
        self.lineSpacing = lineSpacing
        self.lineWidth = lineWidth
        self.light = light
        self.dark = dark
    }

    /// Warm paper colors, a serif font and short lines: the starting point
    /// of a new theme.
    public static func sepia(name: String = "Sepia") -> CustomTheme {
        CustomTheme(
            name: name,
            font: .serif,
            lineSpacing: 1.6,
            lineWidth: 72,
            light: Colors(text: "#433422", background: "#F4ECD8", accent: "#8A4B08", code: "#EADFC4"),
            dark: Colors(text: "#E8DCC2", background: "#2B2621", accent: "#E0A458", code: "#3A332C")
        )
    }

    public enum ReadError: Error, Equatable {
        /// The file is not JSON, or not a SumiApp theme.
        case notATheme
        /// A theme from a newer SumiApp.
        case newerVersion(Int)
        /// A color that is not `#RRGGBB`.
        case badColor(String)
    }

    /// Reads a theme file. Values out of range are brought into range, and
    /// the theme gets a new id, so that importing a file twice makes two
    /// themes.
    public static func read(_ data: Data) throws -> CustomTheme {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["format"] as? String == "sumi-theme"
        else { throw ReadError.notATheme }
        if let version = object["version"] as? Int, version > 1 { throw ReadError.newerVersion(version) }
        // A file written by hand may leave the id out.
        var complete = object
        if complete["id"] == nil { complete["id"] = UUID().uuidString }
        if complete["version"] == nil { complete["version"] = 1 }
        guard let fixed = try? JSONSerialization.data(withJSONObject: complete),
              var theme = try? JSONDecoder().decode(CustomTheme.self, from: fixed)
        else { throw ReadError.notATheme }
        for color in [theme.light.text, theme.light.background, theme.light.accent, theme.light.code]
            + [theme.dark?.text, theme.dark?.background, theme.dark?.accent, theme.dark?.code].compactMap({ $0 })
        where Self.rgb(color) == nil {
            throw ReadError.badColor(color)
        }
        theme.id = UUID()
        theme.name = theme.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if theme.name.isEmpty { theme.name = "Imported Theme" }
        theme.lineSpacing = min(max(theme.lineSpacing, lineSpacingRange.lowerBound), lineSpacingRange.upperBound)
        theme.lineWidth = theme.lineWidth.map { min(max($0, lineWidthRange.lowerBound), lineWidthRange.upperBound) }
        return theme
    }

    /// The space to add between lines, in points, for ``lineSpacing`` at a
    /// text size: the system font's own lines are about 1.2 times the size
    /// apart.
    public func extraLineSpacing(textSize: Double) -> Double {
        max(0, (lineSpacing - 1.2) * textSize)
    }

    /// The widest that text may run, in points, for ``lineWidth`` at a text
    /// size, taking a character as half the size wide; `nil` for no limit.
    public func readableWidth(textSize: Double) -> Double? {
        lineWidth.map { Double($0) * textSize * 0.5 }
    }

    /// The theme as a file, readable by people too.
    public func fileData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    /// A file name for the theme: its name, with characters that file
    /// systems refuse left out.
    public var fileName: String {
        let cleaned = name.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined()
        return (cleaned.isEmpty ? "Theme" : cleaned) + "." + Self.fileExtension
    }

    /// Red, green and blue from 0 to 1 of a `#RRGGBB` color, or `nil` when
    /// it is not one.
    public static func rgb(_ hex: String) -> (red: Double, green: Double, blue: Double)? {
        var text = hex.trimmingCharacters(in: .whitespaces)
        guard text.hasPrefix("#") else { return nil }
        text.removeFirst()
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        return (Double((value >> 16) & 0xFF) / 255, Double((value >> 8) & 0xFF) / 255, Double(value & 0xFF) / 255)
    }

    /// `#RRGGBB` for red, green and blue from 0 to 1.
    public static func hex(red: Double, green: Double, blue: Double) -> String {
        func byte(_ value: Double) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(red), byte(green), byte(blue))
    }
}

/// The user's themes and the one in use, kept in user defaults.
public final class CustomThemes {
    private let defaults: UserDefaults
    private let key = "CustomThemes"
    private let selectedKey = "SelectedTheme"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var all: [CustomTheme] {
        get {
            guard let data = defaults.data(forKey: key) else { return [] }
            return (try? JSONDecoder().decode([CustomTheme].self, from: data)) ?? []
        }
        set {
            defaults.set(try? JSONEncoder().encode(newValue), forKey: key)
            if let selected = selectedID, !newValue.contains(where: { $0.id == selected }) { selectedID = nil }
        }
    }

    /// The theme in use; `nil` for the reader's own look.
    public var selectedID: UUID? {
        get { defaults.string(forKey: selectedKey).flatMap(UUID.init(uuidString:)) }
        set { defaults.set(newValue?.uuidString, forKey: selectedKey) }
    }

    public var selected: CustomTheme? {
        guard let id = selectedID else { return nil }
        return all.first { $0.id == id }
    }

    /// Adds a theme, or replaces the one with its id.
    public func save(_ theme: CustomTheme) {
        var themes = all
        if let index = themes.firstIndex(where: { $0.id == theme.id }) {
            themes[index] = theme
        } else {
            themes.append(theme)
        }
        all = themes
    }

    public func delete(_ id: UUID) {
        all = all.filter { $0.id != id }
    }
}
