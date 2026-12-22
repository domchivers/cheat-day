import XCTest

/// The shared-meal card (22 Dec): the food cards' own rows, a tick for each dish had, its amount changed with a tap,
/// and Add what I've had beside Add all.
final class MealCardUITests: XCTestCase {
    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }

    func testTickChangeAndAdd() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-assistant", "-uitest-mealrun"]
        app.launch()
        let open = app.buttons["openAssistant"]
        // (as ChatScanUITests: the first launch now and then comes up on sign-in, as if without its arguments)
        if !open.waitForExistence(timeout: 10), app.buttons["Sign in"].exists {
            print("MealCardUITests: came up on sign-in without -uitest-assistant; launching again")
            app.terminate()
            app.launch()
        }
        XCTAssertTrue(open.waitForExistence(timeout: 15)); open.tap()
        let all = app.buttons["Add all"]
        guard all.waitForExistence(timeout: 8) else {
            return XCTFail("no meal card; the screen: \(String(app.debugDescription.prefix(6000)))")
        }
        XCTAssertTrue(app.staticTexts["Banquet"].exists)
        XCTAssertTrue(app.staticTexts["Have next, in this order"].exists || app.staticTexts["HAVE NEXT, IN THIS ORDER"].exists)
        shot(app, "meal-card-before")
        // three shumai where the plan said two
        app.buttons["Chicken shumai, 2 pieces"].tap()
        let more = app.buttons["Bigger"]
        XCTAssertTrue(more.waitForExistence(timeout: 3), "no − and + under the amount")
        more.tap()
        XCTAssertTrue(app.buttons["Chicken shumai, 3 pieces"].waitForExistence(timeout: 3), "the amount didn't go to 3 pieces")
        XCTAssertTrue(app.staticTexts["180 kcal · P 14g"].exists, "its numbers didn't follow")
        shot(app, "meal-card-amount")
        // the barramundi, had
        app.buttons["mealNext-0"].tap()
        let mine = app.buttons["Add what I've had"]
        XCTAssertTrue(mine.waitForExistence(timeout: 3), "ticking one didn't bring Add what I've had")
        XCTAssertTrue(app.buttons["mealHad-0"].exists)
        XCTAssertTrue(all.exists, "Add all went")
        shot(app, "meal-card-during")
        mine.tap()
        XCTAssertTrue(app.buttons["Added"].waitForExistence(timeout: 5), "the button didn't turn to Added")
        shot(app, "meal-card-added")
    }
}
