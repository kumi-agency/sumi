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
    /// Color of table borders.
    public var tableBorderColor: PlatformColor
    /// Background of a table's header row.
    public var tableHeaderBackgroundColor: PlatformColor
    /// Colors of syntax highlighting in code blocks, or `nil` for plain
    /// code.
    public var syntaxColors: SumiSyntaxColors?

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
    /// Horizontal (`width`) and vertical (`height`) padding inside table
    /// cells, in points.
    public var tableCellInsets: CGSize
    /// Widest a table column grows before its text wraps, in points,
    /// padding not included.
    public var tableMaxColumnWidth: CGFloat
    /// Size of formulas relative to the text around them. The math fonts
    /// look smaller than system fonts at the same size, as on the web, where
    /// KaTeX draws formulas at 1.21 em.
    public var mathScale: CGFloat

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
        tableBorderColor: PlatformColor? = nil,
        tableHeaderBackgroundColor: PlatformColor? = nil,
        syntaxColors: SumiSyntaxColors? = .default,
        blockSpacing: CGFloat = 8,
        headingSpacing: CGFloat = 8,
        indentWidth: CGFloat = 22,
        lineSpacing: CGFloat = 2,
        codePadding: CGFloat = 10,
        codeCornerRadius: CGFloat = 6,
        tableCellInsets: CGSize = CGSize(width: 10, height: 6),
        tableMaxColumnWidth: CGFloat = 280,
        mathScale: CGFloat = 1.15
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
        self.tableBorderColor = tableBorderColor ?? ruleColor
        self.tableHeaderBackgroundColor = tableHeaderBackgroundColor ?? codeBackgroundColor
        self.syntaxColors = syntaxColors
        self.blockSpacing = blockSpacing
        self.headingSpacing = headingSpacing
        self.indentWidth = indentWidth
        self.lineSpacing = lineSpacing
        self.codePadding = codePadding
        self.codeCornerRadius = codeCornerRadius
        self.tableCellInsets = tableCellInsets
        self.tableMaxColumnWidth = tableMaxColumnWidth
        self.mathScale = mathScale
    }

    /// The default theme, using system fonts and semantic colors that adapt
    /// to light and dark mode and to increased contrast.
    ///
    /// On iOS its fonts are the body text style at the default Dynamic Type
    /// size; the views scale them to the reader's size (see
    /// ``scaled(for:)``).
    public static var `default`: SumiTheme {
        #if canImport(UIKit)
        let body = UIFont.preferredFont(
            forTextStyle: .body, compatibleWith: UITraitCollection(preferredContentSizeCategory: .large))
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

/// Colors of the token kinds of highlighted code. Kinds without a color are
/// drawn in the code block's text color.
public struct SumiSyntaxColors: Equatable {
    public var keyword: PlatformColor?
    public var type: PlatformColor?
    public var constant: PlatformColor?
    public var string: PlatformColor?
    public var number: PlatformColor?
    public var comment: PlatformColor?
    public var function: PlatformColor?
    public var attribute: PlatformColor?
    public var variable: PlatformColor?
    public var property: PlatformColor?

    public init(
        keyword: PlatformColor? = nil,
        type: PlatformColor? = nil,
        constant: PlatformColor? = nil,
        string: PlatformColor? = nil,
        number: PlatformColor? = nil,
        comment: PlatformColor? = nil,
        function: PlatformColor? = nil,
        attribute: PlatformColor? = nil,
        variable: PlatformColor? = nil,
        property: PlatformColor? = nil
    ) {
        self.keyword = keyword
        self.type = type
        self.constant = constant
        self.string = string
        self.number = number
        self.comment = comment
        self.function = function
        self.attribute = attribute
        self.variable = variable
        self.property = property
    }

    /// System colors, which adapt to light and dark mode.
    public static var `default`: SumiSyntaxColors {
        #if canImport(UIKit)
        SumiSyntaxColors(
            keyword: .systemPink, type: .systemPurple, constant: .systemIndigo, string: .systemRed,
            number: .systemBlue, comment: .secondaryLabel, function: .systemTeal, attribute: .systemOrange,
            variable: .systemGreen, property: .systemTeal
        )
        #else
        SumiSyntaxColors(
            keyword: .systemPink, type: .systemPurple, constant: .systemIndigo, string: .systemRed,
            number: .systemBlue, comment: .secondaryLabelColor, function: .systemTeal, attribute: .systemOrange,
            variable: .systemGreen, property: .systemTeal
        )
        #endif
    }

    /// The color of a token kind.
    public func color(for kind: CodeTokenKind) -> PlatformColor? {
        switch kind {
        case .keyword: return keyword
        case .type: return type
        case .constant: return constant
        case .string: return string
        case .number: return number
        case .comment: return comment
        case .function: return function
        case .attribute: return attribute
        case .variable: return variable
        case .property: return property
        }
    }
}
