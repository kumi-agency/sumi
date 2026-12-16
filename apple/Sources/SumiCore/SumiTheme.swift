import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Fonts, colors and spacing used by the Sumi renderers.
///
/// The same theme type is used on iOS and macOS. Start from ``default`` and
/// change what you need.
public struct SumiTheme: Equatable {
    /// Font of paragraphs and list items.
    public var bodyFont: PlatformFont
    /// Font of code blocks. Inline code uses the same face, scaled to the
    /// surrounding text.
    public var codeFont: PlatformFont
    /// Size of heading levels 1 to 6, relative to the body font.
    public var headingScale: [CGFloat]
    /// Inline code size relative to the surrounding text.
    public var inlineCodeScale: CGFloat

    public var textColor: PlatformColor
    public var secondaryTextColor: PlatformColor
    public var linkColor: PlatformColor
    public var codeBackgroundColor: PlatformColor
    public var quoteBarColor: PlatformColor
    public var ruleColor: PlatformColor

    /// Space between blocks, in points.
    public var blockSpacing: CGFloat
    /// Extra space above headings, in points.
    public var headingSpacing: CGFloat
    /// Indentation per list or quote level, in points.
    public var indentWidth: CGFloat
    /// Extra space between lines of a paragraph, in points.
    public var lineSpacing: CGFloat
    /// Padding inside code blocks, in points.
    public var codePadding: CGFloat
    /// Corner radius of code blocks, in points.
    public var codeCornerRadius: CGFloat

    public init(
        bodyFont: PlatformFont,
        codeFont: PlatformFont,
        headingScale: [CGFloat] = [1.75, 1.45, 1.25, 1.1, 1.0, 0.9],
        inlineCodeScale: CGFloat = 0.92,
        textColor: PlatformColor,
        secondaryTextColor: PlatformColor,
        linkColor: PlatformColor,
        codeBackgroundColor: PlatformColor,
        quoteBarColor: PlatformColor,
        ruleColor: PlatformColor,
        blockSpacing: CGFloat = 8,
        headingSpacing: CGFloat = 8,
        indentWidth: CGFloat = 22,
        lineSpacing: CGFloat = 2,
        codePadding: CGFloat = 10,
        codeCornerRadius: CGFloat = 6
    ) {
        self.bodyFont = bodyFont
        self.codeFont = codeFont
        self.headingScale = headingScale
        self.inlineCodeScale = inlineCodeScale
        self.textColor = textColor
        self.secondaryTextColor = secondaryTextColor
        self.linkColor = linkColor
        self.codeBackgroundColor = codeBackgroundColor
        self.quoteBarColor = quoteBarColor
        self.ruleColor = ruleColor
        self.blockSpacing = blockSpacing
        self.headingSpacing = headingSpacing
        self.indentWidth = indentWidth
        self.lineSpacing = lineSpacing
        self.codePadding = codePadding
        self.codeCornerRadius = codeCornerRadius
    }

    /// The default theme, using system fonts and semantic colors that adapt
    /// to light and dark mode.
    public static var `default`: SumiTheme {
        #if canImport(UIKit)
        let body = UIFont.preferredFont(forTextStyle: .body)
        return SumiTheme(
            bodyFont: body,
            codeFont: .monospacedSystemFont(ofSize: body.pointSize * 0.88, weight: .regular),
            textColor: .label,
            secondaryTextColor: .secondaryLabel,
            linkColor: .link,
            codeBackgroundColor: .secondarySystemFill,
            quoteBarColor: .tertiaryLabel,
            ruleColor: .separator
        )
        #else
        let size = NSFont.systemFontSize
        return SumiTheme(
            bodyFont: .systemFont(ofSize: size),
            codeFont: .monospacedSystemFont(ofSize: size * 0.92, weight: .regular),
            textColor: .labelColor,
            secondaryTextColor: .secondaryLabelColor,
            linkColor: .linkColor,
            codeBackgroundColor: NSColor.secondaryLabelColor.withAlphaComponent(0.1),
            quoteBarColor: .tertiaryLabelColor,
            ruleColor: .separatorColor
        )
        #endif
    }

    /// The bold font of a heading level (1 to 6).
    public func headingFont(level: Int) -> PlatformFont {
        let index = min(max(level, 1), headingScale.count) - 1
        let scale = headingScale.indices.contains(index) ? headingScale[index] : 1
        return bodyFont.sumiResized(bodyFont.pointSize * scale).sumiAdding(bold: true, italic: false)
    }
}
