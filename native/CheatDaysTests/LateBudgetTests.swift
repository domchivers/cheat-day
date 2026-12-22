import XCTest
@testable import CheatDays

/// Calories changed after midnight while yesterday is still the day being logged (22 Dec): yesterday keeps its number.
@MainActor
final class LateBudgetTests: XCTestCase {
    private func doc() -> JSON {
        ["budget": 2525, "dayBudgets": ["6": 3250] as JSON,
         "day": ["date": "2026-12-21", "items": [["id": "a", "name": "Dinner", "kcal": 2525] as JSON], "workouts": [Any]()] as JSON,
         "history": [Any]()]
    }
    private let cut: JSON = ["type": "budget", "budget": 2350, "dayBudgets": ["6": 3250] as JSON]

    func testACutAfterMidnightLeavesTheOpenDayItsNumber() {
        var d = doc()
        var op = cut; op["keepDay"] = "2026-12-21"
        Store.apply(op, to: &d, today: "2026-12-21")
        XCTAssertEqual(Store.baseBudget("2026-12-21", in: d), 2525)
        XCTAssertEqual(Store.baseBudget("2026-12-22", in: d), 2350)
        // filed with the number it was eaten against, and the new day starts on the new one
        Store.apply(["type": "noop"], to: &d, today: "2026-12-22")
        let filed = list(d["history"]).first { str($0["date"]) == "2026-12-21" }
        XCTAssertEqual(num(filed?["budget"]), 2525)
        XCTAssertNil(dict(d["day"])["budget"])
    }

    func testAChangeInTheDayStillChangesToday() {
        var d = doc()
        Store.apply(cut, to: &d, today: "2026-12-21")
        XCTAssertEqual(Store.baseBudget("2026-12-21", in: d), 2350)
    }

    func testADayFiledOverByALateCutGetsItsNumberBack() {
        let history: [JSON] = [["date": "2026-12-21", "budget": 2350, "kcal": 2525], ["date": "2026-12-14", "budget": 2525, "kcal": 2400],
                               ["date": "2026-12-19", "budget": 3250, "kcal": 3900], ["date": "2026-12-12", "budget": 3250, "kcal": 3000]]
        let log: [JSON] = [["day": "2026-12-21", "from": 2643, "to": 2493, "by": "you"], ["day": "2026-12-19", "from": 2700, "to": 2643, "by": "you"]]
        let out = Store.lateCuts(history: history, log: log, before: "2026-12-22")
        XCTAssertEqual(out, ["2026-12-21": 2525])   // (the 19th was over its old number too: left as it is)
    }
}
