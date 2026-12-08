import DuoReaderCore
import Foundation
import XCTest

func fileRef(_ path: String, file: StaticString = #filePath, line: UInt = #line) -> FileRef {
    guard let fileRef = FileRef(path) else {
        XCTFail("bad fixture path \(path)", file: file, line: line)
        preconditionFailure("bad fixture path")
    }
    return fileRef
}

func makeBook(
    id: UUID = UUID(),
    title: String = "Example",
    series: SeriesPosition? = nil,
    authors: [String] = [],
    format: BookFormat = .cbz,
    kind: BookKind = .comic,
    path: String = "books/example.cbz",
    readingDirection: ReadingDirection = .ltr,
    drm: DRMState = .none
) throws -> Book {
    try Book(
        id: id,
        title: title,
        series: series,
        authors: authors,
        format: format,
        kind: kind,
        file: fileRef(path),
        readingDirection: readingDirection,
        drm: drm
    )
}

func fraction(_ value: Double, file: StaticString = #filePath, line: UInt = #line) -> ReadingFraction {
    guard let fraction = ReadingFraction(value) else {
        XCTFail("bad fraction \(value)", file: file, line: line)
        preconditionFailure("bad fraction")
    }
    return fraction
}

func page(_ index: Int, file: StaticString = #filePath, line: UInt = #line) -> PageIndex {
    guard let page = PageIndex(index) else {
        XCTFail("bad page \(index)", file: file, line: line)
        preconditionFailure("bad page")
    }
    return page
}

func storedZip(name: String, contents: Data) -> Data {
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

func storedZip(name: String, contents: Data, compression: UInt16) -> Data {
    let nameBytes = Data(name.utf8)
    var local = Data([0x50, 0x4B, 0x03, 0x04])
    local.append(contentsOf: [20, 0])
    local.append(contentsOf: [0, 0])
    local.append(le16(compression))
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

/// PalmDB with `recordCount` entries (300 or more by default) so record 0 starts
/// after the record list, well past a 512-byte prefix.
func makeMOBI(version: UInt32?, encryption: UInt16, recordCount: Int = 320, exth121: Bool = false) -> Data {
    precondition(recordCount >= 1 && recordCount <= Int(UInt16.max))
    let listStart = 78
    let recordOffset = listStart + recordCount * 8
    let mobiHeaderLength = 232
    let exthBytes = exth121 ? 12 + 12 : 0
    let contentLength = 16 + mobiHeaderLength + exthBytes
    var data = Data(count: recordOffset + contentLength)
    for (index, byte) in Data("BOOKMOBI".utf8).enumerated() {
        data[60 + index] = byte
    }
    data[76] = UInt8((recordCount >> 8) & 0xFF)
    data[77] = UInt8(recordCount & 0xFF)
    for index in 0..<recordCount {
        let entry = listStart + index * 8
        let offset = UInt32(index == 0 ? recordOffset : recordOffset + contentLength)
        data[entry] = UInt8((offset >> 24) & 0xFF)
        data[entry + 1] = UInt8((offset >> 16) & 0xFF)
        data[entry + 2] = UInt8((offset >> 8) & 0xFF)
        data[entry + 3] = UInt8(offset & 0xFF)
    }
    data[recordOffset + 12] = UInt8(encryption >> 8)
    data[recordOffset + 13] = UInt8(encryption & 0xFF)
    if let version {
        for (index, byte) in Data("MOBI".utf8).enumerated() {
            data[recordOffset + 16 + index] = byte
        }
        let headerLength = UInt32(mobiHeaderLength)
        data[recordOffset + 20] = UInt8((headerLength >> 24) & 0xFF)
        data[recordOffset + 21] = UInt8((headerLength >> 16) & 0xFF)
        data[recordOffset + 22] = UInt8((headerLength >> 8) & 0xFF)
        data[recordOffset + 23] = UInt8(headerLength & 0xFF)
        data[recordOffset + 36] = UInt8((version >> 24) & 0xFF)
        data[recordOffset + 37] = UInt8((version >> 16) & 0xFF)
        data[recordOffset + 38] = UInt8((version >> 8) & 0xFF)
        data[recordOffset + 39] = UInt8(version & 0xFF)
    }
    if exth121 {
        let exth = recordOffset + 16 + mobiHeaderLength
        for (index, byte) in Data("EXTH".utf8).enumerated() {
            data[exth + index] = byte
        }
        let exthLength = UInt32(exthBytes)
        data[exth + 4] = UInt8((exthLength >> 24) & 0xFF)
        data[exth + 5] = UInt8((exthLength >> 16) & 0xFF)
        data[exth + 6] = UInt8((exthLength >> 8) & 0xFF)
        data[exth + 7] = UInt8(exthLength & 0xFF)
        data[exth + 11] = 1
        data[exth + 12] = 0
        data[exth + 13] = 0
        data[exth + 14] = 0
        data[exth + 15] = 121
        data[exth + 19] = 12
    }
    return data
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

struct FixedPageSource: PageSource {
    let pages: [PageInfo]

    var pageCount: Int { pages.count }

    func pageInfo(at index: Int) async throws -> PageInfo {
        guard pages.indices.contains(index) else {
            throw PageSourceError.outOfRange(index: index, pageCount: pages.count)
        }
        return pages[index]
    }
}

func samplePage(index: Int, role: PageRole = .page) -> PageInfo {
    PageInfo(
        index: page(index),
        pixelSize: PixelSize(width: 1000, height: 1500)!,
        role: role
    )
}
