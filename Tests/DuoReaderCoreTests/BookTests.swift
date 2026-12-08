import DuoReaderCore
import XCTest

final class BookTests: XCTestCase {
    func testTrimsTitleAndAuthors() throws {
        let book = try makeBook(title: "  Bone  ", authors: [" Jeff Smith "])
        XCTAssertEqual(book.title, "Bone")
        XCTAssertEqual(book.authors, ["Jeff Smith"])
        XCTAssertEqual(book.kind, .comic)
        XCTAssertEqual(book.drm, .none)
    }

    func testRejectsEmptyTitleAuthorAndIllegalKind() {
        XCTAssertThrowsError(try makeBook(title: "   ")) { error in
            XCTAssertEqual(error as? BookError, .emptyTitle)
        }
        XCTAssertThrowsError(try makeBook(authors: [" "])) { error in
            XCTAssertEqual(error as? BookError, .emptyAuthor)
        }
        XCTAssertThrowsError(try makeBook(format: .cbz, kind: .text)) { error in
            XCTAssertEqual(error as? BookError, .kindNotAllowed(.text, .cbz))
        }
        XCTAssertThrowsError(try makeBook(format: .mobi, kind: .comic, path: "books/a.mobi")) { error in
            XCTAssertEqual(error as? BookError, .kindNotAllowed(.comic, .mobi))
        }
    }

    func testFileRefStaysInsideAppStorage() {
        XCTAssertEqual(FileRef("books/a.cbz")?.relativePath, "books/a.cbz")
        XCTAssertNil(FileRef(""))
        XCTAssertNil(FileRef("/tmp/a.cbz"))
        XCTAssertNil(FileRef("~/a.cbz"))
        XCTAssertNil(FileRef("books/../secrets"))
        XCTAssertNil(FileRef("books//a.cbz"))
    }

    func testSeriesPositionRejectsBlankFields() {
        XCTAssertEqual(SeriesPosition(name: " Bone ", number: " 1 ")?.name, "Bone")
        XCTAssertEqual(SeriesPosition(name: " Bone ", number: " 1 ")?.number, "1")
        XCTAssertNil(SeriesPosition(name: "  "))
        XCTAssertNil(SeriesPosition(name: "Bone", number: " "))
    }

    func testProtectedBookRefusesToOpen() throws {
        let book = try makeBook(drm: .protected)
        let source = FixedPageSource(pages: [samplePage(index: 0)])
        XCTAssertThrowsError(try book.open(pages: source)) { error in
            XCTAssertEqual(error as? BookOpenError, .protected)
        }
    }

    func testTextBookIsNotAPageSource() throws {
        let book = try makeBook(format: .epub, kind: .text, path: "books/a.epub")
        XCTAssertThrowsError(try book.open(pages: FixedPageSource(pages: []))) { error in
            XCTAssertEqual(error as? BookOpenError, .notPaged)
        }
    }

    func testClearComicOpensItsPages() async throws {
        let book = try makeBook()
        let source = FixedPageSource(pages: [samplePage(index: 0, role: .cover)])
        let opened = try book.open(pages: source)
        let info = try await opened.pageInfo(at: 0)
        XCTAssertEqual(opened.pageCount, 1)
        XCTAssertEqual(info.role, .cover)
    }

    func testDetectedProtectedMOBICannotOpen() throws {
        let detection = try XCTUnwrap(BookFormat.detect(in: makeMOBI(version: 6, encryption: 2)))
        let book = try Book(
            title: "Locked",
            format: detection.format,
            kind: .text,
            file: fileRef("books/locked.mobi"),
            drm: try XCTUnwrap(detection.drm)
        )
        XCTAssertThrowsError(try book.open(pages: FixedPageSource(pages: []))) { error in
            XCTAssertEqual(error as? BookOpenError, .protected)
        }
    }
}
