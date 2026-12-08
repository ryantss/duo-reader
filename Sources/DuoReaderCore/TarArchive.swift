import Foundation

public struct TarArchive: ComicContainer, Sendable {
    public let format: BookFormat = .cbt
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public func members() throws -> [ArchiveMember] {
        try scan().map { ArchiveMember(name: $0.name, isDirectory: $0.isDirectory) }
    }

    public func contents(named name: String) throws -> Data {
        guard let entry = try scan().first(where: { $0.name == name }) else {
            throw ArchiveError.missingEntry(name)
        }
        if entry.isDirectory { return Data() }
        try requireEntrySize(entry.size)
        return try FileBytes.read(url, at: entry.offset, count: entry.size)
    }

    private func scan() throws -> [TarEntry] {
        let fileSize = try FileBytes.size(url)
        var cursor: UInt64 = 0
        var longName: String?
        var paxName: String?
        var entries: [TarEntry] = []
        while cursor + 512 <= fileSize {
            let header = try FileBytes.read(url, at: cursor, count: 512)
            if header.allSatisfy({ $0 == 0 }) { break }
            guard tarChecksum(header) else { throw ArchiveError.damaged }
            let type = header[156]
            let size = try tarSize(header)
            let rawName = tarName(header)
            let name = normalizedArchiveName(paxName ?? longName ?? rawName)
            longName = nil
            paxName = nil
            let dataOffset = cursor + 512
            let blocks = (size + 511) / 512
            let next = dataOffset + blocks * 512
            guard next <= fileSize || type == 0x4C || type == 0x78 else { throw ArchiveError.damaged }
            switch type {
            case 0x4C: // GNU long name
                try requireEntrySize(Int(size))
                longName = stringFromTar(try FileBytes.read(url, at: dataOffset, count: Int(size)))
            case 0x78: // pax extended header
                try requireEntrySize(Int(size))
                let body = try FileBytes.read(url, at: dataOffset, count: Int(size))
                if let path = paxPath(body) { paxName = path }
            case 0x35: // directory
                entries.append(TarEntry(name: name, isDirectory: true, offset: dataOffset, size: 0))
            case 0x00, 0x30: // regular file
                guard size <= UInt64(Int.max) else { throw ArchiveError.entryTooLarge }
                let isDirectory = name.hasSuffix("/")
                entries.append(TarEntry(
                    name: name,
                    isDirectory: isDirectory,
                    offset: dataOffset,
                    size: isDirectory ? 0 : Int(size)
                ))
            default:
                break
            }
            guard next >= cursor + 512 else { throw ArchiveError.damaged }
            cursor = next
        }
        return entries
    }
}

private struct TarEntry {
    let name: String
    let isDirectory: Bool
    let offset: UInt64
    let size: Int
}

private func tarChecksum(_ header: Data) -> Bool {
    guard let stored = octal(header, start: 148, length: 8) else { return false }
    var sum = 0
    for index in 0..<512 {
        let byte = (index >= 148 && index < 156) ? 32 : Int(header[index])
        sum += byte
    }
    return sum == Int(stored)
}

private func tarSize(_ header: Data) throws -> UInt64 {
    if header[124] & 0x80 != 0 {
        var value: UInt64 = 0
        for index in 125..<136 {
            value = (value << 8) | UInt64(header[index])
        }
        return value
    }
    guard let size = octal(header, start: 124, length: 12) else { throw ArchiveError.damaged }
    return size
}

private func tarName(_ header: Data) -> String {
    let prefix = stringField(header, start: 345, length: 155)
    let name = stringField(header, start: 0, length: 100)
    if prefix.isEmpty { return name }
    return prefix + "/" + name
}

private func stringField(_ data: Data, start: Int, length: Int) -> String {
    let slice = data.subdata(in: start..<(start + length))
    let end = slice.firstIndex(of: 0) ?? slice.endIndex
    return String(data: slice.prefix(upTo: end), encoding: .utf8)
        ?? String(data: slice.prefix(upTo: end), encoding: .isoLatin1)
        ?? ""
}

private func stringFromTar(_ data: Data) -> String {
    let end = data.firstIndex(of: 0) ?? data.endIndex
    return String(data: data.prefix(upTo: end), encoding: .utf8)
        ?? String(data: data.prefix(upTo: end), encoding: .isoLatin1)
        ?? ""
}

private func paxPath(_ data: Data) -> String? {
    guard let text = String(data: data, encoding: .utf8) else { return nil }
    for line in text.split(separator: "\n") {
        guard let space = line.firstIndex(of: " ") else { continue }
        let body = line[line.index(after: space)...]
        if body.hasPrefix("path=") {
            return String(body.dropFirst(5))
        }
    }
    return nil
}

private func octal(_ data: Data, start: Int, length: Int) -> UInt64? {
    let bytes = data[start..<(start + length)].prefix { $0 != 0 && $0 != 32 }
    let text = String(bytes: bytes.filter { $0 != 32 }, encoding: .ascii) ?? ""
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    if trimmed.isEmpty { return 0 }
    return UInt64(trimmed, radix: 8)
}
