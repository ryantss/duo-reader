import CZlib
import Foundation

public struct ZipArchive: ComicContainer, Sendable {
    public let format: BookFormat
    public let url: URL

    public init(url: URL, format: BookFormat) {
        self.url = url
        self.format = format
    }

    public func members() throws -> [ArchiveMember] {
        try loadEntries().map { ArchiveMember(name: $0.name, isDirectory: $0.isDirectory) }
    }

    public func contents(named name: String) throws -> Data {
        guard let entry = try loadEntries().first(where: { $0.name == name }) else {
            throw ArchiveError.missingEntry(name)
        }
        if entry.isEncrypted { throw ArchiveError.encrypted }
        if entry.isDirectory { return Data() }
        switch entry.method {
        case 0:
            let data = try readBounded(entry.compressedSize, at: entry.dataOffset)
            guard crc32(data) == entry.crc else { throw ArchiveError.damaged }
            return data
        case 8:
            let compressed = try readBounded(entry.compressedSize, at: entry.dataOffset)
            try requireEntrySize(entry.uncompressedSize)
            var output = Data(count: entry.uncompressedSize)
            var produced = 0
            let status: Int32 = output.withUnsafeMutableBytes { destination in
                compressed.withUnsafeBytes { source in
                    var written = 0
                    let result = comic_inflate_raw(
                        source.bindMemory(to: UInt8.self).baseAddress,
                        source.count,
                        destination.bindMemory(to: UInt8.self).baseAddress,
                        destination.count,
                        &written
                    )
                    produced = written
                    return result
                }
            }
            guard status == 0, produced == entry.uncompressedSize, crc32(output) == entry.crc else {
                throw ArchiveError.damaged
            }
            return output
        default:
            throw ArchiveError.unsupportedCompression
        }
    }

    private func readBounded(_ count: Int, at offset: UInt64) throws -> Data {
        try requireEntrySize(count)
        return try FileBytes.read(url, at: offset, count: count)
    }

    private func loadEntries() throws -> [ZipEntry] {
        let fileSize = try FileBytes.size(url)
        guard fileSize >= 22 else { throw ArchiveError.damaged }
        let tailCount = min(fileSize, UInt64(65_557))
        let tail = try FileBytes.read(url, at: fileSize - tailCount, count: Int(tailCount))
        let directory = try centralDirectory(in: tail)
        if directory.entryCount == 0 { return [] }
        try requireEntrySize(directory.size)
        let bytes = try FileBytes.read(url, at: directory.offset, count: directory.size)
        return try parse(bytes, entryCount: directory.entryCount)
    }

    private func parse(_ data: Data, entryCount: Int) throws -> [ZipEntry] {
        let signature = Data([0x50, 0x4B, 0x01, 0x02])
        var cursor = 0
        var entries: [ZipEntry] = []
        entries.reserveCapacity(entryCount)
        while entries.count < entryCount {
            guard cursor + 46 <= data.count, data.subdata(in: cursor..<(cursor + 4)) == signature else {
                throw ArchiveError.damaged
            }
            guard let flags = data.u16(at: cursor + 8),
                  let method = data.u16(at: cursor + 10),
                  let crc = data.u32(at: cursor + 16),
                  let compressed32 = data.u32(at: cursor + 20),
                  let uncompressed32 = data.u32(at: cursor + 24),
                  let nameLength = data.u16(at: cursor + 28),
                  let extraLength = data.u16(at: cursor + 30),
                  let commentLength = data.u16(at: cursor + 32),
                  let local32 = data.u32(at: cursor + 42) else {
                throw ArchiveError.damaged
            }
            let nameStart = cursor + 46
            let nameEnd = nameStart + Int(nameLength)
            let extraEnd = nameEnd + Int(extraLength)
            let next = extraEnd + Int(commentLength)
            guard next <= data.count else { throw ArchiveError.damaged }
            let rawName = data.subdata(in: nameStart..<nameEnd)
            let name = normalizedArchiveName(decodeZipName(rawName, flags: flags))
            var compressed = UInt64(compressed32)
            var uncompressed = UInt64(uncompressed32)
            var local = UInt64(local32)
            if compressed32 == 0xFFFF_FFFF || uncompressed32 == 0xFFFF_FFFF || local32 == 0xFFFF_FFFF {
                let zip64 = zip64Fields(data.subdata(in: nameEnd..<extraEnd), fill: (
                    uncompressed32 == 0xFFFF_FFFF,
                    compressed32 == 0xFFFF_FFFF,
                    local32 == 0xFFFF_FFFF
                ))
                if uncompressed32 == 0xFFFF_FFFF { uncompressed = zip64.uncompressed }
                if compressed32 == 0xFFFF_FFFF { compressed = zip64.compressed }
                if local32 == 0xFFFF_FFFF { local = zip64.offset }
            }
            guard compressed <= UInt64(Int.max), uncompressed <= UInt64(Int.max) else {
                throw ArchiveError.entryTooLarge
            }
            let dataOffset = try payloadOffset(localHeader: local)
            entries.append(ZipEntry(
                name: name,
                isDirectory: name.hasSuffix("/"),
                isEncrypted: flags & 0x0001 != 0,
                method: method,
                crc: crc,
                compressedSize: Int(compressed),
                uncompressedSize: Int(uncompressed),
                dataOffset: dataOffset
            ))
            cursor = next
        }
        return entries
    }

    private func payloadOffset(localHeader: UInt64) throws -> UInt64 {
        let header = try FileBytes.read(url, at: localHeader, count: 30)
        guard header.count == 30,
              header.subdata(in: 0..<4) == Data([0x50, 0x4B, 0x03, 0x04]),
              let nameLength = header.u16(at: 26),
              let extraLength = header.u16(at: 28) else {
            throw ArchiveError.damaged
        }
        return localHeader + 30 + UInt64(nameLength) + UInt64(extraLength)
    }
}

private struct ZipEntry {
    let name: String
    let isDirectory: Bool
    let isEncrypted: Bool
    let method: UInt16
    let crc: UInt32
    let compressedSize: Int
    let uncompressedSize: Int
    let dataOffset: UInt64
}

private struct CentralDirectoryLocation {
    let entryCount: Int
    let size: Int
    let offset: UInt64
}

private func crc32(_ data: Data) -> UInt32 {
    data.withUnsafeBytes { buffer in
        comic_crc32(buffer.bindMemory(to: UInt8.self).baseAddress, buffer.count)
    }
}

private func centralDirectory(in tail: Data) throws -> CentralDirectoryLocation {
    let signature = Data([0x50, 0x4B, 0x05, 0x06])
    var cursor = tail.count - 22
    while cursor >= 0 {
        if tail.subdata(in: cursor..<(cursor + 4)) == signature,
           let commentLength = tail.u16(at: cursor + 20),
           cursor + 22 + Int(commentLength) == tail.count {
            guard let disk = tail.u16(at: cursor + 4),
                  let entries = tail.u16(at: cursor + 10),
                  let size = tail.u32(at: cursor + 12),
                  let offset = tail.u32(at: cursor + 16) else {
                throw ArchiveError.damaged
            }
            if disk != 0 { throw ArchiveError.unsupportedCompression }
            if entries == 0xFFFF || size == 0xFFFF_FFFF || offset == 0xFFFF_FFFF {
                throw ArchiveError.unsupportedCompression
            }
            return CentralDirectoryLocation(entryCount: Int(entries), size: Int(size), offset: UInt64(offset))
        }
        cursor -= 1
    }
    throw ArchiveError.damaged
}

private func zip64Fields(_ extra: Data, fill: (Bool, Bool, Bool)) -> (uncompressed: UInt64, compressed: UInt64, offset: UInt64) {
    var cursor = 0
    var uncompressed: UInt64 = 0
    var compressed: UInt64 = 0
    var offset: UInt64 = 0
    while cursor + 4 <= extra.count {
        guard let id = extra.u16(at: cursor), let length = extra.u16(at: cursor + 2) else { break }
        let start = cursor + 4
        let end = start + Int(length)
        guard end <= extra.count else { break }
        if id == 0x0001 {
            var field = start
            if fill.0, field + 8 <= end, let value = extra.u64(at: field) {
                uncompressed = value
                field += 8
            }
            if fill.1, field + 8 <= end, let value = extra.u64(at: field) {
                compressed = value
                field += 8
            }
            if fill.2, field + 8 <= end, let value = extra.u64(at: field) {
                offset = value
            }
        }
        cursor = end
    }
    return (uncompressed, compressed, offset)
}

private func decodeZipName(_ data: Data, flags: UInt16) -> String {
    if flags & 0x0800 != 0, let text = String(data: data, encoding: .utf8) {
        return text
    }
    if let text = String(data: data, encoding: .utf8) {
        return text
    }
    return String(data: data, encoding: .isoLatin1) ?? ""
}
