import DuoReaderCore
import XCTest

final class BookFormatTests: XCTestCase {
    func testPDFIsDetectedFromHeaderNotFromAName() {
        let detection = BookFormat.detect(in: Data("%PDF-1.7\n".utf8))
        XCTAssertEqual(detection, FormatDetection(format: .pdf, drm: DRMState.none))
    }

    func testShortPDFMarkerIsNotAPDF() {
        XCTAssertNil(BookFormat.detect(in: Data("%PD".utf8)))
    }

    func testRAR4AndRAR5AreCBR() {
        let rar4 = Data([0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x00])
        let rar5 = Data([0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x01, 0x00])
        XCTAssertEqual(BookFormat.detect(in: rar4)?.format, .cbr)
        XCTAssertEqual(BookFormat.detect(in: rar5)?.format, .cbr)
    }

    func testSevenZipIsCB7() {
        let bytes = Data([0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C])
        XCTAssertEqual(BookFormat.detect(in: bytes)?.format, .cb7)
    }

    func testZipOfImagesIsCBZ() {
        let bytes = storedZip(name: "page1.jpg", contents: Data("jpeg".utf8))
        XCTAssertEqual(BookFormat.detect(in: bytes), FormatDetection(format: .cbz, drm: DRMState.none))
    }

    func testEmptyZipIsNotCBZ() {
        let bytes = Data([0x50, 0x4B, 0x05, 0x06, 0, 0, 0, 0])
        XCTAssertNil(BookFormat.detect(in: bytes))
    }

    func testZipWithoutAnImageIsNotCBZ() {
        let bytes = storedZip(name: "readme.txt", contents: Data("hello".utf8))
        XCTAssertNil(BookFormat.detect(in: bytes))
    }

    func testDocxIsNotCBZEvenWhenItContainsAnImage() {
        let bytes = storedZip(name: "[Content_Types].xml", contents: Data("types".utf8))
            + storedZip(name: "word/media/image1.png", contents: Data("png".utf8))
        XCTAssertNil(BookFormat.detect(in: bytes))
    }

    func testStoredMimetypeZipIsEPUB() {
        let bytes = storedZip(name: "mimetype", contents: Data("application/epub+zip".utf8))
        XCTAssertEqual(BookFormat.detect(in: bytes)?.format, .epub)
    }

    func testDeflatedMimetypeIsNotTreatedAsEPUB() {
        let bytes = storedZip(
            name: "mimetype",
            contents: Data("application/epub+zip".utf8),
            compression: 8
        )
        XCTAssertNil(BookFormat.detect(in: bytes))
    }

    func testUSTARAtTheTarOffsetIsCBT() {
        var bytes = Data(count: 262)
        for (index, byte) in Data("ustar".utf8).enumerated() {
            bytes[257 + index] = byte
        }
        XCTAssertEqual(BookFormat.detect(in: bytes)?.format, .cbt)
    }

    func testUSTARAtTheStartIsNotCBT() {
        XCTAssertNil(BookFormat.detect(in: Data("ustar".utf8)))
    }

    func testClassicMOBIAndKF8AndEncryption() {
        let classic = makeMOBI(version: 6, encryption: 0)
        XCTAssertGreaterThan(classic.count, 512)
        XCTAssertLessThanOrEqual(classic.count, BookFormat.detectionPrefixLength)
        XCTAssertEqual(
            BookFormat.detect(in: Data(classic.prefix(BookFormat.detectionPrefixLength))),
            FormatDetection(format: .mobi, drm: DRMState.none)
        )
        XCTAssertEqual(
            BookFormat.detect(in: Data(classic.prefix(512))),
            FormatDetection(format: .mobi, drm: nil)
        )

        let kf8 = makeMOBI(version: 8, encryption: 0)
        XCTAssertEqual(
            BookFormat.detect(in: Data(kf8.prefix(BookFormat.detectionPrefixLength))),
            FormatDetection(format: .azw3, drm: DRMState.none)
        )
        XCTAssertNotEqual(BookFormat.detect(in: Data(kf8.prefix(512)))?.format, .azw3)

        let boundary = makeMOBI(version: 6, encryption: 0, exth121: true)
        XCTAssertEqual(BookFormat.detect(in: boundary), FormatDetection(format: .azw3, drm: DRMState.none))

        let locked = makeMOBI(version: 6, encryption: 2)
        XCTAssertEqual(BookFormat.detect(in: locked), FormatDetection(format: .mobi, drm: .protected))
    }

    func testShortMOBIHeaderDoesNotClaimTheFileIsClear() {
        var bytes = Data(count: 68)
        for (index, byte) in Data("BOOKMOBI".utf8).enumerated() {
            bytes[60 + index] = byte
        }
        XCTAssertEqual(BookFormat.detect(in: bytes), FormatDetection(format: .mobi, drm: nil))
    }

    func testImageBytesAndEmptyBytesAreNotBooks() {
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        XCTAssertNil(BookFormat.detect(in: png))
        XCTAssertNil(BookFormat.detect(in: Data([0xFF, 0xD8, 0xFF])))
        XCTAssertNil(BookFormat.detect(in: Data()))
    }

    func testMagicInsideTheFileDoesNotCount() {
        var bytes = Data(count: 100)
        bytes.append(Data("%PDF-1.7".utf8))
        XCTAssertNil(BookFormat.detect(in: bytes))
    }

    func testAllowedKindsMatchTheContainer() {
        XCTAssertEqual(BookFormat.cbz.allowedKinds, [.comic])
        XCTAssertEqual(BookFormat.mobi.allowedKinds, [.text])
        XCTAssertEqual(BookFormat.epub.allowedKinds, [.comic, .text])
        XCTAssertEqual(BookFormat.pdf.allowedKinds, [.comic, .text])
        XCTAssertFalse(BookFormat.allCases.contains { $0.allowedKinds.isEmpty })
    }
}
