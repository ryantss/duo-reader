import Foundation

public enum ArchiveError: Error, Equatable, Sendable {
    case unreadable
    case damaged
    case encrypted
    case unsupportedCompression
    case entryTooLarge
    case missingEntry(String)
}

/// One comic archive. Listing names does not decode page pixels, and reading one entry does not
/// require holding every other entry.
public protocol ComicContainer: Sendable {
    var format: BookFormat { get }
    func members() throws -> [ArchiveMember]
    func contents(named name: String) throws -> Data
}

public enum ComicArchive {
    public static func open(url: URL) throws -> any ComicContainer {
        let prefix = try FileBytes.readPrefix(url, count: BookFormat.detectionPrefixLength)
        guard let detection = BookFormat.detect(in: prefix) else {
            throw ArchiveError.unreadable
        }
        switch detection.format {
        case .cbz, .epub:
            return ZipArchive(url: url, format: detection.format)
        case .cbt:
            return TarArchive(url: url)
        case .cbr:
            return RarArchive(url: url)
        case .cb7:
            return SevenZipArchive(url: url)
        case .pdf, .mobi, .azw3, .imageFolder:
            throw ArchiveError.unreadable
        }
    }
}

enum ArchiveLimits {
    static let maxEntryBytes = 64 * 1024 * 1024
    /// Unpacked bytes `SevenZipContainer.open` retains. SWCompression does not expose folder
    /// boundaries, and one `open` keeps every folder, so this caps that total.
    static let maxUnpackedFolderBytes = 64 * 1024 * 1024
}

enum FileBytes {
    static func readPrefix(_ url: URL, count: Int) throws -> Data {
        let handle = try open(url)
        defer { try? handle.close() }
        return try handle.read(upToCount: count) ?? Data()
    }

    static func size(_ url: URL) throws -> UInt64 {
        // URL.resourceValues caches a size from before the file was written. The
        // iOS large-file test then saw a short file and reported it as damaged.
        let attributes: [FileAttributeKey: Any]
        do {
            attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        } catch {
            throw ArchiveError.unreadable
        }
        guard let size = attributes[.size] as? NSNumber else { throw ArchiveError.unreadable }
        return size.uint64Value
    }

    static func read(_ url: URL, at offset: UInt64, count: Int) throws -> Data {
        guard count >= 0 else { throw ArchiveError.damaged }
        if count == 0 { return Data() }
        let handle = try open(url)
        defer { try? handle.close() }
        try handle.seek(toOffset: offset)
        return try readExactly(handle, count: count)
    }

    static func open(_ url: URL) throws -> FileHandle {
        do {
            return try FileHandle(forReadingFrom: url)
        } catch {
            throw ArchiveError.unreadable
        }
    }

    static func readExactly(_ handle: FileHandle, count: Int) throws -> Data {
        var data = Data()
        data.reserveCapacity(count)
        while data.count < count {
            let remaining = count - data.count
            guard let chunk = try handle.read(upToCount: remaining), !chunk.isEmpty else {
                throw ArchiveError.damaged
            }
            data.append(chunk)
        }
        return data
    }
}

func requireEntrySize(_ size: Int) throws {
    guard size >= 0, size <= ArchiveLimits.maxEntryBytes else {
        throw ArchiveError.entryTooLarge
    }
}

extension Data {
    func u16(at offset: Int) -> UInt16? {
        guard offset >= 0, offset + 2 <= count else { return nil }
        return UInt16(self[offset]) | (UInt16(self[offset + 1]) << 8)
    }

    func u32(at offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= count else { return nil }
        return UInt32(self[offset])
            | (UInt32(self[offset + 1]) << 8)
            | (UInt32(self[offset + 2]) << 16)
            | (UInt32(self[offset + 3]) << 24)
    }

    func u64(at offset: Int) -> UInt64? {
        guard offset >= 0, offset + 8 <= count else { return nil }
        var value: UInt64 = 0
        for shift in 0..<8 {
            value |= UInt64(self[offset + shift]) << (8 * shift)
        }
        return value
    }
}
