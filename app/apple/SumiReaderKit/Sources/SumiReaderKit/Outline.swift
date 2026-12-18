import Foundation

/// Follows which section of a document is being read.
public enum Outline {
    /// The heading whose section contains row `top`: the last of
    /// `headingPositions` (positions of the headings in document order,
    /// ascending) at or before `top`. `nil` before the first heading.
    public static func currentHeading(headingPositions: [Int], top: Int) -> Int? {
        var low = 0
        var high = headingPositions.count
        while low < high {
            let mid = (low + high) / 2
            if headingPositions[mid] <= top { low = mid + 1 } else { high = mid }
        }
        return low == 0 ? nil : low - 1
    }
}
