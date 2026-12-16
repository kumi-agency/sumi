import Foundation

/// The demo text, shared with the Android demo (demo/content).
enum DemoContent {
    /// A chat-style reply with mixed scripts, emoji, code, lists and a table.
    static let reply: String = {
        // The content folder is copied into the app as a folder reference.
        guard let url = Bundle.main.url(forResource: "stream", withExtension: "md", subdirectory: "content")
            ?? Bundle.main.url(forResource: "stream", withExtension: "md"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else { return "Missing demo content." }
        return text
    }()

    /// A long document: the reply repeated under numbered headings, over
    /// 10,000 lines by default.
    static func longDocument(sections: Int = 200) -> String {
        (1...sections).map { "# Section \($0)\n\n\(reply)" }.joined(separator: "\n\n")
    }

    /// Splits text into tokens of about four characters, the size of a
    /// typical language model token. Grapheme clusters are never split.
    static func tokens(_ text: String, size: Int = 4) -> [String] {
        var tokens: [String] = []
        var current = ""
        for character in text {
            current.append(character)
            if current.count == size || character == "\n" {
                tokens.append(current)
                current = ""
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }
}
