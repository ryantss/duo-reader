import Foundation

public enum LibraryError: Error, Equatable, Sendable {
    case duplicateBook(UUID)
}

/// Books this reader knows about, in insertion order.
public struct Library: Equatable, Sendable {
    public private(set) var books: [Book]

    public init() {
        self.books = []
    }

    public init(books: [Book]) throws {
        var seen = Set<UUID>()
        for book in books {
            guard seen.insert(book.id).inserted else {
                throw LibraryError.duplicateBook(book.id)
            }
        }
        self.books = books
    }

    public func book(id: UUID) -> Book? {
        books.first { $0.id == id }
    }

    public mutating func insert(_ book: Book) throws {
        guard self.book(id: book.id) == nil else {
            throw LibraryError.duplicateBook(book.id)
        }
        books.append(book)
    }

    @discardableResult
    public mutating func remove(id: UUID) -> Book? {
        guard let index = books.firstIndex(where: { $0.id == id }) else { return nil }
        return books.remove(at: index)
    }

    public enum Order: Sendable, Equatable {
        case title
        case series
        case recentlyRead
    }

    /// `progress` is used by `.recentlyRead`. Other orders ignore it.
    /// Books with no progress sort after books that have some, then by title.
    public func sorted(by order: Order, progress: [ReadingProgress] = []) -> [Book] {
        switch order {
        case .title:
            return books.sorted(by: titleComesBefore)
        case .series:
            return books.sorted(by: seriesComesBefore)
        case .recentlyRead:
            let latest = Self.latestProgress(progress)
            return books.sorted { lhs, rhs in
                let leftDate = latest[lhs.id]?.updatedAt
                let rightDate = latest[rhs.id]?.updatedAt
                switch (leftDate, rightDate) {
                case let (left?, right?) where left != right:
                    return left > right
                case (nil, .some):
                    return false
                case (.some, nil):
                    return true
                default:
                    return titleComesBefore(lhs, rhs)
                }
            }
        }
    }

    private static func latestProgress(_ records: [ReadingProgress]) -> [UUID: ReadingProgress] {
        var latest: [UUID: ReadingProgress] = [:]
        for record in records {
            if let existing = latest[record.bookID], record.updatedAt < existing.updatedAt {
                continue
            }
            latest[record.bookID] = record
        }
        return latest
    }
}

private let sortLocale = Locale(identifier: "en_US_POSIX")

private func titleComesBefore(_ lhs: Book, _ rhs: Book) -> Bool {
    let order = lhs.title.compare(
        rhs.title,
        options: [.caseInsensitive, .numeric],
        locale: sortLocale
    )
    if order == .orderedSame {
        return lhs.id.uuidString < rhs.id.uuidString
    }
    return order == .orderedAscending
}

private func seriesComesBefore(_ lhs: Book, _ rhs: Book) -> Bool {
    switch (lhs.series, rhs.series) {
    case let (left?, right?):
        let nameOrder = left.name.compare(
            right.name,
            options: [.caseInsensitive, .numeric],
            locale: sortLocale
        )
        if nameOrder != .orderedSame {
            return nameOrder == .orderedAscending
        }
        switch (left.number, right.number) {
        case let (leftNumber?, rightNumber?):
            let numberOrder = leftNumber.compare(
                rightNumber,
                options: [.caseInsensitive, .numeric],
                locale: sortLocale
            )
            if numberOrder != .orderedSame {
                return numberOrder == .orderedAscending
            }
        case (nil, .some):
            return false
        case (.some, nil):
            return true
        case (nil, nil):
            break
        }
        return titleComesBefore(lhs, rhs)
    case (.some, nil):
        return true
    case (nil, .some):
        return false
    case (nil, nil):
        return titleComesBefore(lhs, rhs)
    }
}
