import XCTest

/// The chat's ＋ and a scanned pack (16 Dec): the choices open above the box without covering it, and a pack waits with
/// the message and answers on its own when nothing's typed.
final class ChatScanUITests: XCTestCase {
    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }

    func testChoicesAndAPack() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-assistant", "-uitest-chatscan"]
        app.launch()
        let open = app.buttons["openAssistant"]
        XCTAssertTrue(open.waitForExistence(timeout: 8)); open.tap()
        let box = app.descendants(matching: .any).matching(identifier: "chatBox").firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 5))

        let plus = app.buttons["Add a photo or scan a barcode"]
        XCTAssertTrue(plus.waitForExistence(timeout: 3))
        let at = plus.frame
        plus.tap()
        let scan = app.buttons["Scan a barcode"]
        XCTAssertTrue(scan.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Take a photo"].exists); XCTAssertTrue(app.buttons["Choose photos"].exists)
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertLessThanOrEqual(scan.frame.maxY, box.frame.minY, "the choices cover the box")
        let close = app.buttons["Close the choices"]
        XCTAssertEqual(close.frame.midX, at.midX, accuracy: 1); XCTAssertEqual(close.frame.midY, at.midY, accuracy: 1)
        shot(app, "chat-choices")
        close.tap()
        XCTAssertTrue(scan.waitForNonExistence(timeout: 3))

        XCTAssertTrue(app.staticTexts["Chobani Greek Yogurt Plain"].exists, "the scanned pack over the box")
        shot(app, "chat-pack")
        app.buttons["Send"].tap()   // nothing typed: a serving of it, with no AI
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "one serving (170 g)")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Remove Chobani Greek Yogurt Plain"].exists, "it went with the message")
        Thread.sleep(forTimeInterval: 0.8)
        shot(app, "chat-pack-sent")
    }
}
