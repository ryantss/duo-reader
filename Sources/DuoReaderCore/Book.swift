import Foundation

public enum ReadingDirection: String, Sendable, Hashable {
    case ltr
    case rtl
    case vertical
}

/// Path of a file copied into app storage. Absolute paths and `..` cannot be stored.
public struct FileRef: Equatable, Sendable, Hashable {
    public let relativePath: String

    public init?(_ relativePath: String) {
        let parts = relativePath.split(separator: "/", omittingEmptySubsequences: false)
        guard !relativePath.isEmpty,
              !relativePath.hasPrefix("/"),
              !relativePath.hasPrefix("~"),
              !parts.contains(where: { $0 == ".." || $0.isEmpty }) else {
            return nil
        }
        self.relativePath = relativePath
    }
}

public struct SeriesPosition: Equatable, Sendable, Hashable {
    public let name: String
    public let number: String?

    public init?(name: String, number: String? = nil) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return nil }
        if let number {
            let trimmedNumber = number.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedNumber.isEmpty else { return nil }
            self.number = trimmedNumber
        } else {
            self.number = nil
        }
        self.name = trimmedName
    }
}

public enum BookError: Error, Equatable, Sendable {
    case emptyTitle
    case emptyAuthor
    case kindNotAllowed(BookKind, BookFormat)
}

public enum BookOpenError: Error, Equatable, Sendable {
    /// The header says the file is DRM-protected. The app refuses to open it.
    case protected
    /// Text books are not a `PageSource`. Comics and fixed-layout books are.
    case notPaged
}

public struct Book: Equatable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public let title: String
    public let series: SeriesPosition?
    public let authors: [String]
    public let format: BookFormat
    public let kind: BookKind
    public let file: FileRef
    public let readingDirection: ReadingDirection
    public let drm: DRMState

    public init(
        id: UUID = UUID(),
        title: String,
        series: SeriesPosition? = nil,
        authors: [String] = [],
        format: BookFormat,
        kind: BookKind,
        file: FileRef,
        readingDirection: ReadingDirection = .ltr,
        drm: DRMState = .none
    ) throws {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { throw BookError.emptyTitle }
        guard format.allowedKinds.contains(kind) else {
            throw BookError.kindNotAllowed(kind, format)
        }
        var trimmedAuthors: [String] = []
        trimmedAuthors.reserveCapacity(authors.count)
        for author in authors {
            let trimmed = author.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { throw BookError.emptyAuthor }
            trimmedAuthors.append(trimmed)
        }
        self.id = id
        self.title = trimmedTitle
        self.series = series
        self.authors = trimmedAuthors
        self.format = format
        self.kind = kind
        self.file = file
        self.readingDirection = readingDirection
        self.drm = drm
    }

    /// Returns `pages` when this book can be read as images.
    /// A protected book is refused before the page source is used.
    public func open(pages: any PageSource) throws -> any PageSource {
        guard drm == .none else { throw BookOpenError.protected }
        guard kind == .comic else { throw BookOpenError.notPaged }
        return pages
    }
}
