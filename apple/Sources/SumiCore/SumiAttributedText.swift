import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

extension NSAttributedString.Key {
    /// The link target of a range, as written in the Markdown source. Set
    /// together with `.link` so hosts can read the original string even when
    /// it is not a valid `URL`.
    public static let sumiLink = NSAttributedString.Key("SumiLink")
    /// Set on inline code ranges.
    public static let sumiInlineCode = NSAttributedString.Key("SumiInlineCode")
}

/// Converts a `StyledText` from the Rust core into an `NSAttributedString`.
///
/// Span offsets are UTF-16 code units, which is exactly how `NSString` and
/// `NSAttributedString` index text, so ranges map one to one. Nested spans
/// (for example a bold link containing inline code) are combined.
public enum SumiAttributedText {
    /// Builds the attributed string for `text` in `font` and `color`.
    ///
    /// Formulas become images, in text attachments, drawn in the color that
    /// `resolveColor` gives for their text color: pass one that resolves
    /// dynamic colors for the view's appearance.
    public static func make(
        _ text: StyledText,
        font: PlatformFont,
        color: PlatformColor,
        theme: SumiTheme,
        resolveColor: (PlatformColor) -> CGColor = { $0.cgColor }
    ) -> NSAttributedString {
        let result = NSMutableAttributedString(
            string: text.raw,
            attributes: [.font: font, .foregroundColor: color]
        )
        let length = result.length
        guard !text.spans.isEmpty, length > 0 else { return result }

        func clamp(_ value: UInt32) -> Int { min(Int(value), length) }

        // Split the text at every span boundary and style each piece with
        // all the spans that cover it.
        var cuts = Set([0, length])
        for span in text.spans {
            cuts.insert(clamp(span.utf16Start))
            cuts.insert(clamp(span.utf16End))
        }
        let sorted = cuts.sorted()
        for (start, end) in zip(sorted, sorted.dropFirst()) where end > start {
            var bold = false
            var italic = false
            var code = false
            var strike = false
            var dim = false
            var link: String?
            var image: String?
            for span in text.spans where clamp(span.utf16Start) <= start && clamp(span.utf16End) >= end {
                switch span.style {
                case .strong: bold = true
                case .emphasis: italic = true
                case .code: code = true
                case .strikethrough: strike = true
                case .link(let url, _): link = url
                case .image(let url, _): italic = true; dim = true; image = url
                case .html: dim = true
                case .math: break
                }
            }
            let range = NSRange(location: start, length: end - start)
            var styled = font
            if code {
                styled = theme.codeFont.sumiResized(font.pointSize * theme.inlineCodeScale)
                result.addAttribute(.sumiInlineCode, value: true, range: range)
                result.addAttribute(.backgroundColor, value: theme.codeBackgroundColor, range: range)
            }
            styled = styled.sumiAdding(bold: bold, italic: italic)
            if styled != font {
                result.addAttribute(.font, value: styled, range: range)
            }
            if strike {
                result.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range)
            }
            if dim {
                result.addAttribute(.foregroundColor, value: theme.secondaryTextColor, range: range)
            }
            if let image {
                result.addAttribute(.sumiImage, value: image, range: range)
            }
            if let link {
                result.addAttribute(.sumiLink, value: link, range: range)
                if let url = URL(string: link) {
                    result.addAttribute(.link, value: url, range: range)
                }
                result.addAttribute(.foregroundColor, value: theme.linkColor, range: range)
            }
        }
        insertFormulas(text, into: result, font: font, color: color, theme: theme, resolveColor: resolveColor)
        return result
    }

    /// Replaces the placeholder character of each formula with an image of
    /// it, or with its source when it cannot be laid out.
    private static func insertFormulas(
        _ text: StyledText,
        into result: NSMutableAttributedString,
        font: PlatformFont,
        color: PlatformColor,
        theme: SumiTheme,
        resolveColor: (PlatformColor) -> CGColor
    ) {
        let formulas: [(location: Int, latex: String, display: Bool)] = text.spans.compactMap {
            span -> (location: Int, latex: String, display: Bool)? in
            guard case let .math(latex, display) = span.style, span.utf16End > span.utf16Start,
                  Int(span.utf16Start) < result.length
            else { return nil }
            return (Int(span.utf16Start), latex, display)
        }
        // From the end, so that a replacement does not move the formulas
        // still to be replaced.
        for formula in formulas.reversed() {
            let range = NSRange(location: formula.location, length: 1)
            var attributes = result.attributes(at: formula.location, effectiveRange: nil)
            let runFont = attributes[.font] as? PlatformFont ?? font
            let runColor = attributes[.foregroundColor] as? PlatformColor ?? color
            attributes[.sumiMath] = formula.latex
            if let attachment = SumiMath.attachment(
                latex: formula.latex, display: formula.display, fontSize: runFont.pointSize * theme.mathScale,
                color: resolveColor(runColor)
            ) {
                attributes[.attachment] = attachment
                result.setAttributes(attributes, range: range)
            } else {
                let dollars = formula.display ? "$$" : "$"
                attributes[.font] = theme.codeFont.sumiResized(runFont.pointSize * theme.inlineCodeScale)
                attributes[.foregroundColor] = theme.secondaryTextColor
                result.replaceCharacters(
                    in: range, with: NSAttributedString(string: dollars + formula.latex + dollars, attributes: attributes))
            }
        }
    }
}
