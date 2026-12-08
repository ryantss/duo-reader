import XCTest

@MainActor
final class LibraryScreenTests: XCTestCase {
    func testEmptyLibrary() {
        let app = XCUIApplication()
        app.launch()

        let screen = app.descendants(matching: .any)["library-screen"]
        XCTAssertTrue(screen.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["No books yet"].exists)
        XCTAssertTrue(app.staticTexts["Library"].exists || app.navigationBars["Library"].exists)
    }
}
