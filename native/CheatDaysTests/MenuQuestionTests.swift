import XCTest
@testable import CheatDays

/// A menu page with a question about its dishes' numbers goes to the careful answer, which searches; one about which
/// to have goes to the takeaway planner (6 Dec: KFC's app page, "How much calories protein in each??", was guessed).
final class MenuQuestionTests: XCTestCase {
    func testAskingTheNumbers() {
        XCTAssertTrue(Assistant.asksNumbers("How much calories protein in each??"))
        XCTAssertTrue(Assistant.asksNumbers("macros for these?"))
        XCTAssertTrue(Assistant.asksNumbers("Calories in all of them"))
    }

    func testChoosingGoesToThePlanner() {
        XCTAssertFalse(Assistant.asksNumbers("Which is best for 800 kcal?"))
        XCTAssertFalse(Assistant.asksNumbers("What should I get for dinner?"))
        XCTAssertFalse(Assistant.asksNumbers("high protein one under 700 cals"))
        XCTAssertFalse(Assistant.asksNumbers("this one for dinner"))
    }
}
