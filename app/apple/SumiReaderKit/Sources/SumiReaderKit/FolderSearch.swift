import Foundation

/// The searchable text of one block of a file: a paragraph, heading, list
/// item, code block or table cell, as plain text.
public struct SearchPiece: Equatable, Sendable {
    /// The block it belongs to, to scroll to.
    public var blockId: UInt64
    public var text: String
    /// The heading of the section it is in, if any.
    public var heading: String?

    public init(blockId: UInt64, text: String, heading: String?) {
        self.blockId = blockId
        self.text = text
        self.heading = heading
    }
}

/// One place where the words were found.
public struct SearchHit: Equatable, Identifiable, Sendable {
    public var blockId: UInt64
    public var heading: String?
    /// A line of text around the match, cut at word boundaries.
    public var snippet: String
    /// Where the match is in ``snippet``, in UTF-16 code units.
    public var match: NSRange
    /// The hit's place among the file's hits.
    public var index: Int

    public var id: Int { index }

    public init(blockId: UInt64, heading: String?, snippet: String, match: NSRange, index: Int) {
        self.blockId = blockId
        self.heading = heading
        self.snippet = snippet
        self.match = match
        self.index = index
    }
}

/// The hits in one file.
public struct FileSearchResult: Equatable, Identifiable, Sendable {
    public var url: URL
    /// The file's path in the folder, such as `guide/intro.md`.
    public var path: String
    public var hits: [SearchHit]
    /// How many matches the file has; more than ``hits`` when they were cut.
    public var matchCount: Int

    public var id: URL { url }

    public init(url: URL, path: String, hits: [SearchHit], matchCount: Int) {
        self.url = url
        self.path = path
        self.hits = hits
        self.matchCount = matchCount
    }
}

/// Finds words in the text of a folder's files, as find in a document does:
/// ignoring case and accents, within one block or table cell at a time.
public enum FolderSearch {
    /// The hits listed for one file at most; the rest are counted.
    public static let hitsPerFile = 20
    /// The matches counted at most in all files together, so that a common
    /// word in a large folder stops early.
    public static let totalLimit = 2000
    /// The shortest query searched for, in characters.
    public static let minimumQueryLength = 2

    static let options: NSString.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]

    /// The query as searched: spaces at the ends trimmed. `nil` when it is
    /// too short to search.
    public static func normalized(_ query: String) -> String? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count >= minimumQueryLength ? trimmed : nil
    }

    /// Every match of `query` in `pieces`, in order: the hits to list (up to
    /// `hitLimit`) and the number of matches (up to `countLimit`).
    public static func search(
        _ query: String,
        in pieces: [SearchPiece],
        hitLimit: Int = hitsPerFile,
        countLimit: Int = totalLimit
    ) -> (hits: [SearchHit], count: Int) {
        guard let query = normalized(query) else { return ([], 0) }
        var hits: [SearchHit] = []
        var count = 0
        for piece in pieces {
            let text = piece.text as NSString
            var searchRange = NSRange(location: 0, length: text.length)
            while searchRange.length > 0, count < countLimit {
                let found = text.range(of: query, options: options, range: searchRange)
                guard found.location != NSNotFound, found.length > 0 else { break }
                if hits.count < hitLimit {
                    let (snippet, match) = snippet(of: text, around: found)
                    hits.append(SearchHit(blockId: piece.blockId, heading: piece.heading, snippet: snippet, match: match, index: hits.count))
                }
                count += 1
                let next = found.location + found.length
                searchRange = NSRange(location: next, length: text.length - next)
            }
            if count >= countLimit { break }
        }
        return (hits, count)
    }

    /// Up to `before` characters before the match and `after` after it, on
    /// one line, cut at spaces where there are some, with an ellipsis where
    /// text was cut. Returns the snippet and where the match is in it.
    public static func snippet(of text: NSString, around match: NSRange, before: Int = 40, after: Int = 80) -> (String, NSRange) {
        var start = max(0, match.location - before)
        var end = min(text.length, match.location + match.length + after)
        // Stay on the match's line.
        let lineBreaks = CharacterSet.newlines
        let head = text.rangeOfCharacter(from: lineBreaks, options: .backwards, range: NSRange(location: start, length: match.location - start))
        if head.location != NSNotFound { start = head.location + head.length }
        let tail = text.rangeOfCharacter(from: lineBreaks, range: NSRange(location: match.location + match.length, length: end - match.location - match.length))
        if tail.location != NSNotFound { end = tail.location }
        // Cut at a space, so that words stay whole.
        if start > 0, head.location == NSNotFound {
            let space = text.rangeOfCharacter(from: .whitespaces, range: NSRange(location: start, length: match.location - start))
            if space.location != NSNotFound { start = space.location + 1 }
        }
        if end < text.length, tail.location == NSNotFound {
            let afterMatch = match.location + match.length
            let space = text.rangeOfCharacter(from: .whitespaces, options: .backwards, range: NSRange(location: afterMatch, length: end - afterMatch))
            if space.location != NSNotFound { end = space.location }
        }
        // Do not cut a character made of two UTF-16 units in half.
        start = text.rangeOfComposedCharacterSequence(at: start).location
        if end < text.length { end = text.rangeOfComposedCharacterSequence(at: end).location }

        let leading = start > 0 && head.location == NSNotFound ? "…" : ""
        let trailing = end < text.length && tail.location == NSNotFound ? "…" : ""
        let body = text.substring(with: NSRange(location: start, length: end - start))
        let snippet = leading + body + trailing
        let location = (leading as NSString).length + match.location - start
        return (snippet, NSRange(location: location, length: match.length))
    }
}
