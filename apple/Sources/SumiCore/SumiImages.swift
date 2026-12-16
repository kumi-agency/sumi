import Foundation
#if canImport(UIKit)
import UIKit

/// The platform image type: `UIImage` on iOS, `NSImage` on macOS.
public typealias PlatformImage = UIImage
#elseif canImport(AppKit)
import AppKit

/// The platform image type: `UIImage` on iOS, `NSImage` on macOS.
public typealias PlatformImage = NSImage
#endif

/// Loads the image at a URL for a document, for example with Kingfisher,
/// SDWebImage or `URLSession`. Return `nil` if the image cannot be loaded.
///
/// Sumi does no downloading or caching of its own; the loader is called at
/// most once per URL and view, and its results are kept for the view's
/// lifetime.
public typealias SumiImageLoader = (URL) async -> PlatformImage?

/// An image shown on a row of its own: a paragraph that holds nothing but
/// one image, possibly wrapped in a link.
public struct SumiImage: Equatable {
    /// The image source, as written in the Markdown.
    public let url: String
    /// The alternative text.
    public let alt: String
    /// The image title (empty when absent).
    public let title: String
    /// The target of a link around the image, if any.
    public let link: String?

    public init(url: String, alt: String, title: String, link: String?) {
        self.url = url
        self.alt = alt
        self.title = title
        self.link = link
    }

    /// The block image of `block`, if the block is a paragraph that holds
    /// one image and nothing else.
    public static func block(_ block: Block) -> SumiImage? {
        guard case .paragraph = block.kind else { return nil }
        let length = block.text.utf16Len
        var image: SumiImage?
        var link: String?
        for span in block.text.spans {
            guard span.utf16Start == 0, span.utf16End == length else { return nil }
            switch span.style {
            case .image(let url, let title):
                guard image == nil else { return nil }
                image = SumiImage(url: url, alt: block.text.raw, title: title, link: nil)
            case .link(let url, _):
                link = url
            case .strong, .emphasis:
                continue
            default:
                return nil
            }
        }
        guard let image else { return nil }
        return SumiImage(url: image.url, alt: image.alt, title: image.title, link: link)
    }
}

extension StyledText {
    /// Length of `raw` in UTF-16 code units.
    var utf16Len: UInt32 { UInt32((raw as NSString).length) }
}

/// The images loaded for one document view.
///
/// Calls the loader once per URL and keeps the results. Use it from the
/// main thread.
public final class SumiImageStore {
    /// The loader. Changing it forgets every loaded image.
    public var loader: SumiImageLoader? {
        didSet {
            tasks.values.forEach { $0.cancel() }
            tasks.removeAll()
            images.removeAll()
            failed.removeAll()
        }
    }

    /// Called on the main thread when an image has loaded.
    public var onLoad: ((String) -> Void)?

    private var images: [String: PlatformImage] = [:]
    private var failed = Set<String>()
    private var tasks: [String: Task<Void, Never>] = [:]

    public init(loader: SumiImageLoader? = nil) {
        self.loader = loader
    }

    deinit {
        tasks.values.forEach { $0.cancel() }
    }

    /// Whether images are shown at all: `true` once a loader is set.
    public var isEnabled: Bool { loader != nil }

    /// The image for `url` if it has loaded. Otherwise starts loading it and
    /// returns `nil`; ``onLoad`` is called when it arrives.
    public func image(for url: String) -> PlatformImage? {
        if let image = images[url] { return image }
        guard let loader, tasks[url] == nil, !failed.contains(url), let target = URL(string: url) else {
            return nil
        }
        tasks[url] = Task { @MainActor [weak self] in
            let image = await loader(target)
            guard let self, !Task.isCancelled else { return }
            self.tasks[url] = nil
            if let image {
                self.images[url] = image
                self.onLoad?(url)
            } else {
                self.failed.insert(url)
            }
        }
        return nil
    }

    /// The image for `url` if it has loaded, without starting a load.
    public func loadedImage(for url: String) -> PlatformImage? {
        images[url]
    }
}

extension NSAttributedString.Key {
    /// Set on the alternative text of inline images, with the image URL as
    /// the value.
    public static let sumiImage = NSAttributedString.Key("SumiImage")
}
