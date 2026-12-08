import Foundation

/// Indexes whose pixels may be decoded together: the visible page and its neighbours.
public enum PageWindow {
    public static let neighbourRadius = 1

    public static func indexes(current: Int, pageCount: Int, radius: Int = neighbourRadius) -> [Int] {
        guard pageCount > 0, radius >= 0, (0..<pageCount).contains(current) else { return [] }
        let start = max(0, current - radius)
        let end = min(pageCount - 1, current + radius)
        return Array(start...end)
    }
}

/// Keeps values for the current window and loads a page only when it enters that window.
public struct NeighbourCache<Value> {
    public private(set) var stored: [Int: Value] = [:]

    public init() {}

    /// Indexes in the window that are not stored yet. Entries outside the window are dropped.
    public mutating func indexesToLoad(
        current: Int,
        pageCount: Int,
        radius: Int = PageWindow.neighbourRadius
    ) -> [Int] {
        let keep = PageWindow.indexes(current: current, pageCount: pageCount, radius: radius)
        let keepSet = Set(keep)
        stored = stored.filter { keepSet.contains($0.key) }
        return keep.filter { stored[$0] == nil }
    }

    /// Stores loaded pages and drops anything outside the window.
    @discardableResult
    public mutating func store(
        _ values: [Int: Value],
        current: Int,
        pageCount: Int,
        radius: Int = PageWindow.neighbourRadius
    ) -> Value? {
        let keep = PageWindow.indexes(current: current, pageCount: pageCount, radius: radius)
        let keepSet = Set(keep)
        stored = stored.filter { keepSet.contains($0.key) }
        for (index, value) in values where keepSet.contains(index) {
            stored[index] = value
        }
        return stored[current]
    }

    @discardableResult
    public mutating func prepare(
        current: Int,
        pageCount: Int,
        radius: Int = PageWindow.neighbourRadius,
        load: (Int) throws -> Value
    ) rethrows -> Value? {
        let keep = PageWindow.indexes(current: current, pageCount: pageCount, radius: radius)
        let keepSet = Set(keep)
        stored = stored.filter { keepSet.contains($0.key) }
        for index in keep where stored[index] == nil {
            stored[index] = try load(index)
        }
        return stored[current]
    }
}
