import XCTest

/// The recipe book's search box from the All page (22 Dec): the keyboard came up over it, so what was typed couldn't be
/// seen. What's above the box steps aside now, and comes back when the search is over.
/// Needs the simulator's software keyboard (I/O > Keyboard > Connect Hardware Keyboard off).
final class RecipeSearchUITests: XCTestCase {
    func testTheBoxStaysAboveTheKeyboard() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-booksearch"]
        app.launch()
        let box = app.textFields["recipeSearchAll"]
        XCTAssertTrue(box.waitForExistence(timeout: 15))
        for _ in 0..<4 where !box.isHittable { app.swipeUp() }
        box.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "no keyboard came up")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertLessThan(box.frame.maxY, app.keyboards.firstMatch.frame.minY, "the search box is under the keyboard")
        XCTAssertGreaterThan(box.frame.minY, 40, "the search box went off the top")
        shot(app, "recipe-search-open")

        box.typeText("披萨")
        XCTAssertTrue(app.staticTexts["Pizza toast"].waitForExistence(timeout: 8), "披萨 didn't find a pizza")
        XCTAssertLessThan(box.frame.maxY, app.keyboards.firstMatch.frame.minY, "the search box is under the keyboard once it's typed in")
        shot(app, "recipe-search-chinese")
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }
}
