import SumiCore
import SwiftUI

#if canImport(UIKit)
import SumiUIKit
import UIKit

typealias PlatformDocumentView = SumiUIKit.SumiDocumentView
#elseif canImport(AppKit)
import AppKit
import SumiAppKit

typealias PlatformDocumentView = SumiAppKit.SumiDocumentView
#endif

/// A SwiftUI view that renders Markdown with the native Sumi view of the
/// platform: `UICollectionView` on iOS, `NSTableView` on macOS.
///
/// For streaming text, keep a ``SumiStream`` and pass its blocks:
///
/// ```swift
/// @StateObject var stream = SumiStream()
///
/// var body: some View {
///     SumiView(blocks: stream.blocks)
/// }
/// ```
public struct SumiView {
    let blocks: [Block]
    let theme: SumiTheme
    let onLinkTap: ((URL) -> Void)?
    let onCodeCopy: ((String, String?) -> Void)?
    let onTaskToggle: ((UInt64, Int, Bool) -> Void)?
    let onImageTap: ((URL, String) -> Void)?
    let imageLoader: SumiImageLoader?

    /// Shows already parsed blocks, for example from ``SumiStream``.
    ///
    /// - Parameters:
    ///   - onTaskToggle: called with a task list item's block id, its
    ///     position in its list and the new checked state. Boxes can be
    ///     tapped only when it is set; update the Markdown, for example with
    ///     `setTaskChecked`, to change the box.
    ///   - onImageTap: called with the URL and alternative text of an image
    ///     on a row of its own.
    ///   - imageLoader: loads images; without it images show as their
    ///     alternative text. A new loader is only picked up when the view is
    ///     created, so keep the same one.
    public init(
        blocks: [Block],
        theme: SumiTheme = .default,
        onLinkTap: ((URL) -> Void)? = nil,
        onCodeCopy: ((String, String?) -> Void)? = nil,
        onTaskToggle: ((UInt64, Int, Bool) -> Void)? = nil,
        onImageTap: ((URL, String) -> Void)? = nil,
        imageLoader: SumiImageLoader? = nil
    ) {
        self.blocks = blocks
        self.theme = theme
        self.onLinkTap = onLinkTap
        self.onCodeCopy = onCodeCopy
        self.onTaskToggle = onTaskToggle
        self.onImageTap = onImageTap
        self.imageLoader = imageLoader
    }

    /// Parses and shows `markdown`. The text is parsed each time the view is
    /// updated; for long or streaming text, parse once or use ``SumiStream``.
    public init(
        markdown: String,
        theme: SumiTheme = .default,
        onLinkTap: ((URL) -> Void)? = nil,
        onCodeCopy: ((String, String?) -> Void)? = nil,
        onTaskToggle: ((UInt64, Int, Bool) -> Void)? = nil,
        onImageTap: ((URL, String) -> Void)? = nil,
        imageLoader: SumiImageLoader? = nil
    ) {
        self.init(
            blocks: parse(markdown: markdown, options: nil).blocks,
            theme: theme,
            onLinkTap: onLinkTap,
            onCodeCopy: onCodeCopy,
            onTaskToggle: onTaskToggle,
            onImageTap: onImageTap,
            imageLoader: imageLoader
        )
    }

    fileprivate func update(_ view: PlatformDocumentView) {
        view.onLinkTap = onLinkTap
        view.onCodeCopy = onCodeCopy
        view.onTaskToggle = onTaskToggle
        view.onImageTap = onImageTap
        view.theme = theme
        if view.blocks != blocks {
            view.setBlocks(blocks)
        }
    }
}

#if canImport(UIKit)
extension SumiView: UIViewRepresentable {
    public func makeUIView(context: Context) -> SumiUIKit.SumiDocumentView {
        let view = SumiUIKit.SumiDocumentView(theme: theme)
        view.imageLoader = imageLoader
        update(view)
        return view
    }

    public func updateUIView(_ view: SumiUIKit.SumiDocumentView, context: Context) {
        update(view)
    }
}
#else
extension SumiView: NSViewRepresentable {
    public func makeNSView(context: Context) -> SumiAppKit.SumiDocumentView {
        let view = SumiAppKit.SumiDocumentView(theme: theme)
        view.imageLoader = imageLoader
        update(view)
        return view
    }

    public func updateNSView(_ view: SumiAppKit.SumiDocumentView, context: Context) {
        update(view)
    }
}
#endif
