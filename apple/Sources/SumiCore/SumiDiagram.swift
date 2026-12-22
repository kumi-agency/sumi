import CoreGraphics
import CoreText
import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// A Mermaid diagram, laid out by the Rust core
/// (``diagramLayout(source:palette:)``) and ready to draw with Core Graphics
/// and Core Text. There is no WebView.
///
/// Immutable, and so safe to use from any thread.
public final class SumiDiagram: @unchecked Sendable {
    /// The Mermaid source.
    public let source: String
    public let layout: DiagramLayout
    /// The diagram's labels, in the order they are drawn. A label drawn with
    /// a `.backgroundColor` shows it behind the text, as a find match does.
    public let texts: [NSAttributedString]

    /// What to draw, with Core Graphics' types made once.
    private enum Shape {
        case path(CGPath, fill: CGColor?, stroke: (style: DiagramStroke, color: CGColor)?)
        /// The label at this index of `texts`.
        case text(Int)
    }

    private let shapes: [Shape]
    private let labels: [DiagramText]

    public init(source: String, layout: DiagramLayout) {
        self.source = source
        self.layout = layout
        var shapes: [Shape] = []
        var labels: [DiagramText] = []
        shapes.reserveCapacity(layout.items.count)
        for item in layout.items {
            switch item {
            case let .path(commands, fill, stroke):
                shapes.append(.path(
                    Self.path(commands), fill: fill.map(SumiMath.cgColor),
                    stroke: stroke.map { ($0, SumiMath.cgColor($0.color)) }
                ))
            case let .text(text):
                shapes.append(.text(labels.count))
                labels.append(text)
            }
        }
        self.shapes = shapes
        self.labels = labels
        texts = labels.map(Self.attributedText)
    }

    // MARK: Layouts

    private final class Entry {
        let result: Result<SumiDiagram, DiagramError>

        init(_ result: Result<SumiDiagram, DiagramError>) {
            self.result = result
        }
    }

    private static let cache: NSCache<NSString, Entry> = {
        let cache = NSCache<NSString, Entry>()
        cache.countLimit = 48
        return cache
    }()

    /// The diagram of `source` in the colors of `palette`, kept in a cache
    /// shared by every view. Fails when it cannot be laid out.
    public static func cached(source: String, palette: DiagramPalette) -> Result<SumiDiagram, DiagramError> {
        let colors = [palette.text, palette.secondaryText, palette.background, palette.accent, palette.line]
        let key = (colors.map { String($0, radix: 16) }.joined(separator: ",") + "\n" + source) as NSString
        if let entry = cache.object(forKey: key) { return entry.result }
        let result: Result<SumiDiagram, DiagramError>
        do {
            result = .success(SumiDiagram(source: source, layout: try diagramLayout(source: source, palette: palette)))
        } catch let error as DiagramError {
            result = .failure(error)
        } catch {
            result = .failure(DiagramError(message: "\(error)"))
        }
        cache.setObject(Entry(result), forKey: key)
        return result
    }

    /// The colors of diagrams in `theme`. The box behind them is that of
    /// code blocks. `resolveColor` turns the theme's colors into those of
    /// the current appearance.
    public static func palette(
        for theme: SumiTheme, resolveColor: (PlatformColor) -> CGColor = { $0.cgColor }
    ) -> DiagramPalette {
        func rgba(_ color: PlatformColor) -> UInt32 { Self.rgba(resolveColor(color)) }
        return DiagramPalette(
            text: rgba(theme.textColor), secondaryText: rgba(theme.secondaryTextColor),
            background: rgba(theme.codeBackgroundColor), accent: rgba(theme.linkColor), line: rgba(theme.ruleColor)
        )
    }

    /// The text of each label of the diagram `source`, in the order they are
    /// drawn, or `nil` when it cannot be laid out and shows as code. For
    /// searching documents; can be called from any thread.
    public static func labels(source: String) -> [String]? {
        // They do not depend on the colors.
        let palette = DiagramPalette(
            text: 0x0000_00FF, secondaryText: 0x5959_59FF, background: 0xFFFF_FFFF, accent: 0x0055_CCFF,
            line: 0xCCCC_CCFF
        )
        guard let layout = try? diagramLayout(source: source, palette: palette) else { return nil }
        return layout.items.compactMap { if case let .text(text) = $0 { return text.text } else { return nil } }
    }

    /// Whether `blocks` hold a diagram.
    public static func contains(_ blocks: [Block]) -> Bool {
        blocks.contains { $0.kind == .diagram }
    }

    /// `color` as `0xRRGGBBAA`.
    static func rgba(_ color: CGColor) -> UInt32 {
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let parts = color.converted(to: space, intent: .defaultIntent, options: nil)?.components, parts.count >= 4
        else { return 0x8080_80FF }
        var packed: UInt32 = 0
        for part in parts[0..<4] {
            packed = packed << 8 | UInt32((min(max(part, 0), 1) * 255).rounded())
        }
        return packed
    }

    // MARK: Size

    /// A diagram wider than its room shrinks to fit, but not below this;
    /// then it scrolls sideways.
    private static let smallestFit: CGFloat = 0.55

    /// How much to scale the diagram by in a text of `fontSize` points and
    /// in a space `width` points wide.
    public func scale(fontSize: CGFloat, width: CGFloat) -> CGFloat {
        let natural = max(fontSize, 1) / 16
        let full = CGFloat(layout.width) * natural
        guard full > width, width > 0 else { return natural }
        return natural * max(width / full, Self.smallestFit)
    }

    /// The size of the diagram at `scale`, in whole points.
    public func size(scale: CGFloat) -> CGSize {
        CGSize(width: max(1, ceil(CGFloat(layout.width) * scale)), height: max(1, ceil(CGFloat(layout.height) * scale)))
    }

    /// The color behind the diagram. Always opaque.
    public var backgroundColor: CGColor { SumiMath.cgColor(layout.background) }

    // MARK: Drawing

    /// Draws the diagram, without its background, with its top left corner
    /// at `origin`. The context's y axis must point down, as in a flipped
    /// view or an image renderer.
    ///
    /// - Parameter marked: labels to draw in place of those in ``texts`` at
    ///   the same indexes, such as ones with the matches of a find marked.
    public func draw(
        in context: CGContext, at origin: CGPoint = .zero, scale: CGFloat, marked: [Int: NSAttributedString] = [:]
    ) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: origin.x, y: origin.y)
        context.scaleBy(x: scale, y: scale)
        for shape in shapes {
            switch shape {
            case let .path(path, fill, stroke):
                if let fill {
                    context.setFillColor(fill)
                    context.addPath(path)
                    context.fillPath()
                }
                if let stroke {
                    let style = stroke.style
                    context.setStrokeColor(stroke.color)
                    context.setLineWidth(CGFloat(style.width))
                    context.setLineCap(style.round ? .round : .butt)
                    context.setLineJoin(style.round ? .round : .miter)
                    context.setMiterLimit(4)
                    let dash = style.dash.map { CGFloat($0) }
                    context.setLineDash(phase: 0, lengths: dash.reduce(0, +) > 0 ? dash : [])
                    context.addPath(path)
                    context.strokePath()
                }
            case let .text(index):
                draw(marked[index] ?? texts[index], as: labels[index], in: context)
            }
        }
    }

    /// Draws `text` alone where the label at `index` is drawn.
    public func drawText(_ text: NSAttributedString, at index: Int, in context: CGContext, scale: CGFloat) {
        guard labels.indices.contains(index) else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.scaleBy(x: scale, y: scale)
        draw(text, as: labels[index], in: context)
    }

    private func draw(_ text: NSAttributedString, as label: DiagramText, in context: CGContext) {
        guard text.length > 0 else { return }
        let line = Line(text, label: label)
        context.saveGState()
        defer { context.restoreGState() }
        context.concatenate(line.transform)
        text.enumerateAttribute(.backgroundColor, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard let color = value as? PlatformColor else { return }
            context.setFillColor(color.cgColor)
            context.fill(line.rect(of: range))
        }
        // Upright in the y-down context, whatever the text matrix.
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: line.start, y: 0)
        CTLineDraw(line.line, context)
    }

    /// The frame of `range` of the label at `index`, in the coordinates of
    /// ``draw(in:at:scale:marked:)`` with the origin at zero. `nil` when
    /// there is no such text.
    public func rect(of range: NSRange, inText index: Int, scale: CGFloat) -> CGRect? {
        guard texts.indices.contains(index), range.location >= 0, NSMaxRange(range) <= texts[index].length
        else { return nil }
        let line = Line(texts[index], label: labels[index])
        return line.rect(of: range).applying(line.transform).applying(CGAffineTransform(scaleX: scale, y: scale))
    }

    /// A measured label.
    private struct Line {
        let line: CTLine
        /// Where the text starts, left of or at the label's position.
        let start: CGFloat
        /// From the label's own coordinates, with its position at the
        /// origin, to the diagram's.
        let transform: CGAffineTransform
        private let size: CGFloat

        init(_ text: NSAttributedString, label: DiagramText) {
            line = CTLineCreateWithAttributedString(Line.coreText(text))
            let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            switch label.anchor {
            case .start: start = 0
            case .middle: start = -width / 2
            case .end: start = -width
            }
            var squeeze: CGFloat = 1
            if let room = label.maxWidth.map({ CGFloat($0) }), room > 0, width > room { squeeze = room / width }
            transform = CGAffineTransform(translationX: CGFloat(label.x), y: CGFloat(label.y))
                .rotated(by: CGFloat(label.angle) * .pi / 180)
                .scaledBy(x: squeeze, y: 1)
            size = CGFloat(label.size)
        }

        func rect(of range: NSRange) -> CGRect {
            let from = CGFloat(CTLineGetOffsetForStringIndex(line, range.location, nil))
            let to = CGFloat(CTLineGetOffsetForStringIndex(line, NSMaxRange(range), nil))
            return CGRect(x: start + min(from, to), y: -size, width: abs(to - from), height: size * 1.3)
        }

        /// `text` with its colors as Core Text reads them.
        private static func coreText(_ text: NSAttributedString) -> NSAttributedString {
            let result = NSMutableAttributedString(attributedString: text)
            let all = NSRange(location: 0, length: text.length)
            text.enumerateAttribute(.foregroundColor, in: all) { value, range, _ in
                guard let color = value as? PlatformColor else { return }
                let key = NSAttributedString.Key(kCTForegroundColorAttributeName as String)
                result.addAttribute(key, value: color.cgColor, range: range)
            }
            result.removeAttribute(.foregroundColor, range: all)
            return result
        }
    }

    private static func attributedText(_ label: DiagramText) -> NSAttributedString {
        let result = NSMutableAttributedString()
        #if canImport(UIKit)
        let color = UIColor(cgColor: SumiMath.cgColor(label.color))
        #else
        let color = NSColor(cgColor: SumiMath.cgColor(label.color)) ?? .gray
        #endif
        for run in label.runs {
            var attributes: [NSAttributedString.Key: Any] = [
                .font: PlatformFont.systemFont(ofSize: CGFloat(label.size))
                    .sumiAdding(bold: run.bold, italic: run.italic),
                .foregroundColor: color,
            ]
            if run.underline { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            result.append(NSAttributedString(string: run.text, attributes: attributes))
        }
        return result
    }

    private static func path(_ commands: [MathPathCommand]) -> CGPath {
        func p(_ x: Float, _ y: Float) -> CGPoint { CGPoint(x: CGFloat(x), y: CGFloat(y)) }
        let path = CGMutablePath()
        for command in commands {
            // Core Graphics needs a current point for everything but a move.
            if case .moveTo = command {} else if path.isEmpty { path.move(to: .zero) }
            switch command {
            case let .moveTo(x, y): path.move(to: p(x, y))
            case let .lineTo(x, y): path.addLine(to: p(x, y))
            case let .cubicTo(x1, y1, x2, y2, x, y):
                path.addCurve(to: p(x, y), control1: p(x1, y1), control2: p(x2, y2))
            case let .quadTo(x1, y1, x, y): path.addQuadCurve(to: p(x, y), control: p(x1, y1))
            case .close: path.closeSubpath()
            }
        }
        return path
    }

    // MARK: Images

    /// An image of the diagram on its background, with `padding` points
    /// around it, for places that show images but not views.
    public func image(scale: CGFloat, padding: CGFloat = 0) -> PlatformImage {
        let content = size(scale: scale)
        let full = CGSize(width: content.width + 2 * padding, height: content.height + 2 * padding)
        func render(_ context: CGContext) {
            context.setFillColor(backgroundColor)
            context.fill(CGRect(origin: .zero, size: full))
            draw(in: context, at: CGPoint(x: padding, y: padding), scale: scale)
        }
        #if canImport(UIKit)
        let image = UIGraphicsImageRenderer(size: full).image { render($0.cgContext) }
        image.accessibilityLabel = layout.label
        #else
        let image = NSImage(size: full, flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            render(context)
            return true
        }
        image.accessibilityDescription = layout.label
        #endif
        return image
    }
}
