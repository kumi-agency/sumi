import CoreGraphics
import Foundation
import SumiCore
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import XCTest

final class SumiMathTests: XCTestCase {
    private let theme = SumiTheme.default
    private let options = ParseOptions(softBreak: .space, math: true)

    func testTheFontsAreBundled() {
        XCTAssertTrue(SumiMath.fontsAvailable)
    }

    func testInlineFormulasBecomeAttachments() throws {
        let block = parse(markdown: "Area $\\pi r^2$ and $\\frac{1}{", options: options).blocks[0]
        let text = SumiAttributedText.make(block.text, font: theme.bodyFont, color: theme.textColor, theme: theme)
        // The first formula is one attachment character, on the baseline
        // with its depth below it.
        XCTAssertEqual((text.string as NSString).substring(to: 6), "Area \u{FFFC}")
        let attachment = try XCTUnwrap(text.attribute(.attachment, at: 5, effectiveRange: nil) as? SumiMathAttachment)
        XCTAssertEqual(attachment.latex, "\\pi r^2")
        XCTAssertEqual(text.attribute(.sumiMath, at: 5, effectiveRange: nil) as? String, "\\pi r^2")
        let size = theme.bodyFont.pointSize * theme.mathScale
        XCTAssertGreaterThan(attachment.bounds.width, size)
        XCTAssertLessThan(attachment.bounds.minY, 0)
        XCTAssertGreaterThan(attachment.bounds.maxY, size * 0.5)
        XCTAssertNotNil(attachment.image)
        // The dollar sign without a closing one stays text.
        XCTAssertTrue(text.string.hasSuffix(" and $\\frac{1}{"))
    }

    func testInvalidFormulasShowTheirSource() throws {
        let block = parse(markdown: "x $\\frac{a}$ y", options: options).blocks[0]
        XCTAssertEqual(block.text.raw, "x \u{FFFC} y")
        let text = SumiAttributedText.make(block.text, font: theme.bodyFont, color: theme.textColor, theme: theme)
        XCTAssertEqual(text.string, "x $\\frac{a}$ y")
        XCTAssertNil(text.attribute(.attachment, at: 2, effectiveRange: nil))
        let font = try XCTUnwrap(text.attribute(.font, at: 3, effectiveRange: nil) as? PlatformFont)
        XCTAssertTrue(font.sumiIsMonospaced)
    }

    func testMathBlocksAreCenteredRowsThatFitTheWidth() throws {
        let markdown = "$$\n\\sum_{i=1}^{n} i = \\frac{n(n+1)}{2}\n$$\n"
        let blocks = parse(markdown: markdown, options: options).blocks
        XCTAssertEqual(blocks.map(\.kind), [.math])
        XCTAssertTrue(SumiMath.contains(blocks))
        XCTAssertFalse(SumiMath.contains(parse(markdown: "no $math$ here").blocks))

        let item = try XCTUnwrap(SumiRenderer(theme: theme).items(for: blocks).first)
        XCTAssertEqual(item.kind, .text)
        let attachment = try XCTUnwrap(item.text.attribute(.attachment, at: 0, effectiveRange: nil) as? SumiMathAttachment)
        let paragraph = try XCTUnwrap(item.text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
        XCTAssertEqual(paragraph.alignment, .center)
        // Display style: the sum's limits above and below make it tall.
        XCTAssertGreaterThan(attachment.bounds.height, theme.bodyFont.pointSize * 2)

        // Shrunk to fit a narrow line, keeping its proportions.
        let natural = attachment.naturalBounds
        let fitted = attachment.fittedBounds(width: natural.width / 2)
        XCTAssertEqual(fitted.width, natural.width / 2, accuracy: 0.01)
        XCTAssertEqual(fitted.height, natural.height / 2, accuracy: 0.01)
        XCTAssertEqual(attachment.fittedBounds(width: natural.width * 2), natural)

        // Measured like the views measure rows.
        let measured = SumiTextMeasurer().size(of: item.text, width: 1_000)
        XCTAssertGreaterThanOrEqual(measured.height, natural.height)
    }

    func testDrawingPutsInkInTheImage() throws {
        let layout = try mathLayout(latex: "\\sqrt{x^2+1} \\color{red}{y}", display: false)
        let image = SumiMath.image(layout, fontSize: 40, color: CGColor(gray: 0, alpha: 1))
        #if canImport(UIKit)
        let cgImage = try XCTUnwrap(image.cgImage)
        #else
        let cgImage = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        #endif
        // Count the pixels that are not transparent, and the red ones.
        let width = cgImage.width
        let height = cgImage.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        var inked = 0
        var red = 0
        // Upright glyphs have most of their ink above the baseline; the
        // first row in memory is the top of the image.
        var above = 0
        let pixelsPerPoint = CGFloat(height) / image.size.height
        let baseline = Int((CGFloat(layout.height) * 40 + 0.06 * 40) * pixelsPerPoint)
        for i in stride(from: 0, to: pixels.count, by: 4) where pixels[i + 3] > 128 {
            inked += 1
            if (i / 4) / width < baseline { above += 1 }
            if pixels[i] > 128 && pixels[i + 1] < 64 { red += 1 }
        }
        XCTAssertGreaterThan(above, inked / 2, "glyphs stand upright")
        XCTAssertGreaterThan(inked, width * height / 50)
        XCTAssertGreaterThan(red, 20, "the red y is drawn, upright and inside the image")
    }
}
