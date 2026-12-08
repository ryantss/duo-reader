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
        XCTAssertEqual(sevenCatalog.slots.map(entryName).sorted(), ["page1.jpg", "page2.jpg"])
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
