#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif
import SumiCore
import SumiReaderKit

/// How the reader turns its settings into a Sumi theme. Used by the app and
/// by the Quick Look preview, so that a preview looks like the document in
/// the app.
enum ReaderTheme {
    /// The size of body text, in points, when the user has not changed it:
    /// the system's body size on iOS and iPadOS, where Dynamic Type scales
    /// it, and a little smaller on macOS.
    #if os(iOS)
    static let defaultTextSize: Double = 17
    #else
    static let defaultTextSize: Double = 15
    #endif

    /// How the reader parses: soft breaks as spaces, like a web page, and
    /// highlighted code.
    static let parseOptions = ParseOptions(softBreak: .space, highlightCode: true, math: true, diagrams: true)

    /// The theme for a text size. Both base themes use colors that follow
    /// the appearance, so text and background always match in light and
    /// dark mode.
    ///
    /// A custom theme (SumiApp Pro) sets the font, the line spacing and the
    /// colors. With high contrast on, its colors give way to the high
    /// contrast ones, so text stays as easy to read as the user asked for.
    static func make(highContrast: Bool, textSize: Double, custom: CustomTheme? = nil) -> SumiTheme {
        guard let custom else { return build(highContrast: highContrast, textSize: textSize, custom: nil) }
        // A custom theme's colors are made anew on every call and never
        // equal the last ones, so the theme is kept: views compare themes to
        // tell whether to lay the document out again.
        let key = CacheKey(highContrast: highContrast, textSize: textSize, custom: custom)
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if let cached = cache[key] { return cached }
        let theme = build(highContrast: highContrast, textSize: textSize, custom: custom)
        if cache.count > 16 { cache.removeAll() }
        cache[key] = theme
        return theme
    }

    private struct CacheKey: Hashable {
        var highContrast: Bool
        var textSize: Double
        var custom: CustomTheme
    }

    private static var cache: [CacheKey: SumiTheme] = [:]
    private static let cacheLock = NSLock()

    private static func build(highContrast: Bool, textSize: Double, custom: CustomTheme?) -> SumiTheme {
        var theme = highContrast ? SumiTheme.highContrast : SumiTheme.default
        let size = CGFloat(textSize)
        theme.bodyFont = .systemFont(ofSize: size)
        theme.codeFont = .monospacedSystemFont(ofSize: size * 0.9, weight: .regular)
        theme.lineSpacing = max(2, size * 0.25)
        theme.blockSpacing = max(8, size * 0.7)
        guard let custom else { return theme }

        theme.bodyFont = font(custom.font, size: size)
        theme.lineSpacing = CGFloat(custom.extraLineSpacing(textSize: textSize))
        guard !highContrast else { return theme }
        let base = theme
        theme.textColor = color(custom.light.text, custom.dark?.text, otherwise: base.textColor)
        theme.secondaryTextColor = color(custom.light.text, custom.dark?.text, alpha: 0.7, otherwise: base.secondaryTextColor)
        theme.linkColor = color(custom.light.accent, custom.dark?.accent, otherwise: base.linkColor)
        theme.codeBackgroundColor = color(custom.light.code, custom.dark?.code, otherwise: base.codeBackgroundColor)
        theme.tableHeaderBackgroundColor = theme.codeBackgroundColor
        theme.quoteBarColor = color(custom.light.text, custom.dark?.text, alpha: 0.3, otherwise: base.quoteBarColor)
        theme.ruleColor = color(custom.light.text, custom.dark?.text, alpha: 0.2, otherwise: base.ruleColor)
        theme.tableBorderColor = theme.ruleColor
        return theme
    }

    /// The page behind the text for a custom theme, or `nil` for the
    /// system's background.
    static func background(_ custom: CustomTheme?, highContrast: Bool) -> PlatformColor? {
        guard let custom, !highContrast else { return nil }
        #if canImport(UIKit)
        let system = UIColor.systemBackground
        #else
        let system = NSColor.textBackgroundColor
        #endif
        return color(custom.light.background, custom.dark?.background, otherwise: system)
    }

    /// The widest that lines may run for a custom theme, in points.
    static func readableWidth(_ custom: CustomTheme?, textSize: Double) -> CGFloat? {
        custom?.readableWidth(textSize: textSize).map { CGFloat($0) }
    }

    private static func font(_ font: CustomTheme.Font, size: CGFloat) -> PlatformFont {
        #if canImport(UIKit)
        let system = UIFont.systemFont(ofSize: size)
        let design: UIFontDescriptor.SystemDesign
        switch font {
        case .system: return system
        case .serif: design = .serif
        case .rounded: design = .rounded
        case .monospaced: design = .monospaced
        }
        guard let descriptor = system.fontDescriptor.withDesign(design) else { return system }
        return UIFont(descriptor: descriptor, size: size)
        #else
        let system = NSFont.systemFont(ofSize: size)
        let design: NSFontDescriptor.SystemDesign
        switch font {
        case .system: return system
        case .serif: design = .serif
        case .rounded: design = .rounded
        case .monospaced: design = .monospaced
        }
        guard let descriptor = system.fontDescriptor.withDesign(design) else { return system }
        return NSFont(descriptor: descriptor, size: size) ?? system
        #endif
    }

    /// A color that is `light` in light mode and `dark` in dark mode; with
    /// no dark color, the reader's own color in dark mode.
    private static func color(_ light: String, _ dark: String?, alpha: CGFloat = 1, otherwise fallback: PlatformColor) -> PlatformColor {
        let lightColor = platformColor(light, alpha: alpha) ?? fallback
        let darkColor = dark.flatMap { platformColor($0, alpha: alpha) } ?? fallback
        #if canImport(UIKit)
        return UIColor { traits in
            traits.userInterfaceStyle == .dark ? darkColor.resolvedColor(with: traits) : lightColor
        }
        #else
        return NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? darkColor : lightColor
        }
        #endif
    }

    private static func platformColor(_ hex: String, alpha: CGFloat) -> PlatformColor? {
        guard let rgb = CustomTheme.rgb(hex) else { return nil }
        #if canImport(UIKit)
        return UIColor(red: rgb.red, green: rgb.green, blue: rgb.blue, alpha: alpha)
        #else
        return NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: alpha)
        #endif
    }
}
