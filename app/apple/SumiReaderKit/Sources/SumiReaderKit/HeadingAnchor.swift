import Foundation

/// GitHub-style anchors for headings, so that links such as
/// `#getting-started` find their heading.
public enum HeadingAnchor {
    /// The anchor of a heading: its text in lower case, with spaces turned
    /// into hyphens and everything but letters, marks, digits, `-` and `_`
    /// left out.
    public static func slug(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        for scalar in text.lowercased().unicodeScalars {
            if scalar == " " {
                result.append("-")
            } else if scalar == "-" || scalar == "_" || CharacterSet.alphanumerics.contains(scalar) {
                result.append(scalar)
            }
        }
        return String(result)
    }

    /// The anchors of headings in document order. A repeated anchor gets
    /// `-1`, `-2` and so on, as on GitHub.
    public static func anchors(for titles: [String]) -> [String] {
        var seen: [String: Int] = [:]
        return titles.map { title in
            let base = slug(title)
            let count = seen[base, default: 0]
            seen[base] = count + 1
            return count == 0 ? base : "\(base)-\(count)"
        }
    }

    /// The position in `titles` of the heading that `fragment` (as written
    /// in a link, possibly percent encoded) points to.
    public static func index(of fragment: String, in titles: [String]) -> Int? {
        let wanted = (fragment.removingPercentEncoding ?? fragment).lowercased()
        let anchors = anchors(for: titles)
        return anchors.firstIndex(of: wanted) ?? anchors.firstIndex(of: slug(wanted))
    }
}
