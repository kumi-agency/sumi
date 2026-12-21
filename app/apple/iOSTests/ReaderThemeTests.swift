import SumiCore
import SumiReaderKit
import UIKit
import XCTest
@testable import SumiApp

/// How a custom theme (SumiApp Pro) turns into the document's look.
final class ReaderThemeTests: XCTestCase {
    private let light = UITraitCollection(userInterfaceStyle: .light)
    private let dark = UITraitCollection(userInterfaceStyle: .dark)

    private func hex(_ color: UIColor, _ traits: UITraitCollection) -> String {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        color.resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return CustomTheme.hex(red: red, green: green, blue: blue)
    }

    func testUsesTheFontSpacingAndColorsOfATheme() {
        let custom = CustomTheme.sepia()
        let theme = ReaderTheme.make(highContrast: false, textSize: 17, custom: custom)
        XCTAssertEqual(theme.bodyFont.fontDescriptor.symbolicTraits.contains(.traitMonoSpace), false)
        XCTAssertNotEqual(theme.bodyFont.fontName, UIFont.systemFont(ofSize: 17).fontName, "a serif font")
        XCTAssertEqual(theme.lineSpacing, CGFloat(custom.extraLineSpacing(textSize: 17)), accuracy: 0.001)
        XCTAssertEqual(hex(theme.textColor, light), custom.light.text)
        XCTAssertEqual(hex(theme.textColor, dark), custom.dark?.text)
        XCTAssertEqual(hex(theme.linkColor, light), custom.light.accent)
        XCTAssertEqual(hex(theme.codeBackgroundColor, dark), custom.dark?.code)

        let page = ReaderTheme.background(custom, highContrast: false)
        XCTAssertEqual(page.map { hex($0, light) }, custom.light.background)
        XCTAssertEqual(ReaderTheme.readableWidth(custom, textSize: 17), CGFloat(72 * 17 * 0.5))
    }

    func testTheSameThemeTwiceIsEqual() {
        let custom = CustomTheme.sepia()
        XCTAssertEqual(
            ReaderTheme.make(highContrast: false, textSize: 17, custom: custom),
            ReaderTheme.make(highContrast: false, textSize: 17, custom: custom),
            "views compare themes to tell whether to lay the document out again")
    }

    func testWithoutDarkColorsDarkModeKeepsTheReadersOwn() {
        var custom = CustomTheme.sepia()
        custom.dark = nil
        let theme = ReaderTheme.make(highContrast: false, textSize: 17, custom: custom)
        XCTAssertEqual(hex(theme.textColor, dark), hex(SumiTheme.default.textColor, dark))
        XCTAssertEqual(hex(theme.textColor, light), custom.light.text)
    }

    func testHighContrastKeepsItsColors() {
        let custom = CustomTheme.sepia()
        let theme = ReaderTheme.make(highContrast: true, textSize: 17, custom: custom)
        XCTAssertEqual(hex(theme.textColor, light), hex(SumiTheme.highContrast.textColor, light))
        XCTAssertNil(ReaderTheme.background(custom, highContrast: true))
    }

    func testTheLibraryKeepsThemesAndTheOneInUse() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "ReaderThemeTests"))
        defaults.removePersistentDomain(forName: "ReaderThemeTests")
        let library = ThemeLibrary(store: CustomThemes(defaults: defaults))
        let theme = library.newTheme()
        library.save(theme)
        library.select(theme.id)
        XCTAssertEqual(library.selected, theme)
        XCTAssertNil(library.active(proUnlocked: false), "themes need Pro")
        XCTAssertEqual(library.active(proUnlocked: true), theme)
        XCTAssertEqual(library.newTheme().name, "My Theme 2")
        library.delete(theme.id)
        XCTAssertNil(library.selectedID)
        XCTAssertTrue(library.themes.isEmpty)
    }
}
