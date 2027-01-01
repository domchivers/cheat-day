import XCTest

/// A change to the daily calories asked for in the chat (22 Dec): the week's card shows under the answer, and its one
/// button makes the change. 1.5.59 shipped the card unseen, and a chat came back with the words and no card.
final class CaloriesCardUITests: XCTestCase {
    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }

    func testTheCardShowsAndChanges() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-assistant", "-uitest-calories"]
        app.launch()
        let open = app.buttons["openAssistant"]
        // (as ChatScanUITests: the first launch now and then comes up on sign-in, as if without its arguments)
        if !open.waitForExistence(timeout: 10), app.buttons["Sign in"].exists {
            print("CaloriesCardUITests: came up on sign-in without -uitest-assistant; launching again")
            app.terminate()
            app.launch()
        }
        XCTAssertTrue(open.waitForExistence(timeout: 15)); open.tap()
        let change = app.buttons["Every week"]
        guard change.waitForExistence(timeout: 8) else {
            return XCTFail("no calories card; the screen: \(String(app.debugDescription.prefix(6000)))")
        }
        XCTAssertTrue(app.staticTexts["Your daily calories"].exists)
        XCTAssertTrue(app.buttons["Just this week"].exists, "the card has no Just this week")
        shot(app, "calories-card")
        change.tap()
        XCTAssertTrue(app.buttons["Changed"].waitForExistence(timeout: 5), "the button didn't turn to Changed")
        XCTAssertTrue(app.staticTexts["Your daily calories"].exists, "the card went once the change was made")
        shot(app, "calories-changed")
    }
}
