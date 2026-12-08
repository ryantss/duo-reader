import XCTest

@MainActor
final class ReaderScreenTests: XCTestCase {
    func testNextAndPreviousChangeThePage() {
        let app = XCUIApplication()
        app.launchArguments = ["--fixture", "cbz"]
        app.launch()

        let screen = app.descendants(matching: .any)["reader-screen"]
        XCTAssertTrue(screen.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Page 1 of 3"].waitForExistence(timeout: 5))
        app.buttons["reader-next"].tap()
        XCTAssertTrue(app.staticTexts["Page 2 of 3"].waitForExistence(timeout: 5))
        app.buttons["reader-previous"].tap()
        XCTAssertTrue(app.staticTexts["Page 1 of 3"].waitForExistence(timeout: 5))
    }

    func testEachFormatShowsItsFirstPage() {
        let pages = [
            ("cbz", 3),
            ("cbr", 2),
            ("cb7", 2),
            ("cbt", 4),
            ("folder", 3),
            ("pdf", 2),
            ("epub", 2),
        ]
        for (format, count) in pages {
            let app = XCUIApplication()
            app.launchArguments = ["--fixture", format]
            app.launch()
            XCTAssertTrue(app.staticTexts["Page 1 of \(count)"].waitForExistence(timeout: 8), format)
        }
    }
}
