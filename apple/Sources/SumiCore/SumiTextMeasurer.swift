import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Measures attributed strings with TextKit 2, matching what read-only
/// TextKit 2 text views with no insets and no line fragment padding draw.
///
/// Not thread safe: use it from one thread, normally the main thread.
public final class SumiTextMeasurer {
    /// A measurer for use on the main thread.
    public static let main = SumiTextMeasurer()

    private let storage = NSTextContentStorage()
    private let layoutManager = NSTextLayoutManager()
    private let container = NSTextContainer(size: .zero)

    public init() {
        container.lineFragmentPadding = 0
        layoutManager.textContainer = container
        storage.addTextLayoutManager(layoutManager)
    }

    /// The size of `text` wrapped at `width`, or on one line per paragraph
    /// if `width` is nil.
    public func size(of text: NSAttributedString, width: CGFloat?) -> CGSize {
        guard text.length > 0 else { return .zero }
        container.size = CGSize(width: width ?? 1_000_000, height: 0)
        storage.attributedString = text
        layoutManager.ensureLayout(for: layoutManager.documentRange)
        let bounds = layoutManager.usageBoundsForTextContainer
        return CGSize(width: ceil(bounds.maxX), height: ceil(bounds.height))
    }
}
