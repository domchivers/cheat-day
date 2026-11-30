import XCTest

/// The video editor on made-up clips (ClipsHarness, 30 Nov): its tool row with half a tool showing at the edge, and the
/// Add music sheet at rest and grown once its list is scrolled.
final class EditorToolsUITests: XCTestCase {
    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }

    func testToolRowAndSongSheet() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-clips"]
        app.launch()
        let text = app.buttons["Text"]
        guard text.waitForExistence(timeout: 40) else { return XCTFail("the editor's tool row never showed") }
        Thread.sleep(forTimeInterval: 1.5)
        shot(app, "editor-tools")

        // Music sits past the edge: swipe the row along to it
        let music = app.buttons["Music"]
        var tries = 0
        while !(music.exists && music.isHittable), tries < 3 {
            text.swipeLeft()
            tries += 1
            Thread.sleep(forTimeInterval: 0.6)
        }
        guard music.isHittable else { return XCTFail("couldn't reach Music in the tool row") }
        shot(app, "editor-tools-swiped")
        music.tap()

        let search = app.textFields["Search songs"]
        guard search.waitForExistence(timeout: 10) else { return XCTFail("the Add music sheet didn't open") }
        Thread.sleep(forTimeInterval: 2)
        shot(app, "editor-songs")
        let restTop = search.frame.minY

        // scroll the list: the sheet grows, the search rises
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: search.frame.maxY + 150))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: search.frame.maxY + 40))
        from.press(forDuration: 0.05, thenDragTo: to)
        Thread.sleep(forTimeInterval: 1.2)
        shot(app, "editor-songs-tall")
        XCTAssertLessThan(search.frame.minY, restTop - 100, "the songs sheet didn't grow when its list was scrolled")
    }
}
