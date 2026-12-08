import CZlib
import DuoReaderCore
import Foundation
import XCTest

final class LargeArchiveTests: XCTestCase {
    func testOpenTimeAndMemoryStayFlatAsTheArchiveGrows() throws {
        let small = try probeArchive(pages: 300, paddingMegabytes: 1)
        let large = try probeArchive(pages: 300, paddingMegabytes: 200)
        XCTAssertGreaterThanOrEqual(small.pages, 300)
        XCTAssertGreaterThanOrEqual(large.pages, 300)
        XCTAssertGreaterThan(large.archiveBytes, 200 * 1024 * 1024)
        XCTAssertLessThan(large.openMilliseconds.max() ?? 0, 5_000)
        XCTAssertLessThan(large.memoryDelta.max() ?? 0, 48 * 1024 * 1024)
        XCTAssertLessThan(large.resident.max() ?? 0, 96 * 1024 * 1024)
        let smallPeak = small.memoryDelta.max() ?? 0
        let largePeak = large.memoryDelta.max() ?? 0
        XCTAssertLessThan(largePeak, smallPeak + 16 * 1024 * 1024)
        let opens = large.openMilliseconds.map(String.init).joined(separator: ",")
        let deltas = large.memoryDelta.map(String.init).joined(separator: ",")
        let smallDeltas = small.memoryDelta.map(String.init).joined(separator: ",")
        let resident = large.resident.map(String.init).joined(separator: ",")
        let line = "LARGE_FILE pages=\(large.pages) archive_bytes=\(large.archiveBytes) open_ms=\(opens) memory_delta=\(deltas) small_memory_delta=\(smallDeltas) resident=\(resident)"
        print(line)
        XCTAssertEqual(try ZipArchive(url: large.url, format: .cbz).contents(named: "page0.jpg"), Data("page-0".utf8))
    }
}

private struct Probe {
    let url: URL
    let pages: Int
    let archiveBytes: UInt64
    let openMilliseconds: [Int]
    let memoryDelta: [UInt64]
    let resident: [UInt64]
}

private func probeArchive(pages: Int, paddingMegabytes: Int) throws -> Probe {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("large-\(paddingMegabytes)-\(UUID().uuidString).zip")
    try writeLargeZip(url: url, pages: pages, paddingMegabytes: paddingMegabytes)
    let archiveBytes = try FileBytesSize(url)
    var opens: [Int] = []
    var deltas: [UInt64] = []
    var residents: [UInt64] = []
    for _ in 0..<5 {
        let before = residentBytes()
        let elapsed = try ContinuousClock().measure {
            let archive = ZipArchive(url: url, format: .cbz)
            let catalog = try catalogArchive(format: .cbz, members: archive.members())
            var cache = NeighbourCache<Data>()
            _ = try cache.prepare(current: 0, pageCount: catalog.pageCount) { index in
                guard case .archive(let name) = catalog.slots[index].location else {
                    throw ArchiveError.damaged
                }
                return try archive.contents(named: name)
            }
            XCTAssertGreaterThanOrEqual(catalog.pageCount, pages)
            XCTAssertFalse(catalog.slots.contains { name($0) == "padding.bin" })
        }
        let after = residentBytes()
        opens.append(milliseconds(elapsed))
        deltas.append(after > before ? after - before : 0)
        residents.append(after)
    }
    return Probe(
        url: url,
        pages: pages,
        archiveBytes: archiveBytes,
        openMilliseconds: opens,
        memoryDelta: deltas,
        resident: residents
    )
}

private func name(_ slot: PageSlot) -> String {
    if case .archive(let entry) = slot.location { return entry }
    return ""
}

private func writeLargeZip(url: URL, pages: Int, paddingMegabytes: Int) throws {
    FileManager.default.createFile(atPath: url.path, contents: nil)
    let handle = try FileHandle(forWritingTo: url)
    defer { try? handle.close() }
    var offset: UInt64 = 0
    var central = Data()
    for index in 0..<pages {
        let name = "page\(index).jpg"
        let payload = Data("page-\(index)".utf8)
        let local = storedRecord(name: name, payload: payload)
        try handle.write(contentsOf: local)
        central.append(centralRecord(name: name, payload: payload, localOffset: UInt32(offset)))
        offset += UInt64(local.count)
    }
    let paddingName = "padding.bin"
    let chunk = Data(count: 1024 * 1024)
    let paddingLocal = storedHeader(name: paddingName, payloadCount: paddingMegabytes * chunk.count, crc: 0)
    try handle.write(contentsOf: paddingLocal)
    for _ in 0..<paddingMegabytes {
        try handle.write(contentsOf: chunk)
    }
    let paddingLength = paddingLocal.count + paddingMegabytes * chunk.count
    central.append(centralRecord(
        name: paddingName,
        payloadCount: paddingMegabytes * chunk.count,
        crc: 0,
        localOffset: UInt32(offset)
    ))
    offset += UInt64(paddingLength)
    try handle.write(contentsOf: central)
    var end = Data([0x50, 0x4B, 0x05, 0x06])
    end.append(contentsOf: [0, 0, 0, 0])
    let count = UInt16(pages + 1)
    end.append(contentsOf: [UInt8(count & 0xFF), UInt8(count >> 8)])
    end.append(contentsOf: [UInt8(count & 0xFF), UInt8(count >> 8)])
    end.append(le32(UInt32(central.count)))
    end.append(le32(UInt32(offset)))
    end.append(contentsOf: [0, 0])
    try handle.write(contentsOf: end)
}

private func milliseconds(_ duration: Duration) -> Int {
    let parts = duration.components
    return Int(parts.seconds) * 1_000 + Int(parts.attoseconds / 1_000_000_000_000_000)
}

private func storedRecord(name: String, payload: Data) -> Data {
    storedHeader(name: name, payloadCount: payload.count, crc: crc32(payload)) + payload
}

private func storedHeader(name: String, payloadCount: Int, crc: UInt32) -> Data {
    let nameBytes = Data(name.utf8)
    var local = Data([0x50, 0x4B, 0x03, 0x04])
    local.append(contentsOf: [20, 0, 0, 0, 0, 0])
    local.append(contentsOf: [0, 0, 0, 0])
    local.append(le32(crc))
    local.append(le32(UInt32(payloadCount)))
    local.append(le32(UInt32(payloadCount)))
    local.append(le16(UInt16(nameBytes.count)))
    local.append(le16(0))
    local.append(nameBytes)
    return local
}

private func centralRecord(name: String, payload: Data, localOffset: UInt32) -> Data {
    centralRecord(name: name, payloadCount: payload.count, crc: crc32(payload), localOffset: localOffset)
}

private func centralRecord(name: String, payloadCount: Int, crc: UInt32, localOffset: UInt32) -> Data {
    let nameBytes = Data(name.utf8)
    var central = Data([0x50, 0x4B, 0x01, 0x02])
    central.append(contentsOf: [20, 0, 20, 0, 0, 0, 0, 0])
    central.append(contentsOf: [0, 0, 0, 0])
    central.append(le32(crc))
    central.append(le32(UInt32(payloadCount)))
    central.append(le32(UInt32(payloadCount)))
    central.append(le16(UInt16(nameBytes.count)))
    central.append(le16(0))
    central.append(le16(0))
    central.append(contentsOf: [0, 0, 0, 0, 0, 0, 0, 0])
    central.append(le32(localOffset))
    central.append(nameBytes)
    return central
}

private func crc32(_ data: Data) -> UInt32 {
    data.withUnsafeBytes { buffer in
        comic_crc32(buffer.bindMemory(to: UInt8.self).baseAddress, buffer.count)
    }
}

private func le16(_ value: UInt16) -> Data {
    Data([UInt8(value & 0xFF), UInt8(value >> 8)])
}

private func le32(_ value: UInt32) -> Data {
    Data([
        UInt8(value & 0xFF),
        UInt8((value >> 8) & 0xFF),
        UInt8((value >> 16) & 0xFF),
        UInt8((value >> 24) & 0xFF)
    ])
}

private func FileBytesSize(_ url: URL) throws -> UInt64 {
    let values = try url.resourceValues(forKeys: [.fileSizeKey])
    return UInt64(values.fileSize ?? 0)
}

private func residentBytes() -> UInt64 {
    guard let text = try? String(contentsOfFile: "/proc/self/status", encoding: .utf8) else { return 0 }
    for line in text.split(separator: "\n") where line.hasPrefix("VmRSS:") {
        let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
        if let digits = parts.compactMap({ UInt64($0) }).first {
            return digits * 1024
        }
    }
    return 0
}
