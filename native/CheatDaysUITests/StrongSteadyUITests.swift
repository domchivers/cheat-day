import XCTest

/// Strong and steady (24 Nov, design/strong-steady-mockup.html), and Goal held mid-swipe: screens the Mac can't reach
/// without signing in, kept as screenshots to check by eye.
final class StrongSteadyUITests: XCTestCase {
    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }

    /// A row of the plan's grouped lists: its title, then its line, in one button.
    private func row(_ app: XCUIApplication, _ title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
    }

    /// New plan (4 Dec, design/new-plan-flow-mockup.html): how to start, then one question a screen. Strong and
    /// steady leaves out where you lift, and goes straight to the week.
    func testBuildAPlanStrongAndSteady() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-workoutplan"]
        app.launch()
        XCTAssertTrue(app.staticTexts["How do you want to start?"].waitForExistence(timeout: 6))
        sleep(1)
        shot(app, "plan-how-to-start")
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["What do you want from it?"].waitForExistence(timeout: 3))
        row(app, "Strong and steady").tap()
        sleep(1)
        shot(app, "plan-goal")
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["What do you enjoy?"].waitForExistence(timeout: 3))
        sleep(1)
        shot(app, "plan-enjoy")
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["Which days suit you?"].waitForExistence(timeout: 3))
        sleep(1)
        shot(app, "plan-days")
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["How long have you got?"].waitForExistence(timeout: 3))
        shot(app, "plan-time")
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["How active are you right now?"].waitForExistence(timeout: 3))
        shot(app, "plan-level")
        app.buttons["Continue"].tap()
        XCTAssertFalse(app.staticTexts["Where will you lift?"].exists)
        // (4 Dec) anything to work around: most tap Nothing
        XCTAssertTrue(app.staticTexts["Anything to work around?"].waitForExistence(timeout: 3))
        sleep(1)
        shot(app, "plan-sore")
        app.buttons["Nothing to work around"].tap()
        XCTAssertTrue(app.buttons["Start this plan"].waitForExistence(timeout: 3))
        sleep(1)
        shot(app, "plan-steady-week")
    }

    /// No weights: a run and yoga make a plan on their own, with rest days between, and where you lift isn't asked.
    func testBuildAPlanWithNoWeights() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-workoutplan"]
        app.launch()
        XCTAssertTrue(app.staticTexts["How do you want to start?"].waitForExistence(timeout: 6))
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["What do you want from it?"].waitForExistence(timeout: 3))
        row(app, "Start running").tap()
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["What do you enjoy?"].waitForExistence(timeout: 3))
        row(app, "Yoga / Pilates").tap()
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["Which days suit you?"].waitForExistence(timeout: 3))
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["How long have you got?"].waitForExistence(timeout: 3))
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["How active are you right now?"].waitForExistence(timeout: 3))
        app.buttons["Continue"].tap()
        // a sore knee (4 Dec, design/plan-injury-mockup-v2.html): its questions, then the week with runs as rides
        XCTAssertTrue(app.staticTexts["Anything to work around?"].waitForExistence(timeout: 3))
        row(app, "Knee").tap()
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["MOVES THAT BOTHER IT"].waitForExistence(timeout: 3))
        sleep(1)
        shot(app, "plan-sore-knee")
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["Does any of this apply?"].waitForExistence(timeout: 3))
        shot(app, "plan-sore-flags")
        app.buttons["None of these"].tap()
        let start = app.buttons["Start this plan"]
        XCTAssertTrue(start.waitForExistence(timeout: 3))
        XCTAssertTrue(start.isEnabled)
        XCTAssertTrue(app.staticTexts["Rest"].exists)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Adjusted for your left knee")).firstMatch.exists, "the knee's changes, in one row")
        sleep(1)
        shot(app, "plan-run-yoga-week")
    }

    /// A ready-made plan goes straight to its week.
    func testReadyMadePlan() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-workoutplan"]
        app.launch()
        XCTAssertTrue(app.staticTexts["How do you want to start?"].waitForExistence(timeout: 6))
        row(app, "Pick a ready-made plan").tap()
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["Pick a ready-made plan"].waitForExistence(timeout: 3))
        shot(app, "plan-ready-made")
        row(app, "Walk more").tap()
        XCTAssertTrue(app.buttons["Start this plan"].waitForExistence(timeout: 3))
        sleep(1)
        shot(app, "plan-walk-more-week")
    }

    /// Start running's timer (25 Nov): before Start, then a few seconds into the warm-up walk.
    func testStartRunningTimer() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-runtimer"]
        app.launch()
        let start = app.buttons["Start"]
        XCTAssertTrue(start.waitForExistence(timeout: 6))
        sleep(1)
        shot(app, "run-timer-ready")
        start.tap()
        XCTAssertTrue(app.staticTexts["WARM-UP WALK"].waitForExistence(timeout: 4))
        sleep(3)
        shot(app, "run-timer-warmup")
        XCTAssertTrue(app.buttons["Pause"].exists)
        app.buttons["Pause"].tap()
        XCTAssertTrue(app.buttons["Carry on"].waitForExistence(timeout: 2))
    }

    /// A mapped run's page (25 Nov, design/run-route-mockup.html): the map, the numbers, each kilometre.
    func testAMappedRunsPage() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-runmap"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Each kilometre"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["average pace"].exists)
        sleep(3)   // map tiles
        shot(app, "run-map")
    }

    /// Workouts (4 Dec, design/workouts-home-redesign-mockup.html): the week, one Today card (with no plan, the
    /// invitation to one), and Log a workout beside Start a workout.
    func testWorkoutsHome() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-walk"]
        app.launch()
        XCTAssertTrue(app.buttons["Log a workout you've done"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["Start a weights session, run, ride or walk"].exists)
        XCTAssertTrue(app.buttons["Make my plan"].exists || app.buttons["Choose days"].exists, "the Today card, with no plan")
        sleep(1)
        shot(app, "workouts-home")
    }

    /// Run's ready screen: map, time, km, pace, Start run, and Start running's run offered; then a moment in.
    func testFreeRunReady() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-freerun"]
        app.launch()
        let start = app.buttons["Start run"]
        XCTAssertTrue(start.waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["Following Start running? Week 2, run 1 is in your plan"].exists)
        sleep(3)   // map tiles
        shot(app, "free-run-ready")
        start.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 3))
        sleep(2)
        shot(app, "free-run-running")
    }

    /// Start (26 Nov, design/start-anything-mockup.html): run, ride, walk, hike, or just time it, in our own panel
    /// down to the screen's foot (25 Nov, start-panel-mockup.html). Its screenshot should show no page under it;
    /// dragged down it closes, and a pick reaches the page.
    func testStartSheet() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-start"]
        app.launch()
        let title = app.staticTexts["What are you doing?"]
        XCTAssertTrue(title.waitForExistence(timeout: 6))
        for k in ["Run", "Ride", "Walk", "Hike", "Just time it"] { XCTAssertTrue(app.buttons[k].exists, k) }
        sleep(1)
        shot(app, "start-sheet")
        // dragged down from its title: closed
        title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        XCTAssertTrue(app.staticTexts["closed"].waitForExistence(timeout: 3), "dragged down, the panel closes")
        // again, and Ride picked
        app.buttons["Start again"].tap()
        XCTAssertTrue(app.buttons["Ride"].waitForExistence(timeout: 3))
        app.buttons["Ride"].tap()
        XCTAssertTrue(app.staticTexts["ride"].waitForExistence(timeout: 3), "the pick reaches the page")
    }

    /// A ride stopped at the lights: speed, the climb, and the clock paused by itself.
    func testRidePausedAtTheLights() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-ride-paused"]
        app.launch()
        let bar = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "you've stopped")).firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["Stop"].exists)
        sleep(3)   // map tiles
        shot(app, "ride-paused")
    }

    /// Just time it, 38 minutes into yoga.
    func testJustTimeIt() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-timeit"]
        app.launch()
        XCTAssertTrue(app.buttons["Stop and save"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["Saves to Workouts and Apple Health"].exists)
        sleep(1)
        shot(app, "just-time-it")
    }

    /// A finished ride's page with its heart rate: average, max, the line and the zones.
    func testFinishedRideHeartRate() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-ride-done"]
        app.launch()
        XCTAssertTrue(app.staticTexts["average speed"].waitForExistence(timeout: 8))
        let heart = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Heart rate")).firstMatch
        XCTAssertTrue(heart.waitForExistence(timeout: 4))
        sleep(3)   // map tiles
        shot(app, "ride-done")
        app.swipeUp()
        sleep(1)
        shot(app, "ride-done-heart")
    }

    /// The run screen with a heart strap on: bpm, and the easy-run line.
    func testRunWithLiveHeartRate() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-run-bpm"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Heart strap connected"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Heart rate 152")).firstMatch.exists)
        sleep(3)   // map tiles
        shot(app, "run-live-heart")
    }

    /// Sign-up's How you train for someone of 67: Strong and steady is marked, and picked to start with.
    func testHowYouTrainAt67() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-howyoutrain"]
        app.launch()
        XCTAssertTrue(app.staticTexts["How you train"].waitForExistence(timeout: 6))
        // (inside the choice's button, so part of its label)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Good at 60+'")).firstMatch.waitForExistence(timeout: 3), "the badge")
        XCTAssertTrue(app.staticTexts["Any weights at home?"].waitForExistence(timeout: 3), "picked to start with")
        sleep(1)
        shot(app, "how-you-train-67")
    }

    /// Goal held 40 points into a swipe back to Plan: its card should keep the 16-point sides it has at rest (24 Nov:
    /// it came out 8 points wider and the small print under Body fat re-wrapped).
    func testGoalHeldMidSwipe() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-plantabs-mid"]
        app.launch()
        let open = app.buttons["Open your plan"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
        XCTAssertTrue(app.staticTexts["Your goal"].waitForExistence(timeout: 4))
        sleep(1)
        shot(app, "your-goal-mid-swipe")
    }
}
