import XCTest

/// Steps through the show-me tour, keeping a screenshot of each step to check the outlines sit on what they circle.
final class TourUITests: XCTestCase {
    /// Activity's tabs are there and can be pressed (18 Nov: twice they took their space but came out blank on iOS 26).
    /// The screenshot is the proof that they're drawn: being in the accessibility tree isn't.
    func testActivityTabs() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-activity"]
        app.launch()
        let all = app.buttons["activity-tab-All"]
        XCTAssertTrue(all.waitForExistence(timeout: 6), "the All tab")
        XCTAssertTrue(all.isHittable, "the All tab can be pressed")
        sleep(1)
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "activity-tabs"; a.lifetime = .keepAlways; add(a)
        let likes = app.buttons["activity-tab-Likes"]
        XCTAssertTrue(likes.waitForExistence(timeout: 3), "the Likes tab, for the test item")
        likes.tap()
        let b = XCTAttachment(screenshot: app.screenshot()); b.name = "activity-likes"; b.lifetime = .keepAlways; add(b)
    }

    /// Your plan opens on each tab with its top showing (23 Nov: both opened scrolled down, their first section hidden
    /// behind the Plan / Goal row until pulled down).
    func testYourPlanOpensAtTheTop() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-plantabs"]
        app.launch()
        let open = app.buttons["Open your plan"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
        let goalTab = app.buttons["Goal"]
        XCTAssertTrue(goalTab.waitForExistence(timeout: 4), "the Plan / Goal row")
        let budget = app.staticTexts["Daily budget"]
        XCTAssertTrue(budget.waitForExistence(timeout: 4))
        sleep(1)
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "your-plan-top"; a.lifetime = .keepAlways; add(a)
        // (1.4.48 passed with both hidden: being in the tree with a frame isn't being on the screen. On the screen,
        // under the title bar, and under the tabs)
        let bar: CGFloat = app.navigationBars.firstMatch.frame.maxY
        XCTAssertTrue(goalTab.isHittable, "the tabs are on the screen")
        XCTAssertGreaterThanOrEqual(goalTab.frame.minY, bar - 1, "the tabs sit under the title bar, not behind it")
        XCTAssertTrue(budget.isHittable, "Daily budget is on the screen")
        XCTAssertGreaterThan(budget.frame.minY, goalTab.frame.maxY, "Daily budget shows under the tabs, not behind them")
        goalTab.tap()
        let yourGoal = app.staticTexts["Your goal"]
        XCTAssertTrue(yourGoal.waitForExistence(timeout: 4))
        sleep(1)
        let b = XCTAttachment(screenshot: app.screenshot()); b.name = "your-goal-top"; b.lifetime = .keepAlways; add(b)
        XCTAssertTrue(yourGoal.isHittable, "Your goal is on the screen")
        XCTAssertGreaterThan(yourGoal.frame.minY, goalTab.frame.maxY, "Your goal shows under the tabs, not behind them")
        XCTAssertFalse(budget.exists && budget.isHittable, "the Plan screen has gone")
        // and back by a swipe begun on the goal card: Plan again, nothing on Goal opened by it
        app.staticTexts["Your goal"].swipeRight()
        sleep(1)
        let c = XCTAttachment(screenshot: app.screenshot()); c.name = "your-plan-swiped-back"; c.lifetime = .keepAlways; add(c)
        XCTAssertTrue(budget.waitForExistence(timeout: 3) && budget.isHittable, "a swipe right is Plan again")
    }

    func testTourStepsThrough() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-tour"]
        app.launch()
        var steps = 0
        while app.buttons["Next"].waitForExistence(timeout: 5) || app.buttons["Done"].exists {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "tour-step-\(steps + 1)"
            shot.lifetime = .keepAlways
            add(shot)
            steps += 1
            if app.buttons["Done"].exists { app.buttons["Done"].tap(); break }
            app.buttons["Next"].tap()
            guard steps < 10 else { XCTFail("the tour should end"); break }   // stuck: stop, don't loop for ever
        }
        XCTAssertGreaterThanOrEqual(steps, 4, "at least the Today steps and the tabs show")
        XCTAssertFalse(app.buttons["Next"].waitForExistence(timeout: 1))
    }

    /// The planner as a chat: what the meal should come to and an example of how to ask (25 g protein with no goal),
    /// the cooking time as one button, the scanned food as a chip, and ＋ for a barcode or a label.
    func testPlanChat() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-plan"]
        app.launch()
        let intro = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "What do you fancy?")).firstMatch
        XCTAssertTrue(intro.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Fresh Farm Chicken breast fillets")).firstMatch.exists, "the scanned food as a chip")
        XCTAssertTrue(intro.label.contains("25 g protein"), "the meal's own numbers, 25 g with no goal")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Something high protein")).firstMatch.exists, "an example of how to ask")
        XCTAssertTrue(app.buttons["Cooking: Quick, 15 min"].exists, "how much cooking, as one button")
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "plan-chat"; a.lifetime = .keepAlways; add(a)

        // ＋ offers the two ways to add a food you have
        app.buttons["Add a food you have"].tap()
        XCTAssertTrue(app.buttons["Scan a barcode"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Photo of a label"].exists)
        let b = XCTAttachment(screenshot: app.screenshot()); b.name = "plan-add"; b.lifetime = .keepAlways; add(b)
        intro.tap()   // away from the menu: closes it
    }

    func testRecipeSwap() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-recipe"]
        app.launch()
        let menu = app.buttons["Change Chicken thigh"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        let before = XCTAttachment(screenshot: app.screenshot()); before.name = "recipe-before"; before.lifetime = .keepAlways; add(before)
        menu.tap()
        app.buttons["Swap for my own"].tap()
        let pick = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Fresh Farm Chicken breast fillets")).firstMatch
        XCTAssertTrue(pick.waitForExistence(timeout: 3))
        pick.tap()
        XCTAssertTrue(app.staticTexts["YOURS"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["434"].exists, "total should be 434 kcal: 150 g at 106 from the label (159) + 230 + 37 + 8")
        let after = XCTAttachment(screenshot: app.screenshot()); after.name = "recipe-swapped"; after.lifetime = .keepAlways; add(after)

        // remove the soy sauce from its menu: 434 - 8 = 426, and it can be put back
        app.buttons["Change Soy sauce"].tap()
        app.buttons["Remove from recipe"].tap()
        XCTAssertTrue(app.staticTexts["426"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Put back"].exists)
        let removed = XCTAttachment(screenshot: app.screenshot()); removed.name = "recipe-removed"; removed.lifetime = .keepAlways; add(removed)
        app.buttons["Put back"].tap()
        XCTAssertTrue(app.staticTexts["434"].waitForExistence(timeout: 3))

        // down to the cooked weight card, after the method: the one way to log, by the grams on your plate
        let addPlate = app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", "Add 4")).firstMatch
        for _ in 0..<4 where !addPlate.isHittable { app.swipeUp() }
        XCTAssertTrue(addPlate.exists)
        XCTAssertFalse(app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", "Log a portion")).firstMatch.exists)
        let cooked = XCTAttachment(screenshot: app.screenshot()); cooked.name = "recipe-cooked"; cooked.lifetime = .keepAlways; add(cooked)
    }

    func testScaleSetupIntro() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-scale"]
        app.launch()
        XCTAssertTrue(app.buttons["Connect Apple Health"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Not now"].exists)
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "scale-setup"; a.lifetime = .keepAlways; add(a)
    }

    func testWeighInSheet() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-weigh"]
        app.launch()
        XCTAssertTrue(app.buttons["Type it"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Screenshot"].exists)
        XCTAssertTrue(app.buttons["Apple Health"].exists)
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "weigh-in"; a.lifetime = .keepAlways; add(a)
        // a number keyboard has no return key: the Done bar above it puts it away
        app.textFields.firstMatch.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: 2), "Done above the keyboard")
        let k = XCTAttachment(screenshot: app.screenshot()); k.name = "keyboard-done"; k.lifetime = .keepAlways; add(k)
        done.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3), "Done puts the keyboard away")
        app.buttons["Screenshot"].tap()
        let b = XCTAttachment(screenshot: app.screenshot()); b.name = "weigh-in-screenshot"; b.lifetime = .keepAlways; add(b)
    }

    func testBodyChart() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-body"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Weigh-ins"].waitForExistence(timeout: 5))
        sleep(1)
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "body-chart"; a.lifetime = .keepAlways; add(a)
        app.swipeUp()
        let b = XCTAttachment(screenshot: app.screenshot()); b.name = "body-goals"; b.lifetime = .keepAlways; add(b)
    }

    func testWalkingOnWorkouts() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-walk"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Walking"].waitForExistence(timeout: 5))
        let week = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "This week: 0 workouts")).firstMatch
        XCTAssertTrue(week.exists, "walking isn't counted as a workout")
        XCTAssertTrue(week.label.contains("from walking"), "the walking calories still show")
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "workouts-walking"; a.lifetime = .keepAlways; add(a)
    }

    func testRankBadges() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-ranks"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Legend"].waitForExistence(timeout: 5))
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "rank-badges"; a.lifetime = .keepAlways; add(a)
        app.buttons["Open ranks"].tap()
        XCTAssertTrue(app.staticTexts["The ladder"].waitForExistence(timeout: 3) || app.staticTexts["THE LADDER"].exists)
        sleep(1)
        let b = XCTAttachment(screenshot: app.screenshot()); b.name = "ranks-screen"; b.lifetime = .keepAlways; add(b)
    }

    /// Goals and badges: the week as tiles, the streak and rank, and all the badges as coins.
    func testGoalsAndBadges() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-ranks"]
        app.launch()
        XCTAssertTrue(app.buttons["Open goals"].waitForExistence(timeout: 5))
        app.buttons["Open goals"].tap()
        XCTAssertTrue(app.buttons["Change targets"].waitForExistence(timeout: 4), "targets behind one button")
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "goals-screen"; a.lifetime = .keepAlways; add(a)
        app.buttons["Change targets"].tap()
        XCTAssertTrue(app.staticTexts["Weekly targets"].waitForExistence(timeout: 3))
        let b = XCTAttachment(screenshot: app.screenshot()); b.name = "goals-targets"; b.lifetime = .keepAlways; add(b)
        app.buttons["Done"].tap()
        let all = app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", "All badges")).firstMatch
        if !all.waitForExistence(timeout: 3) { app.swipeUp() }
        XCTAssertTrue(all.waitForExistence(timeout: 3), "all badges a tap away")
        all.tap()
        XCTAssertTrue(app.navigationBars["Badges"].waitForExistence(timeout: 3))
        let c = XCTAttachment(screenshot: app.screenshot()); c.name = "all-badges"; c.lifetime = .keepAlways; add(c)
    }

    /// The sticker tray as it opens, and every sticker on a story: screenshots to check nothing's squeezed or broken.
    func testStickers() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-stickers"]
        app.launch()
        XCTAssertTrue(app.buttons["Yours"].waitForExistence(timeout: 5), "the tray opens on Yours")
        sleep(1)
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "stickers-tray"; a.lifetime = .keepAlways; add(a)
        app.buttons["3D"].tap(); sleep(1)
        let b = XCTAttachment(screenshot: app.screenshot()); b.name = "stickers-3d"; b.lifetime = .keepAlways; add(b)
        app.swipeDown(velocity: .fast); sleep(1)
        let c = XCTAttachment(screenshot: app.screenshot()); c.name = "stickers-story"; c.lifetime = .keepAlways; add(c)
    }

    /// The real editor: a sticker from Yours and one from 3D go on, one is dragged and pinched, and the food sticker opens its sheet.
    func testEditorStickers() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-editor"]
        app.launch()
        let stickers = app.buttons["Stickers"]
        XCTAssertTrue(stickers.waitForExistence(timeout: 5))
        stickers.tap()
        let left = app.buttons["tile-left"]
        XCTAssertTrue(left.waitForExistence(timeout: 3), "the tray's calories-left tile")
        left.tap()
        let placed = app.descendants(matching: .any)["placed-left"]
        XCTAssertTrue(placed.waitForExistence(timeout: 3), "tapping a tile puts it on the story")
        sleep(1)
        let before = placed.frame
        let start = placed.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -160)))
        sleep(1)
        XCTAssertLessThan(placed.frame.midY, before.midY - 80, "it moves with the finger")
        let moved = placed.frame
        placed.pinch(withScale: 1.8, velocity: 1.5)
        sleep(1)
        XCTAssertGreaterThan(placed.frame.width, moved.width * 1.2, "a pinch makes it bigger")
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "editor-moved"; a.lifetime = .keepAlways; add(a)
        let z = XCTAttachment(screenshot: placed.screenshot()); z.name = "editor-sticker-closeup"; z.lifetime = .keepAlways; add(z)   // at full resolution: is the bigger text sharp?

        stickers.tap()
        XCTAssertTrue(app.buttons["3D"].waitForExistence(timeout: 3))
        app.buttons["3D"].tap()
        let three = app.buttons["tile-3d"].firstMatch
        XCTAssertTrue(three.waitForExistence(timeout: 3))
        three.tap()
        XCTAssertTrue(app.descendants(matching: .any)["placed-sticker3d"].waitForExistence(timeout: 3), "a 3D sticker goes on too")

        stickers.tap()
        XCTAssertTrue(app.buttons["Yours"].waitForExistence(timeout: 3))
        app.buttons["Yours"].tap()
        let poll = app.buttons["tile-food"]
        XCTAssertTrue(poll.waitForExistence(timeout: 3))
        poll.tap()
        XCTAssertTrue(app.navigationBars["Food sticker"].waitForExistence(timeout: 4), "the food sticker's own sheet opens once the tray has gone")
        let b = XCTAttachment(screenshot: app.screenshot()); b.name = "editor-food"; b.lifetime = .keepAlways; add(b)
    }

    /// Edit profile as rows, and the Label page it opens.
    func testEditProfile() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-editprofile"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Founder of Cheat Days"].waitForExistence(timeout: 5), "the label row")
        sleep(1)
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "edit-profile"; a.lifetime = .keepAlways; add(a)
        app.staticTexts["Founder of Cheat Days"].tap()
        XCTAssertTrue(app.navigationBars["Label"].waitForExistence(timeout: 3), "the label's own page")
        sleep(1)
        let b = XCTAttachment(screenshot: app.screenshot()); b.name = "edit-profile-label"; b.lifetime = .keepAlways; add(b)
        // the bio: typing in it has a Done to leave by (it had none, so it couldn't be left)
        app.navigationBars["Label"].buttons.firstMatch.tap()
        app.staticTexts["Lifting, eating, building the app 💪"].tap()
        XCTAssertTrue(app.navigationBars["Bio"].waitForExistence(timeout: 3))
        sleep(1)
        XCTAssertTrue(app.keyboards.firstMatch.exists, "the bio box takes the keyboard")
        XCTAssertGreaterThanOrEqual(app.buttons.matching(identifier: "Done").count, 2, "Done on the keyboard and at the top")
        let c = XCTAttachment(screenshot: app.screenshot()); c.name = "edit-profile-bio"; c.lifetime = .keepAlways; add(c)
    }

    /// Apple's food and day symbols in the tab bar style, for choosing the Today icon.
    func testTabIcons() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-tabicons"]
        app.launch()
        sleep(2)
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "tab-icons"; a.lifetime = .keepAlways; add(a)
    }

    /// A profile's tag and label line, and the sheet of all the tags.
    func testProfileTags() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-honors"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Founder of Cheat Days"].waitForExistence(timeout: 5), "the label under the name")
        sleep(1)
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "profile-tags"; a.lifetime = .keepAlways; add(a)
        app.buttons["Founder"].firstMatch.tap(); sleep(1)
        let b = XCTAttachment(screenshot: app.screenshot()); b.name = "profile-tags-sheet"; b.lifetime = .keepAlways; add(b)
    }

    func testMealCheck() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-mealcheck"]
        app.launch()
        XCTAssertTrue(app.staticTexts["About your lunch"].waitForExistence(timeout: 5), "toast alone for lunch gets a check")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "g protein")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts["TO DO BETTER"].exists, "only 7 g protein, and the day behind")
        XCTAssertTrue(app.textFields["Ask about it, or plan dinner"].exists, "the chat box, even after a meal")
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "meal-check"; a.lifetime = .keepAlways; add(a)
    }

    func testSignInScreens() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-signin"]
        app.launch()
        XCTAssertTrue(app.buttons["Sign in"].waitForExistence(timeout: 5))
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "signin"; a.lifetime = .keepAlways; add(a)
        app.buttons["New account"].tap()
        XCTAssertTrue(app.buttons["Create account"].waitForExistence(timeout: 2))
        let b = XCTAttachment(screenshot: app.screenshot()); b.name = "signin-new"; b.lifetime = .keepAlways; add(b)

        // a new password: the 8-character line shows only while it's too short
        let hint = app.staticTexts["At least 8 characters"]
        XCTAssertFalse(hint.exists)
        app.textFields["Email"].tap(); app.textFields["Email"].typeText("test@example.com")
        let pw = app.secureTextFields["Password"]
        pw.tap(); pw.typeText("abc")
        XCTAssertTrue(hint.waitForExistence(timeout: 2))
        let c = XCTAttachment(screenshot: app.screenshot()); c.name = "signin-short"; c.lifetime = .keepAlways; add(c)
        pw.typeText("defgh")
        XCTAssertFalse(hint.waitForExistence(timeout: 1))
    }

    /// The takeaway card the owner checks: just one restaurant with a shake offered, a combo with ✕ and ⇄, and the estimate card with icons.
    func testTakeawayCards() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-takeaway"]
        app.launch()
        let off = app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", "Take off")).firstMatch
        XCTAssertTrue(off.waitForExistence(timeout: 8), "the ✕ on a line")
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", "Swap")).firstMatch.exists, "the ⇄ on the dish")
        XCTAssertFalse(app.staticTexts["LOW PROTEIN AT SEOUL CHICKEN PRAHRAN"].exists)
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "takeaway-lunch"; a.lifetime = .keepAlways; add(a)
        app.swipeUp()
        let b = XCTAttachment(screenshot: app.screenshot()); b.name = "takeaway-dinner"; b.lifetime = .keepAlways; add(b)
        let drop = app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", "Take off")).allElementsBoundByIndex.last { $0.isHittable }
        drop?.tap()
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", "Put back")).firstMatch.waitForExistence(timeout: 3))
        let c = XCTAttachment(screenshot: app.screenshot()); c.name = "takeaway-dropped"; c.lifetime = .keepAlways; add(c)
        app.swipeUp()
        let d = XCTAttachment(screenshot: app.screenshot()); d.name = "estimate-icons"; d.lifetime = .keepAlways; add(d)
        // places found in South Yarra, each a button that plans it (not tapped: that searches the web)
        app.swipeUp()
        XCTAssertTrue(app.buttons["Plan Olive Street Greek"].waitForExistence(timeout: 3), "a found place to tap")
        let e = XCTAttachment(screenshot: app.screenshot()); e.name = "takeaway-places"; e.lifetime = .keepAlways; add(e)
    }

    /// A pasted link's cards (design/menu-link-mockup.html): the last of it first, then up to the two places compared.
    func testMenuLinkCards() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-menulink"]
        app.launch()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 8))
        sleep(2)
        func shot(_ n: String) { let a = XCTAttachment(screenshot: app.screenshot()); a.name = n; a.lifetime = .keepAlways; add(a) }
        // wherever the chat opens: to its top, then down through it
        for _ in 0..<7 { app.swipeDown() }
        func reach(_ e: XCUIElement) -> Bool {
            for _ in 0..<9 where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow) }
            return e.exists
        }
        XCTAssertTrue(reach(app.buttons["Plan Xi'an Noodle Yard"]), "a compared place to tap")
        XCTAssertTrue(app.staticTexts["MY PICK"].exists)
        shot("menulink-compare")
        XCTAssertTrue(reach(app.buttons["Order Wide Noodles with Stewed Pork"]), "a noodle dish to tap")
        shot("menulink-options")
        XCTAssertTrue(reach(app.buttons["Add a screenshot"]), "a dish it couldn't see asks for a screenshot")
        shot("menulink-missing")
    }

    /// The template cards (design/template-cards-mockup.html, A): each in the app's own art, sharp, with the log's
    /// words and what it's for; scrolled, the last two; and a close-up of one at full resolution to check it's sharp.
    func testTemplateCards() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-templates"]
        app.launch()
        let day = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Day of eating")).firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 5), "the Day of eating card")
        XCTAssertTrue(app.staticTexts["The words from your log. Tap one to see it with your clips."].exists, "the footer")
        sleep(2)
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "template-cards"; a.lifetime = .keepAlways; add(a)
        let z = XCTAttachment(screenshot: day.screenshot()); z.name = "template-card-closeup"; z.lifetime = .keepAlways; add(z)
        app.swipeUp()
        sleep(1)
        let b = XCTAttachment(screenshot: app.screenshot()); b.name = "template-cards-scrolled"; b.lifetime = .keepAlways; add(b)
    }
}
