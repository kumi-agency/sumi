@_exported import SumiFFI

#if canImport(UIKit)
import UIKit

/// The platform font type: `UIFont` on iOS, `NSFont` on macOS.
public typealias PlatformFont = UIFont
/// The platform color type: `UIColor` on iOS, `NSColor` on macOS.
public typealias PlatformColor = UIColor
#elseif canImport(AppKit)
import AppKit

/// The platform font type: `UIFont` on iOS, `NSFont` on macOS.
public typealias PlatformFont = NSFont
/// The platform color type: `UIColor` on iOS, `NSColor` on macOS.
public typealias PlatformColor = NSColor
#endif

extension PlatformFont {
    /// The same font with bold and/or italic added, or the font itself if
    /// the face has no such variant.
    func sumiAdding(bold: Bool, italic: Bool) -> PlatformFont {
        if !bold && !italic { return self }
        #if canImport(UIKit)
        var traits = fontDescriptor.symbolicTraits
        if bold { traits.insert(.traitBold) }
        if italic { traits.insert(.traitItalic) }
        guard let descriptor = fontDescriptor.withSymbolicTraits(traits) else { return self }
        return UIFont(descriptor: descriptor, size: pointSize)
        #else
        var traits = fontDescriptor.symbolicTraits
        if bold { traits.insert(.bold) }
        if italic { traits.insert(.italic) }
        let descriptor = fontDescriptor.withSymbolicTraits(traits)
        return NSFont(descriptor: descriptor, size: pointSize) ?? self
        #endif
    }

    /// The same face at another size.
    func sumiResized(_ size: CGFloat) -> PlatformFont {
        #if canImport(UIKit)
        return UIFont(descriptor: fontDescriptor, size: size)
        #else
        return NSFont(descriptor: fontDescriptor, size: size) ?? self
        #endif
    }

    /// Whether the font is bold.
    public var sumiIsBold: Bool {
        #if canImport(UIKit)
        return fontDescriptor.symbolicTraits.contains(.traitBold)
        #else
        return fontDescriptor.symbolicTraits.contains(.bold)
        #endif
    }

    /// Whether the font is italic.
    public var sumiIsItalic: Bool {
        #if canImport(UIKit)
        return fontDescriptor.symbolicTraits.contains(.traitItalic)
        #else
        return fontDescriptor.symbolicTraits.contains(.italic)
        #endif
    }

    /// Whether the font is monospaced.
    public var sumiIsMonospaced: Bool {
        #if canImport(UIKit)
        return fontDescriptor.symbolicTraits.contains(.traitMonoSpace)
        #else
        return fontDescriptor.symbolicTraits.contains(.monoSpace)
        #endif
    }
}
