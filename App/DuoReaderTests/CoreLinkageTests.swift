import DuoReaderCore
import XCTest

final class CoreLinkageTests: XCTestCase {
    func testAppLinksAnEmptyLibrary() {
        let library = Library()
        XCTAssertTrue(library.books.isEmpty)
    }
}
