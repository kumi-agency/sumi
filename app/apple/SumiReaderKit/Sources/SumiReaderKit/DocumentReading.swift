import Foundation

/// Reads the text of a file to show it.
public enum DocumentReading {
    /// The largest file the reader opens, as on Android: 16 MB.
    public static let maximumSize = 16 * 1024 * 1024

    public enum Failure: LocalizedError, Equatable {
        /// The file is larger than ``maximumSize``.
        case tooLarge(bytes: Int)
        /// The file is a folder, or not a regular file.
        case notAFile

        public var errorDescription: String? {
            switch self {
            case .tooLarge(let bytes):
                let size = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
                let limit = ByteCountFormatter.string(fromByteCount: Int64(DocumentReading.maximumSize), countStyle: .file)
                return "The file is \(size). SumiApp opens files up to \(limit)."
            case .notAFile:
                return "This is not a file SumiApp can read."
            }
        }
    }

    /// Reads and decodes `url`, through a file coordinator, so that a file
    /// in iCloud Drive or another file provider is downloaded first and a
    /// file being saved is read whole. Call it off the main thread.
    ///
    /// - Parameter limit: the largest size read, in bytes.
    public static func read(_ url: URL, limit: Int = maximumSize) throws -> String {
        var coordinatorError: NSError?
        var result: Result<String, Error> = .failure(CocoaError(.fileReadUnknown))
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordinatorError) { url in
            result = Result { try readNow(url, limit: limit) }
        }
        if let coordinatorError { throw coordinatorError }
        return try result.get()
    }

    private static func readNow(_ url: URL, limit: Int) throws -> String {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true else { throw Failure.notAFile }
        if let size = values.fileSize, size > limit { throw Failure.tooLarge(bytes: size) }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count <= limit else { throw Failure.tooLarge(bytes: data.count) }
        return TextDecoding.string(from: data)
    }
}
