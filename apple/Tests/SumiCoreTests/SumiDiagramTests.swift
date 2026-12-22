import CoreGraphics
import Foundation
@testable import SumiCore
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import XCTest

final class SumiDiagramTests: XCTestCase {
    private let theme = SumiTheme.default
    private let options = ParseOptions(softBreak: .space, diagrams: true)
    private let light = DiagramPalette(
        text: 0x1C1B_1FFF, secondaryText: 0x5F63_68FF, background: 0xFFFF_FFFF, accent: 0x1A66_D2FF, line: 0xDDDD_DDFF)

    private func items(_ source: String) -> [SumiItem] {
        SumiRenderer(theme: theme).items(for: parse(markdown: "```mermaid\n\(source)\n```\n", options: options).blocks)
    }

    func testDiagramsAreRowsWithTheirSource() throws {
        let source = "flowchart LR\n  A[开始] --> B{Ready?}"
        let item = try XCTUnwrap(items(source).first)
        XCTAssertEqual(item.kind, .diagram)
        XCTAssertEqual(item.code, source)
        let diagram = try XCTUnwrap(item.diagram)
        XCTAssertEqual(diagram.source, source)
        XCTAssertTrue(diagram.texts.map(\.string).contains("开始"))
        XCTAssertEqual(SumiDiagram.labels(source: source), diagram.texts.map(\.string))
        XCTAssertTrue(SumiDiagram.contains([item.block]))
        XCTAssertFalse(SumiDiagram.contains(parse(markdown: "```mermaid\npie\n```\n").blocks))
    }

    func testADiagramWithAMistakeIsCode() throws {
        let item = try XCTUnwrap(items("nope").first)
        XCTAssertEqual(item.kind, .code(language: "mermaid"))
        XCTAssertNil(item.diagram)
        XCTAssertEqual(item.code, "nope")
        XCTAssertEqual(item.text.string, "nope")
        XCTAssertNil(SumiDiagram.labels(source: "nope"))
    }

    func testColorsComeFromTheTheme() {
        let red = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 0.5)
        XCTAssertEqual(SumiDiagram.rgba(red), 0xFF00_0080)
        XCTAssertEqual(SumiDiagram.rgba(CGColor(gray: 1, alpha: 1)), 0xFFFF_FFFF)
        let palette = SumiDiagram.palette(for: theme) { _ in red }
        XCTAssertEqual(palette.text, 0xFF00_0080)
        XCTAssertEqual(palette.line, 0xFF00_0080)
    }

    func testScalesToFitAndNoFurther() throws {
        let diagram = try SumiDiagram.cached(source: "flowchart LR\n A --> B --> C --> D", palette: light).get()
        let natural = diagram.scale(fontSize: 16, width: 10_000)
        XCTAssertEqual(natural, 1)
        XCTAssertEqual(diagram.scale(fontSize: 32, width: 10_000), 2)
        let width = CGFloat(diagram.layout.width)
        XCTAssertEqual(diagram.scale(fontSize: 16, width: width * 0.8), 0.8, accuracy: 0.001)
        XCTAssertEqual(diagram.scale(fontSize: 16, width: width * 0.1), 0.55, accuracy: 0.001)
    }

    func testDrawsShapesAndLabelsUpright() throws {
        // A red box, whose label "LLLL" has its ink at the lower left of
        // each letter.
        let diagram = try SumiDiagram.cached(source: "flowchart LR\n A[LLLL]\n style A fill:#ff0000", palette: light).get()
        let scale: CGFloat = 4
        let size = diagram.size(scale: scale)
        let width = Int(size.width), height = Int(size.height)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let index = try XCTUnwrap(diagram.texts.firstIndex { $0.string == "LLLL" })
        let label = try XCTUnwrap(diagram.rect(of: NSRange(location: 0, length: 4), inText: index, scale: scale))
        let marked = NSMutableAttributedString(attributedString: diagram.texts[index])
        marked.addAttribute(.backgroundColor, value: PlatformColor.blue, range: NSRange(location: 3, length: 1))
        try pixels.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            // The y axis down, as in the views.
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1, y: -1)
            diagram.draw(in: context, scale: scale, marked: [index: marked])
        }
        func color(_ x: Int, _ y: Int) -> (r: UInt8, g: UInt8, b: UInt8) {
            let i = (y * width + x) * 4
            return (pixels[i], pixels[i + 1], pixels[i + 2])
        }
        var red = 0, blue = 0, upper = 0, lower = 0
        for y in 0..<height {
            for x in 0..<width {
                let c = color(x, y)
                if c.r > 200, c.g < 60, c.b < 60 { red += 1 }
                if c.b > 200, c.r < 60, c.g < 60 { blue += 1 }
                // The baseline is at 1 of the label's 1.3 em.
                let middle = label.minY + label.height * 0.5
                if label.contains(CGPoint(x: x, y: y)), max(c.r, c.b) < 100 {
                    if CGFloat(y) < middle { upper += 1 } else { lower += 1 }
                }
            }
        }
        XCTAssertGreaterThan(red, 1_000)
        XCTAssertGreaterThan(blue, 100, "the marked letter's background")
        XCTAssertGreaterThan(lower, 0)
        XCTAssertGreaterThan(lower, upper, "the foot of an L is at the bottom")
        XCTAssertLessThan(label.maxX, size.width)
    }

    func testRectsOfLabelsFollowTheirText() throws {
        let diagram = try SumiDiagram.cached(source: "flowchart LR\n A[one two] --> B[three]", palette: light).get()
        let index = try XCTUnwrap(diagram.texts.firstIndex { $0.string == "one two" })
        let one = try XCTUnwrap(diagram.rect(of: NSRange(location: 0, length: 3), inText: index, scale: 1))
        let two = try XCTUnwrap(diagram.rect(of: NSRange(location: 4, length: 3), inText: index, scale: 1))
        XCTAssertLessThan(one.maxX, two.minX)
        XCTAssertNil(diagram.rect(of: NSRange(location: 5, length: 9), inText: index, scale: 1))
        XCTAssertNil(diagram.rect(of: NSRange(location: 0, length: 1), inText: 99, scale: 1))
    }

    func testImages() throws {
        let diagram = try SumiDiagram.cached(source: "pie\n \"a\" : 1\n \"b\" : 2", palette: light).get()
        let image = diagram.image(scale: 1, padding: 10)
        XCTAssertEqual(image.size.width, diagram.size(scale: 1).width + 20)
    }

    func testStreamingShowsCodeUntilTheFenceCloses() throws {
        let renderer = SumiRenderer(theme: theme)
        let parser = StreamParser(options: options)
        _ = try parser.pushDelta(chunk: "```mermaid\nflowchart LR\n A --> B\n")
        XCTAssertEqual(renderer.items(for: parser.document().blocks).first?.kind, .code(language: "mermaid"))
        _ = try parser.pushDelta(chunk: "```\n")
        XCTAssertEqual(renderer.items(for: parser.document().blocks).first?.kind, .diagram)
    }
}
