import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

extension SumiTheme {
    /// Dark text for light backgrounds, whatever the system appearance.
    public static var light: SumiTheme {
        preset(
            text: .sumi(0x1C1B1F), secondary: .sumi(0x5F6368), link: .sumi(0x1A66D2),
            code: .sumi(0x000000, alpha: 0.08), quote: .sumi(0x000000, alpha: 0.2), rule: .sumi(0x000000, alpha: 0.12),
            syntax: .light
        )
    }

    /// Light text for dark backgrounds, whatever the system appearance.
    public static var dark: SumiTheme {
        preset(
            text: .sumi(0xE6E1E5), secondary: .sumi(0xA8A8AD), link: .sumi(0x8AB4F8),
            code: .sumi(0xFFFFFF, alpha: 0.12), quote: .sumi(0xFFFFFF, alpha: 0.3), rule: .sumi(0xFFFFFF, alpha: 0.16),
            syntax: .dark
        )
    }

    /// Black and white text with stronger lines and syntax colors, for
    /// readers who need more contrast. Follows the system appearance; its
    /// colors are created once, so themes built from it compare equal.
    public static let highContrast: SumiTheme = {
        preset(
            text: .sumi(light: 0x000000, dark: 0xFFFFFF),
            secondary: .sumi(light: 0x3C3C43, dark: 0xD1D1D6),
            link: .sumi(light: 0x0040DD, dark: 0x9CC2FF),
            code: .sumi(light: 0x000000, dark: 0xFFFFFF, alpha: 0.1),
            quote: .sumi(light: 0x000000, dark: 0xFFFFFF, alpha: 0.65),
            rule: .sumi(light: 0x000000, dark: 0xFFFFFF, alpha: 0.55),
            syntax: .highContrast
        )
    }()

    private static func preset(
        text: PlatformColor,
        secondary: PlatformColor,
        link: PlatformColor,
        code: PlatformColor,
        quote: PlatformColor,
        rule: PlatformColor,
        syntax: SumiSyntaxColors
    ) -> SumiTheme {
        let base = SumiTheme.default
        return SumiTheme(
            bodyFont: base.bodyFont,
            codeFont: base.codeFont,
            textColor: text,
            secondaryTextColor: secondary,
            linkColor: link,
            codeBackgroundColor: code,
            quoteBarColor: quote,
            ruleColor: rule,
            syntaxColors: syntax
        )
    }

    #if canImport(UIKit)
    /// The theme with fonts and spacing scaled for the Dynamic Type size of
    /// `traits`, as `UIFontMetrics` scales body text. The theme's own sizes
    /// are those of the default size, Large.
    ///
    /// ``SumiDocumentView`` and `SumiView` do this by themselves; use it
    /// when you render with ``SumiRenderer`` directly.
    public func scaled(for traits: UITraitCollection) -> SumiTheme {
        let metrics = UIFontMetrics(forTextStyle: .body)
        func value(_ x: CGFloat) -> CGFloat { metrics.scaledValue(for: x, compatibleWith: traits) }
        var theme = self
        theme.bodyFont = metrics.scaledFont(for: bodyFont, compatibleWith: traits)
        theme.codeFont = metrics.scaledFont(for: codeFont, compatibleWith: traits)
        theme.blockSpacing = value(blockSpacing)
        theme.headingSpacing = value(headingSpacing)
        theme.indentWidth = value(indentWidth)
        theme.lineSpacing = value(lineSpacing)
        theme.codePadding = value(codePadding)
        theme.tableCellInsets = CGSize(width: value(tableCellInsets.width), height: value(tableCellInsets.height))
        theme.tableMaxColumnWidth = value(tableMaxColumnWidth)
        return theme
    }
    #endif
}

extension SumiSyntaxColors {
    /// Colors for light backgrounds.
    public static var light: SumiSyntaxColors {
        SumiSyntaxColors(
            keyword: .sumi(0xA73B9F), type: .sumi(0x703DAA), constant: .sumi(0x3E2FB0), string: .sumi(0xC41A16),
            number: .sumi(0x1C00CF), comment: .sumi(0x626B75), function: .sumi(0x326D74),
            attribute: .sumi(0x8A4C08), variable: .sumi(0x2C7930), property: .sumi(0x326D74)
        )
    }

    /// Colors for dark backgrounds.
    public static var dark: SumiSyntaxColors {
        SumiSyntaxColors(
            keyword: .sumi(0xFF7AB2), type: .sumi(0xDABAFF), constant: .sumi(0xB281EB), string: .sumi(0xFF8170),
            number: .sumi(0xD9C97C), comment: .sumi(0x8B949E), function: .sumi(0x78C2B3),
            attribute: .sumi(0xFFA14F), variable: .sumi(0x8BD17C), property: .sumi(0x78C2B3)
        )
    }

    /// Darker colors on light backgrounds and lighter ones on dark
    /// backgrounds, for more contrast. Follows the system appearance.
    public static let highContrast: SumiSyntaxColors = {
        SumiSyntaxColors(
            keyword: .sumi(light: 0x91005E, dark: 0xFF8AC4),
            type: .sumi(light: 0x5A2D9E, dark: 0xE2C8FF),
            constant: .sumi(light: 0x2E1F9E, dark: 0xC7B3FF),
            string: .sumi(light: 0x960F0C, dark: 0xFF9E91),
            number: .sumi(light: 0x0A3AB9, dark: 0xF5E08C),
            comment: .sumi(light: 0x47474C, dark: 0xC7C7CC),
            function: .sumi(light: 0x1A5156, dark: 0x8FE0D0),
            attribute: .sumi(light: 0x6E3A00, dark: 0xFFB870),
            variable: .sumi(light: 0x18551D, dark: 0xA5E89A),
            property: .sumi(light: 0x1A5156, dark: 0x8FE0D0)
        )
    }()
}

extension PlatformColor {
    /// A color from a 0xRRGGBB value.
    static func sumi(_ rgb: UInt32, alpha: CGFloat = 1) -> PlatformColor {
        let red = CGFloat((rgb >> 16) & 0xFF) / 255
        let green = CGFloat((rgb >> 8) & 0xFF) / 255
        let blue = CGFloat(rgb & 0xFF) / 255
        #if canImport(UIKit)
        return UIColor(red: red, green: green, blue: blue, alpha: alpha)
        #else
        return NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
        #endif
    }

    /// A color that is `light` in the light appearance and `dark` in the
    /// dark one.
    static func sumi(light: UInt32, dark: UInt32, alpha: CGFloat = 1) -> PlatformColor {
        let lightColor = sumi(light, alpha: alpha)
        let darkColor = sumi(dark, alpha: alpha)
        #if canImport(UIKit)
        return UIColor { $0.userInterfaceStyle == .dark ? darkColor : lightColor }
        #else
        return NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return isDark ? darkColor : lightColor
        }
        #endif
    }
}
