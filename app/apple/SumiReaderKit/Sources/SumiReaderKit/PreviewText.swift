import Foundation

/// The Markdown that a quick preview shows: all of a small file, or the
/// start of a large one.
///
/// A Quick Look extension runs with little memory and must answer fast, so
/// it reads at most ``defaultByteLimit`` bytes. A large file is cut where a
/// paragraph ends, an open code block is closed, and a line at the end says
/// that the preview shows only the start of the file.
public struct PreviewText: Equatable {
    /// How much of a file a preview reads: enough for long documents, small
    /// enough to parse and lay out in a fraction of a second.
    public static let defaultByteLimit = 512 * 1024

    /// The Markdown to show.
    public var markdown: String
    /// Whether the file is longer than what ``markdown`` shows.
    public var isTruncated: Bool

    public init(markdown: String, isTruncated: Bool) {
        self.markdown = markdown
        self.isTruncated = isTruncated
    }

    /// Reads the start of the file at `url`, never more than `byteLimit`
    /// bytes and one more to tell whether the file is longer.
    public static func read(from url: URL, byteLimit: Int = defaultByteLimit) throws -> PreviewText {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: byteLimit + 1) ?? Data()
        let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
        return make(from: data, byteLimit: byteLimit, fileSize: size)
    }

    /// Builds the preview from the first bytes of a file.
    ///
    /// - Parameters:
    ///   - data: the start of the file; when it is longer than `byteLimit`,
    ///     the file is taken to be longer too.
    ///   - fileSize: the size of the whole file, for the line at the end.
    public static func make(from data: Data, byteLimit: Int = defaultByteLimit, fileSize: Int? = nil) -> PreviewText {
        guard data.count > byteLimit else {
            return PreviewText(markdown: TextDecoding.string(from: data), isTruncated: false)
        }
        let prefix = wholeCharacters(Data(data.prefix(byteLimit)))
        var markdown = cut(TextDecoding.string(from: prefix))
        if !markdown.isEmpty, !markdown.hasSuffix("\n") { markdown += "\n" }
        markdown += "\n---\n\n" + notice(shown: byteLimit, fileSize: fileSize) + "\n"
        return PreviewText(markdown: markdown, isTruncated: true)
    }

    /// The line at the end of a cut preview.
    static func notice(shown: Int, fileSize: Int?) -> String {
        let shownText = ByteCountFormatter.string(fromByteCount: Int64(shown), countStyle: .file)
        if let fileSize, fileSize > shown {
            let sizeText = ByteCountFormatter.string(fromByteCount: Int64(fileSize), countStyle: .file)
            return "*This preview shows the first \(shownText) of \(sizeText). Open the file in SumiApp to read all of it.*"
        }
        return "*This preview shows the first \(shownText) of the file. Open it in SumiApp to read all of it.*"
    }

    // MARK: - Cutting

    /// Drops the bytes at the end of `data` that start a character without
    /// finishing it: half of a UTF-16 code unit or surrogate pair, or the
    /// first bytes of a UTF-8 sequence.
    static func wholeCharacters(_ data: Data) -> Data {
        let bytes = [UInt8](data)
        if bytes.starts(with: [0xFF, 0xFE]) || bytes.starts(with: [0xFE, 0xFF]) {
            let little = bytes[0] == 0xFF
            var end = bytes.count - (bytes.count % 2)
            if end >= 4 {
                let unit = little
                    ? UInt16(bytes[end - 2]) | UInt16(bytes[end - 1]) << 8
                    : UInt16(bytes[end - 2]) << 8 | UInt16(bytes[end - 1])
                // A high surrogate whose low half was cut off.
                if (0xD800...0xDBFF).contains(unit) { end -= 2 }
            }
            return Data(bytes[..<end])
        }
        // UTF-8: look at the last few bytes for a lead byte whose sequence
        // runs past the end.
        var index = bytes.count - 1
        var continuation = 0
        while index >= 0, continuation < 3, bytes[index] & 0xC0 == 0x80 {
            continuation += 1
            index -= 1
        }
        guard index >= 0 else { return data }
        let lead = bytes[index]
        let length: Int
        switch lead {
        case 0xC0...0xDF: length = 2
        case 0xE0...0xEF: length = 3
        case 0xF0...0xF7: length = 4
        default: length = 1
        }
        if length > 1, continuation + 1 < length {
            return Data(bytes[..<index])
        }
        return data
    }

    /// Cuts `text`, the start of a longer document, where a block ends: drops
    /// the last line, which may be cut off, then goes back to the last blank
    /// line outside a code block if that keeps at least half of the text.
    /// A code block still open at the cut is closed.
    static func cut(_ text: String) -> String {
        guard let lastBreak = text.lastIndex(of: "\n") else { return text }
        let whole = text[...lastBreak]
        var lines = whole.split(separator: "\n", omittingEmptySubsequences: false)
        // `whole` ends with a line break, which leaves an empty last element.
        if lines.last?.isEmpty == true { lines.removeLast() }

        var open: Fence?
        var lastBoundary: Int?
        for (number, rawLine) in lines.enumerated() {
            let line = rawLine.hasSuffix("\r") ? rawLine.dropLast() : rawLine
            if let current = open {
                if Fence.closes(current, line) { open = nil }
            } else if let fence = Fence(opening: line) {
                open = fence
            } else if line.allSatisfy({ $0 == " " || $0 == "\t" }) {
                lastBoundary = number
            }
        }

        if let boundary = lastBoundary, boundary * 2 >= lines.count {
            return lines[..<boundary].joined(separator: "\n") + "\n"
        }
        var result = String(whole)
        if let fence = open {
            result += String(repeating: fence.character, count: fence.length) + "\n"
        }
        return result
    }

    /// A code fence: three or more backticks or tildes.
    struct Fence {
        var character: Character
        var length: Int

        /// The fence that `line` opens, if it opens one.
        init?(opening line: Substring) {
            let rest = line.drop(while: { $0 == " " })
            guard line.count - rest.count <= 3, let first = rest.first, first == "`" || first == "~" else { return nil }
            let length = rest.prefix(while: { $0 == first }).count
            guard length >= 3 else { return nil }
            // The info string of a backtick fence holds no backticks.
            if first == "`", rest.dropFirst(length).contains("`") { return nil }
            character = first
            self.length = length
        }

        /// Whether `line` closes `fence`: the same character, at least as
        /// many times, and nothing after it.
        static func closes(_ fence: Fence, _ line: Substring) -> Bool {
            let rest = line.drop(while: { $0 == " " })
            guard line.count - rest.count <= 3 else { return false }
            let length = rest.prefix(while: { $0 == fence.character }).count
            guard length >= fence.length else { return false }
            return rest.dropFirst(length).allSatisfy { $0 == " " || $0 == "\t" }
        }
    }
}
