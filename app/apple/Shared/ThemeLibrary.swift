import Combine
import Foundation
import SumiReaderKit
import SwiftUI
import UniformTypeIdentifiers

/// The user's own themes (SumiApp Pro) and the one in use, for the views.
/// Kept in user defaults by ``CustomThemes``.
final class ThemeLibrary: ObservableObject {
    static let shared = ThemeLibrary()

    @Published private(set) var themes: [CustomTheme]
    /// The theme chosen; `nil` for SumiApp's own look.
    @Published private(set) var selectedID: UUID?

    private let store: CustomThemes

    init(store: CustomThemes = CustomThemes()) {
        self.store = store
        themes = store.all
        selectedID = store.selectedID
    }

    var selected: CustomTheme? {
        guard let selectedID else { return nil }
        return themes.first { $0.id == selectedID }
    }

    /// The theme documents use: the chosen one with Pro, none without.
    /// Themes stay saved when Pro is locked, for instance after a refund.
    func active(proUnlocked: Bool) -> CustomTheme? {
        proUnlocked ? selected : nil
    }

    func select(_ id: UUID?) {
        store.selectedID = id
        reload()
    }

    /// Adds a theme, or saves the changes to one.
    func save(_ theme: CustomTheme) {
        store.save(theme)
        reload()
    }

    func delete(_ id: UUID) {
        store.delete(id)
        reload()
    }

    /// Adds the theme in a `.sumitheme` file.
    @discardableResult
    func importTheme(from data: Data) throws -> CustomTheme {
        let theme = try CustomTheme.read(data)
        save(theme)
        return theme
    }

    /// A new theme to start from, with a name no other theme has.
    func newTheme() -> CustomTheme {
        let names = Set(themes.map(\.name))
        var name = "My Theme"
        var number = 2
        while names.contains(name) {
            name = "My Theme \(number)"
            number += 1
        }
        return CustomTheme.sepia(name: name)
    }

    private func reload() {
        themes = store.all
        selectedID = store.selectedID
    }
}

extension CustomTheme {
    /// Theme files: JSON with the `.sumitheme` extension.
    static var contentType: UTType {
        UTType(filenameExtension: fileExtension, conformingTo: .json) ?? .json
    }
}

extension CustomTheme.ReadError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notATheme:
            return "The file is not a SumiApp theme."
        case .newerVersion:
            return "The theme was made with a newer version of SumiApp. Update SumiApp to use it."
        case .badColor(let color):
            return "The theme has a color SumiApp can’t read: “\(color)”. Colors are written as #RRGGBB."
        }
    }
}

/// A theme as a file, for SwiftUI's file exporter.
struct ThemeFile: FileDocument {
    static var readableContentTypes: [UTType] { [CustomTheme.contentType, .json] }

    let data: Data

    init(theme: CustomTheme) throws {
        data = try theme.fileData()
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

extension Color {
    /// A `#RRGGBB` color, or clear when it is not one.
    init(themeHex hex: String) {
        if let rgb = CustomTheme.rgb(hex) {
            self.init(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue)
        } else {
            self = .clear
        }
    }

    /// The color as `#RRGGBB`, in sRGB.
    var themeHex: String {
        #if canImport(UIKit)
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        UIColor(self).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        #else
        let color = NSColor(self).usingColorSpace(.sRGB) ?? .black
        let red = color.redComponent, green = color.greenComponent, blue = color.blueComponent
        #endif
        return CustomTheme.hex(red: Double(red), green: Double(green), blue: Double(blue))
    }
}
