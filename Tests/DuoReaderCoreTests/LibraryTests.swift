import DuoReaderCore
import XCTest

final class LibraryTests: XCTestCase {
    func testInsertLookupAndDuplicateIDs() throws {
        var library = Library()
        XCTAssertTrue(library.books.isEmpty)
        let id = UUID()
        let book = try makeBook(id: id, title: "Bone")
        try library.insert(book)
        XCTAssertEqual(library.book(id: id), book)
        XCTAssertThrowsError(try library.insert(book)) { error in
            XCTAssertEqual(error as? LibraryError, .duplicateBook(id))
        }
        XCTAssertThrowsError(try Library(books: [book, book])) { error in
            XCTAssertEqual(error as? LibraryError, .duplicateBook(id))
        }
        XCTAssertEqual(library.remove(id: id)?.id, id)
        XCTAssertNil(library.book(id: id))
        XCTAssertNil(library.remove(id: id))
    }

    func testSortsByTitleIgnoringCaseAndUsingNumericOrder() throws {
        let second = try makeBook(title: "chapter 10")
        let first = try makeBook(title: "Chapter 2")
        let library = try Library(books: [second, first])
        XCTAssertEqual(library.sorted(by: .title).map(\.title), ["Chapter 2", "chapter 10"])
    }

    func testSortsSeriesBeforeLooseBooksAndNumbersNaturally() throws {
        let loose = try makeBook(title: "Alpha")
        let later = try makeBook(
            title: "Late",
            series: SeriesPosition(name: "Bone", number: "10")
        )
        let earlier = try makeBook(
            title: "Early",
            series: SeriesPosition(name: "bone", number: "2")
        )
        let unnumbered = try makeBook(
            title: "Special",
            series: SeriesPosition(name: "Bone")
        )
        let library = try Library(books: [loose, later, unnumbered, earlier])
        XCTAssertEqual(
            library.sorted(by: .series).map(\.title),
            ["Early", "Late", "Special", "Alpha"]
        )
    }

    func testRecentlyReadUsesTheNewestRecordAndLeavesTheRestByTitle() throws {
        let freshID = UUID()
        let staleID = UUID()
        let unread = try makeBook(title: "Alpha")
        let fresh = try makeBook(id: freshID, title: "Fresh")
        let stale = try makeBook(id: staleID, title: "Stale")
        let library = try Library(books: [unread, stale, fresh])
        let older = Date(timeIntervalSince1970: 10)
        let newer = Date(timeIntervalSince1970: 20)
        let progress = [
            try ReadingProgress(
                bookID: freshID,
                locator: .page(page(1)),
                fraction: fraction(0.2),
                status: .reading,
                updatedAt: older
            ),
            try ReadingProgress(
                bookID: freshID,
                locator: .page(page(4)),
                fraction: fraction(0.5),
                status: .reading,
                updatedAt: newer
            ),
            try ReadingProgress(
                bookID: staleID,
                locator: .page(page(1)),
                fraction: fraction(0.1),
                status: .reading,
                updatedAt: older
            )
        ]
        XCTAssertEqual(
            library.sorted(by: .recentlyRead, progress: progress).map(\.title),
            ["Fresh", "Stale", "Alpha"]
        )
    }
}
