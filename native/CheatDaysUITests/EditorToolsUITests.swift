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
        // (now and then the first launch comes up on sign-in, as if without its argument, as FeedScrollUITests
        // has seen since 1.4.9; 1.4.97 here too: launched again, and said in the log)
        if !text.waitForExistence(timeout: 25), app.buttons["Sign in"].exists {
            print("EditorToolsUITests: came up on sign-in without -uitest-clips; launching again")
            app.terminate()
            app.launch()
        }
        guard text.waitForExistence(timeout: 40) else { return XCTFail("the editor's tool row never showed") }
        Thread.sleep(forTimeInterval: 1.5)
        shot(app, "editor-tools")

        // Music sits past the edge: swipe the row along to it
        let music = app.buttons["Music"]
        // (asked only once it's on the screen: off it, 1.4.97's isHittable threw instead of saying no)
        // (swiped by where the row is, not on Text: once it's gone off the screen, a swipe on it can't be made)
        let rowY: CGFloat = text.frame.midY
        let origin: XCUICoordinate = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
        var tries = 0
        while !music.exists || music.frame.maxX > app.frame.maxX, tries < 4 {
            origin.withOffset(CGVector(dx: app.frame.maxX - 40, dy: rowY))
                .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: 60, dy: rowY)))
            tries += 1
            Thread.sleep(forTimeInterval: 0.6)
        }
        guard music.exists, music.frame.maxX <= app.frame.maxX else { return XCTFail("couldn't bring Music on to the screen") }
        // once swiped, the row runs to the left edge too (30 Nov: both edges)
        let leftmost: CGFloat = app.buttons.allElementsBoundByIndex
            .filter { (b: XCUIElement) -> Bool in abs(b.frame.midY - music.frame.midY) < 10 && b.frame.width > 40 }
            .map { (b: XCUIElement) -> CGFloat in b.frame.minX }.min() ?? 0
        XCTAssertLessThan(leftmost, 1, "swiped along, the tool row stops short of the screen's left edge")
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
