#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif
import SumiCore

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
    static let parseOptions = ParseOptions(softBreak: .space, highlightCode: true, math: true)

    /// The theme for a text size. Both base themes use colors that follow
    /// the appearance, so text and background always match in light and
    /// dark mode.
    static func make(highContrast: Bool, textSize: Double) -> SumiTheme {
        var theme = highContrast ? SumiTheme.highContrast : SumiTheme.default
        let size = CGFloat(textSize)
        theme.bodyFont = .systemFont(ofSize: size)
        theme.codeFont = .monospacedSystemFont(ofSize: size * 0.9, weight: .regular)
        theme.lineSpacing = max(2, size * 0.25)
        theme.blockSpacing = max(8, size * 0.7)
        return theme
    }
}
