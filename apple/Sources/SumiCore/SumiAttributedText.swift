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
    public static func make(
        _ text: StyledText,
        font: PlatformFont,
        color: PlatformColor,
        theme: SumiTheme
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
        return result
    }
}
