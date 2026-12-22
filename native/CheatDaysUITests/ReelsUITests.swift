import XCTest

/// The reels viewer on made-up clips (ReelsHarness, 29 Nov): opened over a tab bar as the Profile opens it, pinched
/// clear and back, swiped right to leave. Its screenshots are the ones to look at for anything showing through at the
/// top or bottom (1.4.87). The clips are 20 seconds, so a reel that started again shows as its time going back.
final class ReelsUITests: XCTestCase {
    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }

    /// Seconds into the reel, from the line along the bottom ("0:07 of 0:20"); nil if it isn't showing.
    private func seconds(_ app: XCUIApplication) -> Int? {
        let bar = app.descendants(matching: .any)["How far through"]
        guard bar.exists, let v = bar.value as? String, let clock = v.split(separator: " ").first else { return nil }
        let parts = clock.split(separator: ":").compactMap { Int($0) }
        return parts.count == 2 ? parts[0] * 60 + parts[1] : nil
    }

    func testReelsPinchClearAndSwipeBack() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-reels"]
        app.launch()
        let open = app.buttons["openReels"]
        guard open.waitForExistence(timeout: 30) else {
            return XCTFail("no Open reels; the screen: \(String(app.debugDescription.prefix(4000)))")
        }
        open.tap()

        let comment = app.buttons["Add a comment…"]
        XCTAssertTrue(comment.waitForExistence(timeout: 10), "the reel's comment bar didn't show")
        Thread.sleep(forTimeInterval: 4)
        shot(app, "reels-open")
        let before = seconds(app)
        XCTAssertNotNil(before, "no time on the line along the bottom")

        // pinched clear: only the comment bar and line stay, with the button to bring the rest back
        app.pinch(withScale: 2.5, velocity: 4)
        let back = app.buttons["Bring everything back"]
        XCTAssertTrue(back.waitForExistence(timeout: 5), "pinching didn't clear the screen")
        XCTAssertTrue(comment.exists, "the comment bar went when pinched clear (Instagram keeps it)")
        Thread.sleep(forTimeInterval: 1)
        shot(app, "reels-pinched-clear")
        if let b = before, let after = seconds(app) {
            XCTAssertGreaterThanOrEqual(after, b, "the reel started again when pinched clear (\(b)s, then \(after)s)")
        }

        // pinched bigger again: back out of it (29 Nov, the owner)
        app.pinch(withScale: 2.5, velocity: 4)
        XCTAssertTrue(app.buttons["Back"].waitForExistence(timeout: 5), "pinching again didn't bring the reel's buttons back")
        // and cleared again, then the button brings them back
        app.pinch(withScale: 2.5, velocity: 4)
        XCTAssertTrue(back.waitForExistence(timeout: 5), "the second pinch didn't clear the screen")
        back.tap()
        XCTAssertTrue(app.buttons["Back"].waitForExistence(timeout: 5), "the reel's buttons didn't come back")
        if let b = before, let after = seconds(app) {
            XCTAssertGreaterThanOrEqual(after, b, "the reel started again when brought back (\(b)s, then \(after)s)")
        }

        // swiped right from the middle: the reel leaves as a card, back to the Profile
        let mid = app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.45))
        mid.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)))
        XCTAssertTrue(open.waitForExistence(timeout: 5), "swiping right didn't leave the reels")
        XCTAssertFalse(comment.exists, "a reel was left on the screen after swiping back")
        shot(app, "reels-swiped-back")
    }

    /// Scrubbing the line from a finger landing a little above it (30 Nov, the owner: hard to scrub, the swipe back took
    /// it half the time): the reel stays, and plays on from where the finger let go.
    func testReelsScrubFromAboveTheLine() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-reels"]
        app.launch()
        let open = app.buttons["openReels"]
        // (as ChatScanUITests: the first launch now and then comes up on sign-in, as if without its arguments)
        if !open.waitForExistence(timeout: 10), app.buttons["Sign in"].exists {
            print("ReelsUITests: came up on sign-in without -uitest-reels; launching again")
            app.terminate()
            app.launch()
        }
        guard open.waitForExistence(timeout: 30) else { return XCTFail("no Open reels; the screen: \(String(app.debugDescription.prefix(3000)))") }
        open.tap()
        let comment = app.buttons["Add a comment…"]
        XCTAssertTrue(comment.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 2)
        let bar = app.descendants(matching: .any)["How far through"]
        XCTAssertTrue(bar.exists, "no line along the bottom")
        let before = seconds(app) ?? 0
        // the line is 9 points up from the bottom of its place; 28 up is outside where it used to catch a finger
        let f = bar.frame, origin = app.coordinate(withNormalizedOffset: .zero)
        let start = origin.withOffset(CGVector(dx: f.minX + f.width * 0.1, dy: f.maxY - 28))
        let end = origin.withOffset(CGVector(dx: f.minX + f.width * 0.85, dy: f.maxY - 28))
        start.press(forDuration: 0.05, thenDragTo: end)
        Thread.sleep(forTimeInterval: 1)
        shot(app, "reels-scrubbed")
        XCTAssertTrue(comment.exists, "the reel went: the swipe back took the scrub")
        XCTAssertFalse(open.isHittable, "back on the Profile: the swipe back took the scrub")
        if let after = seconds(app) {
            XCTAssertGreaterThanOrEqual(after, 12, "scrubbing to 85% didn't move the reel on (\(before)s before, \(after)s after)")
        } else { XCTFail("no time on the line after scrubbing") }
    }

    /// Swiped up to the second reel and down again: each lands whole on its page, not part way between two.
    func testReelsPageWhole() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-reels"]
        app.launch()
        let open = app.buttons["openReels"]
        // (as ChatScanUITests: the first launch now and then comes up on sign-in, as if without its arguments)
        if !open.waitForExistence(timeout: 10), app.buttons["Sign in"].exists {
            print("ReelsUITests: came up on sign-in without -uitest-reels; launching again")
            app.terminate()
            app.launch()
        }
        guard open.waitForExistence(timeout: 30) else { return XCTFail("no Open reels; the screen: \(String(app.debugDescription.prefix(3000)))") }
        open.tap()
        XCTAssertTrue(app.buttons["Add a comment…"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 2)
        app.swipeUp(velocity: .fast)
        Thread.sleep(forTimeInterval: 2)
        shot(app, "reels-second")
        let bars = app.buttons.matching(identifier: "Add a comment…").allElementsBoundByIndex.filter { $0.isHittable }
        XCTAssertEqual(bars.count, 1, "not one whole reel on the screen after swiping up")
        if let bar = bars.first {
            XCTAssertGreaterThan(bar.frame.maxY, app.frame.height - 60, "the comment bar isn't at the bottom: the page stopped part way")
        }
    }

    /// Opened on a reel that isn't the first (10 Dec, the owner on 1.5.44: the second reel tapped, the first one's
    /// page came up frozen with the second's sound). The reel tapped is the one on screen, and it's playing.
    func testReelsOpenOnTheOneTapped() {
        for (button, caption, other) in [("openReel1", "Test reel 1", "Test reel 0"), ("openReel3", "Test reel 3", "Test reel 2")] {
            let app = XCUIApplication()
            app.launchArguments = ["-uitest-reels"]
            app.launch()
            let open = app.buttons[button]
            guard open.waitForExistence(timeout: 30) else { XCTFail("no \(button)"); continue }
            open.tap()
            XCTAssertTrue(app.buttons["Add a comment…"].waitForExistence(timeout: 10))
            Thread.sleep(forTimeInterval: 3)
            shot(app, "reels-\(button)")
            let mine = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", caption)).allElementsBoundByIndex.filter { $0.isHittable }
            let wrong = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", other)).allElementsBoundByIndex.filter { $0.isHittable }
            XCTAssertFalse(mine.isEmpty, "\(button): \(caption) isn't on screen")
            XCTAssertTrue(wrong.isEmpty, "\(button): \(other) is on screen instead")
            let bars = app.buttons.matching(identifier: "Add a comment…").allElementsBoundByIndex.filter { $0.isHittable }
            XCTAssertEqual(bars.count, 1, "\(button): not one whole reel on the screen")
            // playing: the time on the line moves on
            let a = seconds(app)
            Thread.sleep(forTimeInterval: 3)
            if let a, let b = seconds(app) { XCTAssertNotEqual(a, b, "\(button): the reel isn't playing (\(a)s, then \(b)s)") }
            else { XCTFail("\(button): no time on the line along the bottom") }
            app.terminate()
        }
    }
}
