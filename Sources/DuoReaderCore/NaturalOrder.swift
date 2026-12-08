import Foundation

/// Case-insensitive numeric order used for titles and for comic page names.
public enum NaturalOrder {
    public static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        lhs.compare(
            rhs,
            options: [.caseInsensitive, .numeric],
            locale: Locale(identifier: "en_US_POSIX")
        )
    }

    /// Stable when the strings compare equal: the earlier input index stays first.
    public static func comesBefore(lhs: String, lhsIndex: Int, rhs: String, rhsIndex: Int) -> Bool {
        let order = compare(lhs, rhs)
        if order == .orderedSame {
            return lhsIndex < rhsIndex
        }
        return order == .orderedAscending
    }
}
