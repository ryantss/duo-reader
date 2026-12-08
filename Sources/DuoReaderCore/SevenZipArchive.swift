import Foundation
import SWCompression

public struct SevenZipArchive: ComicContainer, Sendable {
    public let format: BookFormat = .cb7
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public func members() throws -> [ArchiveMember] {
        let data = try bytes()
        let infos: [SevenZipEntryInfo]
        do {
            infos = try SevenZipContainer.info(container: data)
        } catch {
            throw ArchiveError.damaged
        }
        return infos.map { info in
            let name = normalizedArchiveName(info.name)
            let directory = info.type == .directory || name.hasSuffix("/")
            return ArchiveMember(name: name, isDirectory: directory)
        }
    }

    public func contents(named name: String) throws -> Data {
        let data = try bytes()
        let infos: [SevenZipEntryInfo]
        do {
            infos = try SevenZipContainer.info(container: data)
        } catch {
            throw ArchiveError.damaged
        }
        guard infos.contains(where: { normalizedArchiveName($0.name) == name }) else {
            throw ArchiveError.missingEntry(name)
        }
        for info in infos {
            if let size = info.size {
                try requireEntrySize(size)
            } else if info.hasStream && !info.isEmpty {
                throw ArchiveError.entryTooLarge
            }
        }
        let entries: [SevenZipEntry]
        do {
            entries = try SevenZipContainer.open(container: data)
        } catch {
            throw ArchiveError.damaged
        }
        guard let entry = entries.first(where: { normalizedArchiveName($0.info.name) == name }) else {
            throw ArchiveError.missingEntry(name)
        }
        if entry.info.type == .directory || name.hasSuffix("/") { return Data() }
        guard let payload = entry.data else { throw ArchiveError.damaged }
        try requireEntrySize(payload.count)
        return payload
    }

    private func bytes() throws -> Data {
        do {
            return try Data(contentsOf: url, options: [.mappedIfSafe])
        } catch {
            throw ArchiveError.unreadable
        }
    }
}
