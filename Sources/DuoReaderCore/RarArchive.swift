import CUnrar
import Foundation

public struct RarArchive: ComicContainer, Sendable {
    public let format: BookFormat = .cbr
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public func members() throws -> [ArchiveMember] {
        try url.path.withCString { path in
            let list = comic_rar_list(path)
            defer { comic_rar_list_free(list) }
            try throwIfNeeded(list.status, name: "")
            guard let items = list.items else { return [] }
            return (0..<list.count).map { index in
                let item = items[index]
                let name = normalizedArchiveName(item.name.map { String(cString: $0) } ?? "")
                return ArchiveMember(name: name, isDirectory: item.is_directory != 0 || name.hasSuffix("/"))
            }
        }
    }

    public func contents(named name: String) throws -> Data {
        try url.path.withCString { path in
            try name.withCString { wanted in
                var bytes: UnsafeMutablePointer<UInt8>?
                var length = 0
                let status = comic_rar_extract(path, wanted, &bytes, &length)
                defer { comic_rar_free(bytes) }
                try throwIfNeeded(status, name: name)
                guard let bytes else { return Data() }
                return Data(bytes: bytes, count: length)
            }
        }
    }
}

private func throwIfNeeded(_ status: Int32, name: String) throws {
    switch status {
    case 0:
        return
    case 1:
        throw ArchiveError.unreadable
    case 3:
        throw ArchiveError.encrypted
    case 4:
        throw ArchiveError.entryTooLarge
    case 5:
        throw ArchiveError.missingEntry(name)
    default:
        throw ArchiveError.damaged
    }
}
