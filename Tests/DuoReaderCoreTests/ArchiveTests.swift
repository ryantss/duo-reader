import CZlib
import DuoReaderCore
import XCTest

final class ArchiveTests: XCTestCase {
    func testCBZReadsPagesInNaturalOrderAndSkipsTheRest() throws {
        let archive = ZipArchive(url: fixture("mixed.cbz"), format: .cbz)
        let catalog = try catalogArchive(format: .cbz, members: archive.members())
        XCTAssertEqual(catalog.slots.map(entryName), [
            ".secret.png",
            "chapters/01/page1.png",
            "chapters/01/page2.png",
            "chapters/01/page10.png",
            "nested/ページ.jpg",
            "page1.jpg",
            "page2.jpg",
            "Page3.jpg",
            "page10.jpg",
            "photos/cover.webp",
            "photos/still.heic",
        ])
        let jpeg = try archive.contents(named: "nested/ページ.jpg")
        let png = try archive.contents(named: "chapters/01/page10.png")
        let webp = try archive.contents(named: "photos/cover.webp")
        let heic = try archive.contents(named: "photos/still.heic")
        XCTAssertEqual(Array(jpeg.prefix(3)), [0xFF, 0xD8, 0xFF])
        XCTAssertEqual(Array(png.prefix(8)), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        XCTAssertEqual(Array(webp.prefix(4)), Array("RIFF".utf8))
        XCTAssertGreaterThan(heic.count, 16)
        let names = try archive.members().map(\.name)
        XCTAssertTrue(names.contains("__MACOSX/page0.jpg"))
        XCTAssertTrue(names.contains("ComicInfo.xml"))
        XCTAssertFalse(catalog.slots.map(entryName).contains("ComicInfo.xml"))
        XCTAssertFalse(catalog.slots.map(entryName).contains("readme.txt"))
    }

    func testOpeningUsesMagicBytesRatherThanTheExtension() throws {
        let rar = fixture("screen.cbr")
        let renamed = FileManager.default.temporaryDirectory.appendingPathComponent("renamed-\(UUID().uuidString).cbz")
        try Data(contentsOf: rar).write(to: renamed)
        let opened = try ComicArchive.open(url: renamed)
        XCTAssertEqual(opened.format, .cbr)
        let catalog = try catalogArchive(format: opened.format, members: opened.members())
        XCTAssertEqual(catalog.slots.map(entryName), ["page1.jpg", "page2.jpg"])
        XCTAssertEqual(Array(try opened.contents(named: "page1.jpg").prefix(3)), [0xFF, 0xD8, 0xFF])
    }

    func testSolidRAR4AndSevenZipAndTar() throws {
        let solid = try ComicArchive.open(url: fixture("solid.cbr"))
        let solidCatalog = try catalogArchive(format: .cbr, members: solid.members())
        XCTAssertEqual(solidCatalog.slots.map(entryName), ["page1.jpg", "page2.jpg", "page3.jpg"])
        let first = try solid.contents(named: "page1.jpg")
        let third = try solid.contents(named: "page3.jpg")
        XCTAssertNotEqual(first, third)
        XCTAssertEqual(Array(third.prefix(3)), [0xFF, 0xD8, 0xFF])

        let seven = try ComicArchive.open(url: fixture("screen.cb7"))
        XCTAssertEqual(seven.format, .cb7)
        let sevenCatalog = try catalogArchive(format: .cb7, members: seven.members())
        XCTAssertEqual(sevenCatalog.slots.map(entryName), ["page1.jpg", "page2.jpg"])
        XCTAssertEqual(Array(try seven.contents(named: "page2.jpg").prefix(3)), [0xFF, 0xD8, 0xFF])

        let tar = try ComicArchive.open(url: fixture("screen.cbt"))
        let tarCatalog = try catalogArchive(format: .cbt, members: tar.members())
        XCTAssertEqual(tarCatalog.slots.map(entryName), [
            "nested/ページ.jpg",
            "page1.jpg",
            "page2.jpg",
            "page10.jpg",
        ])
        XCTAssertEqual(Array(try tar.contents(named: "page10.jpg").prefix(3)), [0xFF, 0xD8, 0xFF])
    }

    func testFixedLayoutEpubUsesSpineOrderAndReflowDoesNotOpen() throws {
        let fixed = try ComicArchive.open(url: fixture("screen.epub"))
        XCTAssertEqual(fixed.format, .epub)
        let catalog = try fixedLayoutCatalog(in: fixed)
        XCTAssertEqual(catalog.slots.map(entryName), [
            "OEBPS/images/z-last.jpg",
            "OEBPS/images/a-first.jpg",
        ])
        XCTAssertEqual(Array(try fixed.contents(named: "OEBPS/images/z-last.jpg").prefix(3)), [0xFF, 0xD8, 0xFF])

        let reflow = try ComicArchive.open(url: fixture("reflow.epub"))
        XCTAssertThrowsError(try fixedLayoutCatalog(in: reflow)) { error in
            XCTAssertEqual(error as? EpubError, .notFixedLayout(.reflowable))
        }
    }

    func testCorruptEmptyAndJunkArchives() throws {
        XCTAssertThrowsError(try ZipArchive(url: fixture("corrupt.cbz"), format: .cbz).members()) { error in
            XCTAssertEqual(error as? ArchiveError, .damaged)
        }
        let empty = ZipArchive(url: fixture("empty.zip"), format: .cbz)
        XCTAssertEqual(try empty.members().count, 0)
        XCTAssertNil(BookFormat.detect(in: try Data(contentsOf: fixture("empty.zip"))))
        let junk = try ComicArchive.open(url: fixture("junk.cbz"))
        XCTAssertThrowsError(try catalogArchive(format: .cbz, members: junk.members())) { error in
            XCTAssertEqual(error as? CatalogError, .noPages)
        }
    }

    func testEncryptedZipIsRefused() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("locked-\(UUID().uuidString).zip")
        try Data(encryptedStoredZip(name: "page.jpg", contents: Data("secret".utf8))).write(to: url)
        let archive = ZipArchive(url: url, format: .cbz)
        XCTAssertThrowsError(try archive.contents(named: "page.jpg")) { error in
            XCTAssertEqual(error as? ArchiveError, .encrypted)
        }
    }

    func testGNUBase256SizeAtUInt64MaxDoesNotTrap() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("huge-tar-\(UUID().uuidString).cbt")
        try Data(gnuTarHeader(name: "page.jpg", size: UInt64.max)).write(to: url)
        let archive = TarArchive(url: url)
        XCTAssertThrowsError(try archive.members()) { error in
            XCTAssertEqual(error as? ArchiveError, .entryTooLarge)
        }
    }

    func testRAR5DictionaryAbove64MiBIsRefused() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("huge-dict-\(UUID().uuidString).cbr")
        try Data(rar5Header(name: "page.jpg", dictionaryShift: 11)).write(to: url)
        XCTAssertEqual(try Data(contentsOf: url).count, 47)
        let archive = RarArchive(url: url)
        XCTAssertThrowsError(try archive.contents(named: "page.jpg")) { error in
            XCTAssertEqual(error as? ArchiveError, .entryTooLarge)
        }
    }

    func testTruncatedRARAndSevenZipAreDamaged() throws {
        for name in ["screen.cbr", "screen.cb7"] {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("cut-\(name)-\(UUID().uuidString)")
            let bytes = try Data(contentsOf: fixture(name)).prefix(40)
            try Data(bytes).write(to: url)
            XCTAssertThrowsError(try ComicArchive.open(url: url).members()) { error in
                XCTAssertEqual(error as? ArchiveError, .damaged)
            }
        }
    }

    func testFlippedSevenZipIsDamaged() throws {
        var bytes = try Data(contentsOf: fixture("screen.cb7"))
        bytes[bytes.count / 2] ^= 0xFF
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("flip-\(UUID().uuidString).cb7")
        try bytes.write(to: url)
        XCTAssertThrowsError(try SevenZipArchive(url: url).members()) { error in
            XCTAssertEqual(error as? ArchiveError, .damaged)
        }
    }

    func testPasswordProtectedSevenZipIsEncrypted() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("locked-\(UUID().uuidString).cb7")
        try Data(hex: encryptedSevenZip).write(to: url)
        XCTAssertThrowsError(try SevenZipArchive(url: url).members()) { error in
            XCTAssertEqual(error as? ArchiveError, .encrypted)
        }
    }

    func testSevenZipFolderOver64MiBIsRefusedBeforeUnpack() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cb7-bomb-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let archive = root.appendingPathComponent("bomb.cb7")
        for index in 0..<4 {
            let file = root.appendingPathComponent("page\(index).jpg")
            FileManager.default.createFile(atPath: file.path, contents: nil)
            let handle = try FileHandle(forWritingTo: file)
            try handle.truncate(atOffset: 20 * 1024 * 1024)
            try handle.close()
        }
        let seven = URL(fileURLWithPath: "/usr/bin/7z")
        guard FileManager.default.isExecutableFile(atPath: seven.path) else {
            XCTFail("7z is required to build the folder-cap archive")
            return
        }
        let process = Process()
        process.executableURL = seven
        process.currentDirectoryURL = root
        process.arguments = ["a", "-mx=0", "-bso0", "-y", archive.path, "page0.jpg", "page1.jpg", "page2.jpg", "page3.jpg"]
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        let started = ContinuousClock().now
        XCTAssertThrowsError(try SevenZipArchive(url: archive).contents(named: "page0.jpg")) { error in
            XCTAssertEqual(error as? ArchiveError, .entryTooLarge)
        }
        let elapsed = started.duration(to: .now)
        XCTAssertLessThan(elapsed, .seconds(15))
    }

    func testReaderMessagesStayDistinct() {
        XCTAssertEqual(readerMessage(for: ArchiveError.encrypted), "This book is protected by a password.")
        XCTAssertEqual(readerMessage(for: ArchiveError.damaged), "This book is damaged.")
        XCTAssertEqual(readerMessage(for: ArchiveError.entryTooLarge), "This book is too large to open.")
        XCTAssertEqual(readerMessage(for: ArchiveError.unreadable), "This book is not supported.")
        XCTAssertEqual(readerMessage(for: CatalogError.noPages), "This book has no pages.")
        XCTAssertEqual(readerMessage(for: EpubError.notFixedLayout(.reflowable)), "This book is not supported.")
        XCTAssertNotEqual(readerMessage(for: ArchiveError.encrypted), readerMessage(for: ArchiveError.damaged))
    }

    func testClaimedHugeEntryIsNotAllocated() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("bomb-\(UUID().uuidString).zip")
        try Data(zipClaimingHugeEntry()).write(to: url)
        XCTAssertThrowsError(try ZipArchive(url: url, format: .cbz).contents(named: "page.jpg")) { error in
            XCTAssertEqual(error as? ArchiveError, .entryTooLarge)
        }
    }
}

private func entryName(_ slot: PageSlot) -> String {
    switch slot.location {
    case .archive(let entry):
        return entry
    case .file(let ref):
        return ref.relativePath
    case .pdf(let index):
        return "pdf:\(index.value)"
    }
}

private func fixture(_ name: String) -> URL {
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures")
        .appendingPathComponent(name)
}

private func encryptedStoredZip(name: String, contents: Data) -> Data {
    var local = storedLocal(name: name, contents: contents)
    local[6] = 1
    return local + centralDirectory(name: name, contents: contents, flags: 1, localOffset: 0)
}

private func zipClaimingHugeEntry() -> Data {
    let name = Data("page.jpg".utf8)
    var local = Data([0x50, 0x4B, 0x03, 0x04])
    local.append(contentsOf: [20, 0])
    local.append(contentsOf: [0, 0])
    local.append(contentsOf: [8, 0])
    local.append(contentsOf: [0, 0, 0, 0])
    local.append(contentsOf: [0, 0, 0, 0])
    local.append(contentsOf: [4, 0, 0, 0])
    local.append(contentsOf: [0, 0, 0, 0x80])
    local.append(le16(UInt16(name.count)))
    local.append(le16(0))
    local.append(name)
    local.append(contentsOf: [0, 0, 0, 0])
    return local + centralDirectory(
        name: "page.jpg",
        contents: Data([0, 0, 0, 0]),
        flags: 0,
        method: 8,
        uncompressed: 0x8000_0000,
        localOffset: 0
    )
}

private func storedLocal(name: String, contents: Data) -> Data {
    let nameBytes = Data(name.utf8)
    var local = Data([0x50, 0x4B, 0x03, 0x04])
    local.append(contentsOf: [20, 0])
    local.append(contentsOf: [0, 0])
    local.append(contentsOf: [0, 0])
    local.append(contentsOf: [0, 0, 0, 0])
    local.append(contentsOf: [0, 0, 0, 0])
    local.append(le32(UInt32(contents.count)))
    local.append(le32(UInt32(contents.count)))
    local.append(le16(UInt16(nameBytes.count)))
    local.append(le16(0))
    local.append(nameBytes)
    local.append(contents)
    return local
}

private func centralDirectory(
    name: String,
    contents: Data,
    flags: UInt16,
    method: UInt16 = 0,
    uncompressed: UInt32? = nil,
    localOffset: UInt32
) -> Data {
    let nameBytes = Data(name.utf8)
    let size = UInt32(contents.count)
    let full = uncompressed ?? size
    var central = Data([0x50, 0x4B, 0x01, 0x02])
    central.append(contentsOf: [20, 0])
    central.append(contentsOf: [20, 0])
    central.append(le16(flags))
    central.append(le16(method))
    central.append(contentsOf: [0, 0, 0, 0])
    central.append(contentsOf: [0, 0, 0, 0])
    central.append(le32(size))
    central.append(le32(full))
    central.append(le16(UInt16(nameBytes.count)))
    central.append(le16(0))
    central.append(le16(0))
    central.append(contentsOf: [0, 0])
    central.append(contentsOf: [0, 0])
    central.append(contentsOf: [0, 0, 0, 0])
    central.append(le32(localOffset))
    central.append(nameBytes)
    let directorySize = UInt32(central.count)
    var end = Data([0x50, 0x4B, 0x05, 0x06])
    end.append(contentsOf: [0, 0])
    end.append(contentsOf: [0, 0])
    end.append(contentsOf: [1, 0])
    end.append(contentsOf: [1, 0])
    end.append(le32(directorySize))
    end.append(le32(localOffset + UInt32(30 + nameBytes.count + contents.count)))
    end.append(contentsOf: [0, 0])
    return central + end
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

private func gnuTarHeader(name: String, size: UInt64) -> Data {
    var header = Data(count: 512)
    let nameBytes = Array(name.utf8)
    header.replaceSubrange(0..<nameBytes.count, with: nameBytes)
    header[124] = 0x80
    var remaining = size
    for index in stride(from: 135, through: 125, by: -1) {
        header[index] = UInt8(remaining & 0xFF)
        remaining >>= 8
    }
    header[156] = 0x30
    for index in 148..<156 { header[index] = 0x20 }
    var sum = 0
    for byte in header { sum += Int(byte) }
    let digits = Array(String(format: "%06o", sum).utf8)
    header.replaceSubrange(148..<(148 + digits.count), with: digits)
    header[154] = 0
    header[155] = 0x20
    return header
}

private func rar5Header(name: String, dictionaryShift: Int) -> Data {
    let signature = Data([0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x01, 0x00])
    let main = rar5Block([0x01, 0x00, 0x00])
    let compInfo = dictionaryShift << 10
    var payload: [UInt8] = [
        0x02, // file header
        0x02, // data follows
        0x00, // packed size
        0x06, // unix time and crc32 are present
        0x00, // unpacked size
        0x00, // attributes
        0x00, 0x00, 0x00, 0x00, // mtime
        0x00, 0x00, 0x00, 0x00 // crc32
    ]
    payload.append(contentsOf: rar5Vint(compInfo))
    payload.append(0x00)
    let nameBytes = Array(name.utf8)
    payload.append(contentsOf: rar5Vint(nameBytes.count))
    payload.append(contentsOf: nameBytes)
    return signature + main + rar5Block(payload)
}

private func rar5Block(_ payload: [UInt8]) -> Data {
    let size = rar5Vint(payload.count)
    var hashed = Data(size)
    hashed.append(contentsOf: payload)
    let crc = hashed.withUnsafeBytes { buffer in
        comic_crc32(buffer.bindMemory(to: UInt8.self).baseAddress, buffer.count)
    }
    return le32(crc) + hashed
}

private func rar5Vint(_ value: Int) -> [UInt8] {
    var remaining = value
    var bytes: [UInt8] = []
    repeat {
        var byte = UInt8(remaining & 0x7F)
        remaining >>= 7
        if remaining != 0 { byte |= 0x80 }
        bytes.append(byte)
    } while remaining != 0
    return bytes
}

private let encryptedSevenZip = "377abcaf271c0004ba48b2c280000000000000002e00000000000000b48b8c33cfec6d80b02ab9eef2249a9f19adb1397966172e12a03f03e1963e766683598ae742ebfe616da3b2a5b0ea9f7a019dfce2839c92a3cda30350c4de735ca7372b6b4d78a122050dc669c542c2c0bf665e63b7efa7a2d87708b4cd6caba4f106aa8d2c56709c53ea74b47faec5113802d989947fc5104c4d5d932bd269652751c617061001097000070b0100012406f1070112530f6caadf82988d61e0f602b1e72a55533f0c6a0a01f201d0140000"

private extension Data {
    init(hex: String) {
        var data = Data()
        var byte: UInt8 = 0
        var high = true
        for character in hex {
            let value: UInt8
            switch character {
            case "0"..."9": value = UInt8(character.asciiValue! - 48)
            case "a"..."f": value = UInt8(character.asciiValue! - 87)
            case "A"..."F": value = UInt8(character.asciiValue! - 55)
            default: continue
            }
            if high {
                byte = value << 4
            } else {
                byte |= value
                data.append(byte)
            }
            high.toggle()
        }
        self = data
    }
}
