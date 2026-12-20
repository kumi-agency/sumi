import Foundation
import SumiCore
import SumiReaderKit
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

/// Loads the images of a document: files next to it and web images.
enum ImageLoading {
    /// - Parameter denied: called on the main thread when the image is a
    ///   file that the app may not read.
    static func image(
        at url: URL, documentURL: URL?, access: FolderAccess, denied: @escaping (URL) -> Void
    ) async -> PlatformImage? {
        guard let resolved = ResourceURL.resolve(url, documentURL: documentURL) else { return nil }
        if resolved.isFileURL {
            access.startAccess(covering: resolved)
            if let image = fileImage(at: resolved) { return image }
            if FileAccess.isDenied(resolved) {
                await MainActor.run { denied(resolved) }
            }
            return nil
        }
        if resolved.scheme?.lowercased() == "data" {
            return (try? Data(contentsOf: resolved)).flatMap(PlatformImage.init(data:))
        }
        guard let (data, response) = try? await URLSession.shared.data(from: resolved) else { return nil }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return nil }
        return PlatformImage(data: data)
    }

    private static func fileImage(at url: URL) -> PlatformImage? {
        #if canImport(AppKit)
        return NSImage(contentsOf: url)
        #else
        return UIImage(contentsOfFile: url.path)
        #endif
    }
}
