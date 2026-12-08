import Foundation
import SWCompression

public struct SevenZipArchive: ComicContainer, Sendable {
    public let format: BookFormat = .cb7
    public let url: URL
    private let store: Store

    public init(url: URL) {
        self.url = url
        self.store = Store(url: url)
    }

    public func members() throws -> [ArchiveMember] {
        try store.load().members
    }

    public func contents(named name: String) throws -> Data {
        let loaded = try store.load()
        guard let payload = loaded.bytes[name] else {
            throw ArchiveError.missingEntry(name)
        }
        try requireEntrySize(payload.count)
        return payload
    }
}

private final class Store: @unchecked Sendable {
    let url: URL
    private let lock = NSLock()
    private var cached: Loaded?
    private var failure: Error?

    init(url: URL) {
        self.url = url
    }

    func load() throws -> Loaded {
        lock.lock()
        defer { lock.unlock() }
        if let failure { throw failure }
        if let cached { return cached }
        do {
            let loaded = try unpack(url)
            cached = loaded
            return loaded
        } catch {
            let mapped = mapSevenZip(error)
            failure = mapped
            throw mapped
        }
    }
}

private struct Loaded {
    var members: [ArchiveMember]
    var bytes: [String: Data]
}

private func unpack(_ url: URL) throws -> Loaded {
    let data: Data
    do {
        data = try Data(contentsOf: url, options: [.mappedIfSafe])
    } catch {
        throw ArchiveError.unreadable
    }
    let infos = try SevenZipContainer.info(container: data)
    if infos.isEmpty {
        // A short read with a valid start header makes info() return nothing.
        // An empty archive has a header that fits; a truncated one does not.
        try requireSevenZipHeaderPresent(data)
        let opened = try SevenZipContainer.open(container: data)
        if opened.isEmpty {
            return Loaded(members: [], bytes: [:])
        }
    }
    var total = 0
    for info in infos {
        let directory = info.type == .directory || info.name.hasSuffix("/")
        if directory { continue }
        guard let size = info.size else {
            if info.hasStream && !info.isEmpty { throw ArchiveError.entryTooLarge }
            continue
        }
        if size < 0 { throw ArchiveError.damaged }
        if size > ArchiveLimits.maxUnpackedFolderBytes || total > ArchiveLimits.maxUnpackedFolderBytes - size {
            throw ArchiveError.entryTooLarge
        }
        total += size
    }
    let entries = try SevenZipContainer.open(container: data)
    var members: [ArchiveMember] = []
    var bytes: [String: Data] = [:]
    members.reserveCapacity(entries.count)
    for entry in entries {
        let name = normalizedArchiveName(entry.info.name)
        let directory = entry.info.type == .directory || name.hasSuffix("/")
        members.append(ArchiveMember(name: name, isDirectory: directory))
        if directory {
            bytes[name] = Data()
            continue
        }
        guard let payload = entry.data else { throw ArchiveError.damaged }
        bytes[name] = payload
    }
    return Loaded(members: members, bytes: bytes)
}

private func requireSevenZipHeaderPresent(_ data: Data) throws {
    guard data.count >= 32 else { throw ArchiveError.damaged }
    let offset = littleEndianUInt64(data, 12)
    let size = littleEndianUInt64(data, 20)
    guard offset <= UInt64(Int.max), size <= UInt64(Int.max) else { throw ArchiveError.damaged }
    let headerStart = 32 + Int(offset)
    if headerStart < 32 { throw ArchiveError.damaged }
    if size == 0, headerStart >= data.count { return }
    if headerStart > data.count || Int(size) > data.count - headerStart {
        throw ArchiveError.damaged
    }
}

private func littleEndianUInt64(_ data: Data, _ index: Int) -> UInt64 {
    var value: UInt64 = 0
    for shift in 0..<8 {
        value |= UInt64(data[index + shift]) << (shift * 8)
    }
    return value
}

private func mapSevenZip(_ error: Error) -> Error {
    if error is ArchiveError { return error }
    if let seven = error as? SevenZipError {
        switch seven {
        case .encryptionNotSupported:
            return ArchiveError.encrypted
        default:
            return ArchiveError.damaged
        }
    }
    return ArchiveError.damaged
}
