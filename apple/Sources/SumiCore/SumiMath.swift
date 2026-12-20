import CoreGraphics
import CoreText
import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

extension NSAttributedString.Key {
    /// Set on a formula, with its LaTeX source as the value.
    public static let sumiMath = NSAttributedString.Key("SumiMath")
}

/// Draws LaTeX formulas, laid out by the Rust core
/// (``mathLayout(latex:display:)``), with the KaTeX fonts that this package
/// bundles. There is no WebView: glyphs, rules and paths are drawn with Core
/// Graphics and Core Text.
public enum SumiMath {
    /// Space around a formula's image, in em, so that glyphs that reach a
    /// little past their box, such as italic letters, are not cut off.
    static let padding: CGFloat = 0.06

    // MARK: Layouts

    private final class LayoutBox {
        let result: Result<MathLayout, MathError>

        init(_ result: Result<MathLayout, MathError>) {
            self.result = result
        }
    }

    private static let layouts: NSCache<NSString, LayoutBox> = {
        let cache = NSCache<NSString, LayoutBox>()
        cache.countLimit = 1024
        return cache
    }()

    /// The layout of a formula, kept in a cache shared by every view.
    public static func cachedLayout(latex: String, display: Bool) -> Result<MathLayout, MathError> {
        let key = ((display ? "D" : "T") + latex) as NSString
        if let box = layouts.object(forKey: key) { return box.result }
        let result: Result<MathLayout, MathError>
        do {
            result = .success(try mathLayout(latex: latex, display: display))
        } catch let error as MathError {
            result = .failure(error)
        } catch {
            result = .failure(MathError(message: "\(error)"))
        }
        layouts.setObject(LayoutBox(result), forKey: key)
        return result
    }

    /// Whether `blocks` hold a formula: a math block, or math within text or
    /// a table cell.
    public static func contains(_ blocks: [Block]) -> Bool {
        func hasMath(_ text: StyledText) -> Bool {
            text.spans.contains { if case .math = $0.style { return true } else { return false } }
        }
        return blocks.contains { block in
            switch block.kind {
            case .math:
                return true
            case .table(_, let header, let rows):
                return header.contains(where: hasMath) || rows.contains { $0.cells.contains(where: hasMath) }
            default:
                return hasMath(block.text)
            }
        }
    }

    // MARK: Fonts

    private static let lock = NSLock()
    private static var graphicsFonts: [MathFont: CGFont] = [:]
    private static var missingFonts = Set<MathFont>()

    /// A KaTeX font, loaded once from this package's resources.
    static func graphicsFont(_ font: MathFont) -> CGFont? {
        lock.lock()
        defer { lock.unlock() }
        if let loaded = graphicsFonts[font] { return loaded }
        guard !missingFonts.contains(font), let name = font.name,
              let url = Bundle.module.url(forResource: "KaTeX_\(name)", withExtension: "ttf", subdirectory: "KaTeX"),
              let provider = CGDataProvider(url: url as CFURL),
              let loaded = CGFont(provider)
        else {
            missingFonts.insert(font)
            return nil
        }
        graphicsFonts[font] = loaded
        return loaded
    }

    /// Whether the KaTeX fonts are there. Without them formulas show as
    /// their LaTeX source.
    public static var fontsAvailable: Bool { graphicsFont(.mainRegular) != nil }

    private struct FontKey: Hashable {
        let font: MathFont
        let size: CGFloat
    }

    // MARK: Drawing

    /// Draws `layout` with its top left corner at `origin` and `fontSize`
    /// points to the em, in `color` where the formula sets no color of its
    /// own. The context's y axis must point down, as in a view or an image
    /// renderer.
    public static func draw(
        _ layout: MathLayout, in context: CGContext, at origin: CGPoint, fontSize: CGFloat, color: CGColor
    ) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: origin.x, y: origin.y)
        var fonts: [FontKey: CTFont] = [:]
        func point(_ x: Float, _ y: Float) -> CGPoint { CGPoint(x: CGFloat(x) * fontSize, y: CGFloat(y) * fontSize) }
        // Rules thinner than a hairline disappear on screen.
        let minimumRule = 0.5 / max(1, context.ctm.a.magnitude)

        for item in layout.items {
            switch item {
            case let .glyph(x, y, size, font, char, itemColor):
                let pointSize = CGFloat(size) * fontSize
                guard pointSize > 0, let scalar = Unicode.Scalar(char) else { continue }
                drawGlyph(
                    scalar, font: font, size: pointSize, at: point(x, y), color: itemColor.map(cgColor) ?? color,
                    in: context, fonts: &fonts
                )
            case let .line(x, y, width, thickness, dashed, itemColor):
                context.setFillColor(itemColor.map(cgColor) ?? color)
                let t = max(CGFloat(thickness) * fontSize, minimumRule)
                let start = point(x, y)
                let length = CGFloat(width) * fontSize
                if dashed {
                    let dash = max(t * 3, 0.15 * fontSize)
                    var offset: CGFloat = 0
                    while offset < length {
                        context.fill(CGRect(x: start.x + offset, y: start.y - t / 2, width: min(dash, length - offset), height: t))
                        offset += dash * 2
                    }
                } else {
                    context.fill(CGRect(x: start.x, y: start.y - t / 2, width: length, height: t))
                }
            case let .rect(x, y, width, height, itemColor):
                context.setFillColor(itemColor.map(cgColor) ?? color)
                let corner = point(x, y)
                context.fill(CGRect(
                    x: corner.x, y: corner.y,
                    width: max(CGFloat(width) * fontSize, minimumRule), height: CGFloat(height) * fontSize
                ))
            case let .path(x, y, fill, commands, itemColor):
                let paths = subpaths(commands, origin: point(x, y), scale: fontSize)
                let pathColor = itemColor.map(cgColor) ?? color
                if fill {
                    // Each subpath on its own, as KaTeX's SVG paths expect.
                    context.setFillColor(pathColor)
                    for path in paths {
                        context.addPath(path)
                        context.fillPath()
                    }
                } else {
                    context.setStrokeColor(pathColor)
                    context.setLineWidth(CGFloat(MathLayout.strokeWidth) * fontSize)
                    context.setLineCap(.round)
                    context.setLineJoin(.round)
                    for path in paths { context.addPath(path) }
                    context.strokePath()
                }
            }
        }
    }

    private static func subpaths(_ commands: [MathPathCommand], origin: CGPoint, scale: CGFloat) -> [CGMutablePath] {
        func p(_ x: Float, _ y: Float) -> CGPoint {
            CGPoint(x: origin.x + CGFloat(x) * scale, y: origin.y + CGFloat(y) * scale)
        }
        var paths: [CGMutablePath] = []
        var current: CGMutablePath?
        func ensurePath(startingAt start: CGPoint) -> CGMutablePath {
            if let current { return current }
            let path = CGMutablePath()
            path.move(to: start)
            paths.append(path)
            current = path
            return path
        }
        for command in commands {
            switch command {
            case let .moveTo(x, y):
                let path = CGMutablePath()
                path.move(to: p(x, y))
                paths.append(path)
                current = path
            case let .lineTo(x, y):
                ensurePath(startingAt: p(x, y)).addLine(to: p(x, y))
            case let .cubicTo(x1, y1, x2, y2, x, y):
                ensurePath(startingAt: p(x1, y1)).addCurve(to: p(x, y), control1: p(x1, y1), control2: p(x2, y2))
            case let .quadTo(x1, y1, x, y):
                ensurePath(startingAt: p(x1, y1)).addQuadCurve(to: p(x, y), control: p(x1, y1))
            case .close:
                current?.closeSubpath()
            }
        }
        return paths
    }

    private static func drawGlyph(
        _ scalar: Unicode.Scalar, font: MathFont, size: CGFloat, at position: CGPoint, color: CGColor,
        in context: CGContext, fonts: inout [FontKey: CTFont]
    ) {
        var units = Array(String(Character(scalar)).utf16)
        let count = units.count
        var glyphs = [CGGlyph](repeating: 0, count: count)
        var ctFont: CTFont?
        if font != .system {
            let key = FontKey(font: font, size: size)
            if let cached = fonts[key] {
                ctFont = cached
            } else if let graphics = graphicsFont(font) {
                let created = CTFontCreateWithGraphicsFont(graphics, size, nil, nil)
                fonts[key] = created
                ctFont = created
            }
            if let candidate = ctFont, !CTFontGetGlyphsForCharacters(candidate, &units, &glyphs, count) {
                ctFont = nil
            }
        }
        if ctFont == nil {
            // A character the KaTeX fonts lack, such as CJK in \text{}: the
            // system font, or the font the system picks for the character.
            let base = CTFontCreateUIFontForLanguage(.system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
            let fallback = CTFontCreateForString(base, String(Character(scalar)) as CFString, CFRange(location: 0, length: count))
            guard CTFontGetGlyphsForCharacters(fallback, &units, &glyphs, count) else { return }
            ctFont = fallback
        }
        guard let ctFont else { return }
        // Flip around the glyph's origin, so that it stands upright in the
        // y-down context whatever the text matrix.
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: position.x, y: position.y)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        context.setFillColor(color)
        var origin = CGPoint.zero
        CTFontDrawGlyphs(ctFont, &glyphs, &origin, 1, context)
    }

    /// A `0xRRGGBBAA` color.
    static func cgColor(_ rgba: UInt32) -> CGColor {
        func component(_ shift: UInt32) -> CGFloat { CGFloat((rgba >> shift) & 0xFF) / 255 }
        return CGColor(srgbRed: component(24), green: component(16), blue: component(8), alpha: component(0))
    }

    // MARK: Images and attachments

    /// An image of `layout` at `fontSize` points to the em, with ``padding``
    /// em around it.
    public static func image(_ layout: MathLayout, fontSize: CGFloat, color: CGColor) -> PlatformImage {
        let pad = padding * fontSize
        let size = CGSize(
            width: max(1, CGFloat(layout.width) * fontSize + 2 * pad),
            height: max(1, CGFloat(layout.height + layout.depth) * fontSize + 2 * pad)
        )
        #if canImport(UIKit)
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            draw(layout, in: renderer.cgContext, at: CGPoint(x: pad, y: pad), fontSize: fontSize, color: color)
        }
        #else
        return NSImage(size: size, flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            draw(layout, in: context, at: CGPoint(x: pad, y: pad), fontSize: fontSize, color: color)
            return true
        }
        #endif
    }

    /// A text attachment that shows `latex` at `fontSize` points to the em,
    /// with its baseline on the line's baseline. `nil` if the formula is
    /// invalid or the fonts are missing.
    public static func attachment(latex: String, display: Bool, fontSize: CGFloat, color: CGColor) -> SumiMathAttachment? {
        guard fontsAvailable, case .success(let layout) = cachedLayout(latex: latex, display: display) else {
            return nil
        }
        let image = self.image(layout, fontSize: fontSize, color: color)
        #if canImport(UIKit)
        image.accessibilityLabel = latex
        #else
        image.accessibilityDescription = latex
        #endif
        let bounds = CGRect(
            x: 0, y: -(CGFloat(layout.depth) + padding) * fontSize,
            width: image.size.width, height: image.size.height
        )
        return SumiMathAttachment(latex: latex, image: image, bounds: bounds)
    }
}

/// A formula in text: an image of it, with its baseline on the line's
/// baseline. A formula wider than the line is shrunk to fit.
public final class SumiMathAttachment: NSTextAttachment {
    /// The LaTeX source.
    public let latex: String
    /// The size and baseline offset at full size.
    public let naturalBounds: CGRect

    init(latex: String, image: PlatformImage, bounds: CGRect) {
        self.latex = latex
        naturalBounds = bounds
        super.init(data: nil, ofType: nil)
        self.image = image
        self.bounds = bounds
    }

    required init?(coder: NSCoder) {
        return nil
    }

    /// The bounds at full size, or scaled down to `width`.
    public func fittedBounds(width: CGFloat) -> CGRect {
        guard width > 0, naturalBounds.width > width else { return naturalBounds }
        let scale = width / naturalBounds.width
        return CGRect(
            x: 0, y: naturalBounds.minY * scale,
            width: naturalBounds.width * scale, height: naturalBounds.height * scale
        )
    }

    // TextKit 1.
    override public func attachmentBounds(
        for textContainer: NSTextContainer?, proposedLineFragment lineFrag: CGRect, glyphPosition position: CGPoint,
        characterIndex charIndex: Int
    ) -> CGRect {
        fittedBounds(width: lineFrag.width)
    }

    // TextKit 2.
    override public func attachmentBounds(
        for attributes: [NSAttributedString.Key: Any], location: NSTextLocation, textContainer: NSTextContainer?,
        proposedLineFragment: CGRect, position: CGPoint
    ) -> CGRect {
        fittedBounds(width: proposedLineFragment.width)
    }
}
