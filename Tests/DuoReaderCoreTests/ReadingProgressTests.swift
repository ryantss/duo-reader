import DuoReaderCore
import XCTest

final class ReadingProgressTests: XCTestCase {
    func testFractionBounds() {
        XCTAssertEqual(ReadingFraction(0)?.value, 0)
        XCTAssertEqual(ReadingFraction(1)?.value, 1)
        XCTAssertEqual(ReadingFraction(-0)?.value, 0)
        XCTAssertNil(ReadingFraction(-0.01))
        XCTAssertNil(ReadingFraction(1.01))
        XCTAssertNil(ReadingFraction(.nan))
        XCTAssertNil(ReadingFraction(.infinity))
    }

    func testTextPositionRejectsABlankHref() {
        let start = fraction(0)
        XCTAssertEqual(TextPosition(href: "  chap.xhtml ", progression: start)?.href, "chap.xhtml")
        XCTAssertNil(TextPosition(href: " ", progression: start))
    }

    func testStatusMustMatchTheFractionAndTheStart() throws {
        let id = UUID()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let unread = try ReadingProgress(
            bookID: id,
            locator: .page(page(0)),
            fraction: fraction(0),
            status: .unread,
            updatedAt: now
        )
        XCTAssertEqual(unread.status, .unread)

        XCTAssertThrowsError(
            try ReadingProgress(
                bookID: id,
                locator: .page(page(3)),
                fraction: fraction(0),
                status: .unread,
                updatedAt: now
            )
        ) { error in
            XCTAssertEqual(error as? ReadingProgressError, .unreadHasProgress)
        }

        XCTAssertThrowsError(
            try ReadingProgress(
                bookID: id,
                locator: .page(page(1)),
                fraction: fraction(1),
                status: .reading,
                updatedAt: now
            )
        ) { error in
            XCTAssertEqual(error as? ReadingProgressError, .readingMarkedComplete)
        }

        let finished = try ReadingProgress(
            bookID: id,
            locator: .text(try XCTUnwrap(TextPosition(href: "end", progression: fraction(1)))),
            fraction: fraction(1),
            status: .finished,
            updatedAt: now
        )
        XCTAssertEqual(finished.fraction.value, 1)

        XCTAssertThrowsError(
            try ReadingProgress(
                bookID: id,
                locator: .page(page(1)),
                fraction: fraction(0.4),
                status: .finished,
                updatedAt: now
            )
        ) { error in
            XCTAssertEqual(error as? ReadingProgressError, .finishedWhileIncomplete)
        }
    }
}
