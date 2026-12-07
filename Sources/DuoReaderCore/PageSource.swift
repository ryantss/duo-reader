import Foundation

public struct PageIndex: Equatable, Sendable, Hashable {
    public let value: Int

    public init?(_ value: Int) {
        guard value >= 0 else { return nil }
        self.value = value
    }
}

public struct PixelSize: Equatable, Sendable, Hashable {
    public let width: Int
    public let height: Int

    public init?(width: Int, height: Int) {
        guard width > 0, height > 0 else { return nil }
        self.width = width
        self.height = height
    }
}

public enum PageRole: String, Sendable, Hashable {
    case cover
    case page
    case wide
}

public struct PageInfo: Equatable, Sendable, Hashable {
    public let index: PageIndex
    public let pixelSize: PixelSize
    public let role: PageRole

    public init(index: PageIndex, pixelSize: PixelSize, role: PageRole) {
        self.index = index
        self.pixelSize = pixelSize
        self.role = role
    }
}

public enum PageSourceError: Error, Equatable, Sendable {
    case outOfRange(index: Int, pageCount: Int)
}

/// Image pages for a comic, a fixed-layout book, or a PDF read as pages.
/// Decoded images stay on the platform side. This package only describes pages.
public protocol PageSource: Sendable {
    var pageCount: Int { get }
    func pageInfo(at index: Int) async throws -> PageInfo
}
