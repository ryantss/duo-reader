import Darwin
import DuoReaderCore
import XCTest

final class LargeComicTests: XCTestCase {
    func testOpenTimeAndMemoryStayFlatAsTheArchiveGrows() throws {
        let small = try probe(pages: 300, paddingMegabytes: 1)
        let large = try probe(pages: 300, paddingMegabytes: 200)
        XCTAssertGreaterThanOrEqual(large.pages, 300)
        XCTAssertGreaterThan(large.archiveBytes, 200 * 1024 * 1024)
        XCTAssertLessThan(large.openMilliseconds.max() ?? 0, 5_000)
        XCTAssertLessThan(large.memoryDelta.max() ?? 0, 48 * 1024 * 1024)
        XCTAssertLessThan(large.resident.max() ?? 0, 96 * 1024 * 1024)
        XCTAssertLessThan(large.memoryDelta.max() ?? 0, (small.memoryDelta.max() ?? 0) + 16 * 1024 * 1024)
        let line = "LARGE_FILE pages=\(large.pages) archive_bytes=\(large.archiveBytes) open_ms=\(large.openMilliseconds) memory_delta=\(large.memoryDelta) small_memory_delta=\(small.memoryDelta) resident=\(large.resident)"
        print(line)
        NSLog("%@", line)
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try line.write(to: documents.appendingPathComponent("large-file.txt"), atomically: true, encoding: .utf8)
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

private func probe(pages: Int, paddingMegabytes: Int) throws -> Probe {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("large-\(paddingMegabytes)-\(UUID().uuidString).zip")
    try writeLargeZip(url: url, pages: pages, paddingMegabytes: paddingMegabytes)
    let archiveBytes = (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.uint64Value ?? 0
    var opens: [Int] = []
    var deltas: [UInt64] = []
    var residents: [UInt64] = []
    for _ in 0..<5 {
        let before = footprint()
        let elapsed = try ContinuousClock().measure {
            let archive = ZipArchive(url: url, format: .cbz)
            let catalog = try catalogArchive(format: .cbz, members: archive.members())
            var cache = NeighbourCache<Data>()
            _ = try cache.prepare(current: 0, pageCount: catalog.pageCount) { index in
                guard case .archive(let name) = catalog.slots[index].location else { throw ArchiveError.damaged }
                return try archive.contents(named: name)
            }
            XCTAssertGreaterThanOrEqual(catalog.pageCount, pages)
            XCTAssertFalse(catalog.slots.contains { slot in
                if case .archive(let name) = slot.location { return name == "padding.bin" }
                return false
            })
        }
        let after = footprint()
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

private func footprint() -> UInt64 {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
    let result = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    return result == KERN_SUCCESS ? UInt64(info.phys_footprint) : 0
}

private func milliseconds(_ duration: Duration) -> Int {
    let parts = duration.components
    return Int(parts.seconds) * 1_000 + Int(parts.attoseconds / 1_000_000_000_000_000)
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
    let chunk = Data(count: 1024 * 1024)
    let paddingCount = paddingMegabytes * chunk.count
    let paddingLocal = storedHeader(name: "padding.bin", payloadCount: paddingCount, crc: 0)
    try handle.write(contentsOf: paddingLocal)
    for _ in 0..<paddingMegabytes {
        try handle.write(contentsOf: chunk)
    }
    central.append(centralRecord(name: "padding.bin", payloadCount: paddingCount, crc: 0, localOffset: UInt32(offset)))
    offset += UInt64(paddingLocal.count + paddingCount)
    try handle.write(contentsOf: central)
    var end = Data([0x50, 0x4B, 0x05, 0x06, 0, 0, 0, 0])
    let count = UInt16(pages + 1)
    end.append(contentsOf: [UInt8(count & 0xFF), UInt8(count >> 8), UInt8(count & 0xFF), UInt8(count >> 8)])
    end.append(le32(UInt32(central.count)))
    end.append(le32(UInt32(offset)))
    end.append(contentsOf: [0, 0])
    try handle.write(contentsOf: end)
}

private func storedRecord(name: String, payload: Data) -> Data {
    storedHeader(name: name, payloadCount: payload.count, crc: crc32(payload)) + payload
}

private func storedHeader(name: String, payloadCount: Int, crc: UInt32) -> Data {
    let nameBytes = Data(name.utf8)
    var local = Data([0x50, 0x4B, 0x03, 0x04, 20, 0, 0, 0, 0, 0, 0, 0, 0, 0])
    local.append(le32(crc))
    local.append(le32(UInt32(payloadCount)))
    local.append(le32(UInt32(payloadCount)))
    local.append(contentsOf: [UInt8(nameBytes.count), 0, 0, 0])
    local.append(nameBytes)
    return local
}

private func centralRecord(name: String, payload: Data, localOffset: UInt32) -> Data {
    centralRecord(name: name, payloadCount: payload.count, crc: crc32(payload), localOffset: localOffset)
}

private func centralRecord(name: String, payloadCount: Int, crc: UInt32, localOffset: UInt32) -> Data {
    let nameBytes = Data(name.utf8)
    var central = Data([0x50, 0x4B, 0x01, 0x02, 20, 0, 20, 0, 0, 0, 0, 0, 0, 0, 0, 0])
    central.append(le32(crc))
    central.append(le32(UInt32(payloadCount)))
    central.append(le32(UInt32(payloadCount)))
    central.append(contentsOf: [UInt8(nameBytes.count), 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
    central.append(le32(localOffset))
    central.append(nameBytes)
    return central
}

private func le32(_ value: UInt32) -> Data {
    Data([
        UInt8(value & 0xFF),
        UInt8((value >> 8) & 0xFF),
        UInt8((value >> 16) & 0xFF),
        UInt8((value >> 24) & 0xFF)
    ])
}

private func crc32(_ data: Data) -> UInt32 {
    var crc: UInt32 = 0xFFFF_FFFF
    for byte in data {
        crc ^= UInt32(byte)
        for _ in 0..<8 {
            let mask: UInt32 = (crc & 1) == 1 ? 0xEDB8_8320 : 0
            crc = (crc >> 1) ^ mask
        }
    }
    return ~crc
}
