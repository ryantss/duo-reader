import CZlib
import DuoReaderCore
import Foundation
import XCTest

final class LargeArchiveTests: XCTestCase {
    func testOpenTimeAndMemoryStayFlatAsTheArchiveGrows() throws {
        if ProcessInfo.processInfo.environment["LARGE_FILE_CHILD"] == "1" {
            try measureOpenAndFirstRead()
            return
        }
        let output = try isolatedProbeOutput()
        guard let line = output.split(separator: "\n").first(where: { $0.contains("LARGE_FILE") }) else {
            XCTFail(output)
            return
        }
        print(line)
        try FileHandle.standardOutput.synchronize()
    }
}

private func measureOpenAndFirstRead() throws {
    let small = try probeArchive(pages: 300, pageBytes: 1024)
    let large = try probeArchive(pages: 300, pageBytes: 700 * 1024)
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
    let peaks = large.highWater.map(String.init).joined(separator: ",")
    let smallDeltas = small.memoryDelta.map(String.init).joined(separator: ",")
    let resident = large.resident.map(String.init).joined(separator: ",")
    let line = "LARGE_FILE pages=\(large.pages) archive_bytes=\(large.archiveBytes) open_ms=\(opens) hwm=\(peaks) hwm_delta=\(deltas) memory_delta=\(deltas) small_hwm_delta=\(smallDeltas) resident=\(resident)"
    print(line)
    try FileHandle.standardOutput.synchronize()
    XCTAssertEqual(try ZipArchive(url: large.url, format: .cbz).contents(named: "page0.jpg").prefix(6), Data("page-0".utf8))
}

private func isolatedProbeOutput() throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: ProcessInfo.processInfo.arguments[0])
    process.arguments = ["DuoReaderCoreTests.LargeArchiveTests/testOpenTimeAndMemoryStayFlatAsTheArchiveGrows"]
    var environment = ProcessInfo.processInfo.environment
    environment["LARGE_FILE_CHILD"] = "1"
    process.environment = environment
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    let output = String(data: data, encoding: .utf8) ?? ""
    if process.terminationStatus != 0 {
        XCTFail(output)
    }
    return output
}

private struct Probe {
    let url: URL
    let pages: Int
    let archiveBytes: UInt64
    let openMilliseconds: [Int]
    let memoryDelta: [UInt64]
    let highWater: [UInt64]
    let resident: [UInt64]
}

private func probeArchive(pages: Int, pageBytes: Int) throws -> Probe {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("large-\(pageBytes)-\(UUID().uuidString).zip")
    try writeLargeZip(url: url, pages: pages, pageBytes: pageBytes)
    let archiveBytes = try FileBytesSize(url)
    var opens: [Int] = []
    var deltas: [UInt64] = []
    var peaks: [UInt64] = []
    var residents: [UInt64] = []
    for _ in 0..<5 {
        let before = highWaterBytes()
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
            XCTAssertEqual(catalog.slots.count, pages)
        }
        let after = highWaterBytes()
        opens.append(milliseconds(elapsed))
        deltas.append(after > before ? after - before : 0)
        peaks.append(after)
        residents.append(residentBytes())
    }
    return Probe(
        url: url,
        pages: pages,
        archiveBytes: archiveBytes,
        openMilliseconds: opens,
        memoryDelta: deltas,
        highWater: peaks,
        resident: residents
    )
}

private func writeLargeZip(url: URL, pages: Int, pageBytes: Int) throws {
    FileManager.default.createFile(atPath: url.path, contents: nil)
    let handle = try FileHandle(forWritingTo: url)
    defer { try? handle.close() }
    var offset: UInt64 = 0
    var central = Data()
    let zeros = Data(count: 64 * 1024)
    for index in 0..<pages {
        let name = "page\(index).jpg"
        var payload = Data(count: pageBytes)
        let marker = Array("page-\(index)".utf8)
        payload.replaceSubrange(0..<marker.count, with: marker)
        let local = storedRecord(name: name, payload: payload)
        try handle.write(contentsOf: local.prefix(local.count - payload.count))
        var written = 0
        while written < payload.count {
            let count = min(zeros.count, payload.count - written)
            var chunk = zeros.prefix(count)
            if written < marker.count {
                chunk = payload.prefix(count)
            }
            try handle.write(contentsOf: chunk)
            written += count
        }
        central.append(centralRecord(name: name, payload: payload, localOffset: UInt32(offset)))
        offset += UInt64(local.count)
    }
    try handle.write(contentsOf: central)
    var end = Data([0x50, 0x4B, 0x05, 0x06])
    end.append(contentsOf: [0, 0, 0, 0])
    let count = UInt16(pages)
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

private func highWaterBytes() -> UInt64 {
    statusValue("VmHWM:")
}

private func residentBytes() -> UInt64 {
    statusValue("VmRSS:")
}

private func statusValue(_ prefix: String) -> UInt64 {
    guard let text = try? String(contentsOfFile: "/proc/self/status", encoding: .utf8) else { return 0 }
    for line in text.split(separator: "\n") where line.hasPrefix(prefix) {
        let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
        if let digits = parts.compactMap({ UInt64($0) }).first {
            return digits * 1024
        }
    }
    return 0
}
