import Foundation

/// A fraction of a book from 0 (start) through 1 (finished). This is the plan's percent.
public struct ReadingFraction: Equatable, Sendable, Hashable {
    public let value: Double

    public init?(_ value: Double) {
        guard value.isFinite, value >= 0, value <= 1 else { return nil }
        self.value = value == 0 ? 0 : value
    }
}

public struct TextPosition: Equatable, Sendable, Hashable {
    public let href: String
    public let progression: ReadingFraction

    public init?(href: String, progression: ReadingFraction) {
        let trimmed = href.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        self.href = trimmed
        self.progression = progression
    }
}

public enum Locator: Equatable, Sendable, Hashable {
    case page(PageIndex)
    case text(TextPosition)

    var isStart: Bool {
        switch self {
        case .page(let index):
            return index.value == 0
        case .text(let position):
            return position.progression.value == 0
        }
    }
}

public enum ReadingStatus: String, Sendable, Hashable {
    case unread
    case reading
    case finished
}

public enum ReadingProgressError: Error, Equatable, Sendable {
    case unreadHasProgress
    case readingMarkedComplete
    case finishedWhileIncomplete
}

public struct ReadingProgress: Equatable, Sendable, Hashable {
    public let bookID: UUID
    public let locator: Locator
    public let fraction: ReadingFraction
    public let status: ReadingStatus
    public let updatedAt: Date

    public init(
        bookID: UUID,
        locator: Locator,
        fraction: ReadingFraction,
        status: ReadingStatus,
        updatedAt: Date
    ) throws {
        switch status {
        case .unread:
            guard fraction.value == 0, locator.isStart else {
                throw ReadingProgressError.unreadHasProgress
            }
        case .reading:
            guard fraction.value < 1 else {
                throw ReadingProgressError.readingMarkedComplete
            }
        case .finished:
            guard fraction.value == 1 else {
                throw ReadingProgressError.finishedWhileIncomplete
            }
        }
        self.bookID = bookID
        self.locator = locator
        self.fraction = fraction
        self.status = status
        self.updatedAt = updatedAt
    }
}
