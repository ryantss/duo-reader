import DuoReaderCore
import XCTest

final class PageSourceTests: XCTestCase {
    func testPageInfoAndOutOfRange() async throws {
        let source = FixedPageSource(pages: [
            samplePage(index: 0, role: .cover),
            samplePage(index: 1)
        ])
        let first = try await source.pageInfo(at: 0)
        XCTAssertEqual(first.index, page(0))
        XCTAssertEqual(first.pixelSize.width, 1000)
        XCTAssertEqual(source.pageCount, 2)

        do {
            _ = try await source.pageInfo(at: 2)
            XCTFail("expected out of range")
        } catch let error as PageSourceError {
            XCTAssertEqual(error, .outOfRange(index: 2, pageCount: 2))
        }

        do {
            _ = try await source.pageInfo(at: -1)
            XCTFail("expected out of range")
        } catch let error as PageSourceError {
            XCTAssertEqual(error, .outOfRange(index: -1, pageCount: 2))
        }
    }

    func testPixelSizeAndPageIndexRejectIllegalValues() {
        XCTAssertNil(PixelSize(width: 0, height: 10))
        XCTAssertNil(PixelSize(width: 10, height: -1))
        XCTAssertNil(PageIndex(-1))
        XCTAssertEqual(PageIndex(0)?.value, 0)
    }
}
