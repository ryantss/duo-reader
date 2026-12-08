import Foundation

/// Plain text for a failed open. The reader shows this instead of one message for every failure.
public func readerMessage(for error: Error) -> String {
    if let archive = error as? ArchiveError {
        switch archive {
        case .encrypted:
            return "This book is protected by a password."
        case .damaged, .missingEntry:
            return "This book is damaged."
        case .entryTooLarge:
            return "This book is too large to open."
        case .unreadable, .unsupportedCompression:
            return "This book is not supported."
        }
    }
    if let catalog = error as? CatalogError {
        switch catalog {
        case .noPages:
            return "This book has no pages."
        case .notAComicContainer:
            return "This book is not supported."
        }
    }
    if let epub = error as? EpubError {
        switch epub {
        case .damaged:
            return "This book is damaged."
        case .notFixedLayout:
            return "This book is not supported."
        }
    }
    if let book = error as? BookOpenError {
        switch book {
        case .protected:
            return "This book is protected by a password."
        case .notPaged:
            return "This book is not supported."
        }
    }
    return "Could not open this book."
}
