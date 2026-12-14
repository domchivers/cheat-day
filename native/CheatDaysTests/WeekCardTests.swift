import XCTest
@testable import CheatDays

/// The week card (2 Dec): back mid-week only when a goal slips two days running, and what it says then.
@MainActor
final class WeekCardTests: XCTestCase {
    private func day(_ kcal: Double, budget: Double = 2000, protein: Double, meal: String = "Dinner") -> WeekReview.Day {
        // 100 kcal a 100 g, so the grams are the kcal and the protein comes out at what's asked
        let item: JSON = ["name": "Food", "kcal": kcal, "kcalPer100": 100.0, "p100": protein / kcal * 100, "c100": 0.0, "f100": 0.0, "meal": meal]
        return WeekReview.Day(items: [item], budget: budget, kcal: kcal)
    }

    func testOneBadDayDoesNotBringItBack() {
        let recent = [day(2400, protein: 150), day(1900, protein: 150), day(1900, protein: 150)]
        XCTAssertNil(WeekCard.slipping(recent, goal: 140))
    }

    func testTwoDaysOverBudgetBringsItBack() {
        let recent = [day(2400, protein: 150), day(2300, protein: 150), day(1900, protein: 150)]
        let s = WeekCard.slipping(recent, goal: 140)
        XCTAssertEqual(s?.kind, .budget)
        XCTAssertEqual(s?.days, 2)
    }

    func testTwoShortProteinDaysBringItBack() {
        let recent = [day(1900, protein: 90), day(1900, protein: 100), day(1900, protein: 150), day(1900, protein: 150)]
        let s = WeekCard.slipping(recent, goal: 140)
        XCTAssertEqual(s?.kind, .protein)
        XCTAssertEqual(s?.days, 2)
    }

    func testAnUnloggedDayEndsTheRun() {
        let empty = WeekReview.Day(items: [], budget: 2000, kcal: 0)
        let recent = [day(2400, protein: 150), empty, day(2400, protein: 150)]
        XCTAssertNil(WeekCard.slipping(recent, goal: 140))
    }

    func testTotalsCountDaysInBudgetAndProtein() {
        let t = WeekCard.totals([day(1900, protein: 150), day(2300, protein: 100), day(2000, protein: 130)], goal: 140)
        XCTAssertEqual(t?.days, 3)
        XCTAssertEqual(t?.under, 2)          // 2,300 is over a 2,000 budget by more than 50
        XCTAssertEqual(t?.proteinDays, 2)    // 130 is within 10% of 140; 100 isn't
        XCTAssertEqual(t?.protein ?? 0, 126.7, accuracy: 0.1)
    }

    func testOffThePlanReadsTheRightWay() {
        XCTAssertEqual(WeekCard.offTitle(more: true, want: -0.25), "Faster than your plan.")
        XCTAssertEqual(WeekCard.offTitle(more: false, want: -0.25), "Slower than your plan.")
        XCTAssertEqual(WeekCard.offTitle(more: true, want: 0.25), "Slower than your plan.")
        XCTAssertEqual(WeekCard.signed(-0.4), "−0.4")
        XCTAssertEqual(WeekCard.signed(-0.25), "−0.25")
        XCTAssertEqual(WeekCard.signed(-0.03), "−0.03")
        XCTAssertEqual(WeekCard.signed(0.5), "+0.5")
        XCTAssertEqual(WeekCard.signed(0.004), "0")
    }
}
