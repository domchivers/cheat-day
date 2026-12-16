import XCTest
@testable import CheatDays

/// New plan (4 Dec): the days shared out between what they enjoy, spread so one thing isn't bunched up, and an
/// in-order plan moving on past what's been done, never starting over.
@MainActor
final class PlanMakerTests: XCTestCase {
    func testWhatTheGoalIsAboutGetsTheExtraDays() {
        XCTAssertEqual(PlanMaker.shares(n: 3, picks: ["Running", "Yoga / Pilates"], goal: "run"), ["Running": 2, "Yoga / Pilates": 1])
        XCTAssertEqual(PlanMaker.shares(n: 5, picks: [PlanKinds.weights, "Running"], goal: "muscle"), [PlanKinds.weights: 4, "Running": 1])
        // runs stop at three a week; with nothing else picked the other days are rest days
        XCTAssertEqual(PlanMaker.shares(n: 6, picks: ["Running"], goal: "run"), ["Running": 3])
        // move more: everything takes turns
        XCTAssertEqual(PlanMaker.shares(n: 4, picks: ["Walking / hiking", "Yoga / Pilates"], goal: "move"), ["Walking / hiking": 2, "Yoga / Pilates": 2])
        XCTAssertEqual(PlanMaker.shares(n: 3, picks: [], goal: "move"), [:])
    }

    func testTheDaysTakeTurns() {
        let s: [Int: [String]] = PlanMaker.spread(days: [1, 3, 5], shares: ["Running": 2, "Yoga / Pilates": 1], picks: ["Running", "Yoga / Pilates"], goal: "run")
        XCTAssertEqual(s[1], ["Running"])
        XCTAssertEqual(s[3], ["Yoga / Pilates"])
        XCTAssertEqual(s[5], ["Running"])
        XCTAssertEqual(PlanMaker.mondayFirst([0, 6, 1, 3]), [1, 3, 6, 0])
    }

    func testStartRunningWithYoga() {
        var a = PlanAnswers()
        a.goal = "run"; a.picks = ["Running", "Yoga / Pilates"]; a.days = [2, 4, 6]; a.level = 0
        let p: WorkoutPlan = PlanMaker.make(a, start: "2026-12-04")
        XCTAssertTrue(p.sessions.isEmpty)
        XCTAssertFalse(p.inOrder)
        let run: PlanActivity? = p.activities.first { $0.type == "Run" }
        XCTAssertEqual(run?.days, [2, 6])
        XCTAssertEqual(run?.startRunning, true)
        XCTAssertEqual(run?.effort, "easy")
        XCTAssertEqual(p.activities.first { $0.type == "Yoga / stretch" }?.days, [4])
        XCTAssertEqual(p.start, "2026-11-30")   // the Monday
    }

    func testNoSetDaysIsInOrder() {
        var a = PlanAnswers()
        a.goal = "run"; a.picks = ["Running"]; a.anyDays = true; a.perWeek = 3
        let p: WorkoutPlan = PlanMaker.make(a, start: "2026-12-04")
        XCTAssertTrue(p.inOrder)
        XCTAssertEqual(p.order.count, 3)
        XCTAssertEqual(p.since, "2026-12-04")
        XCTAssertEqual(p.perWeek, 3)   // three runs a week, as they said
    }

    func testWeightsComeFromThePlanner() {
        var a = PlanAnswers()
        a.goal = "muscle"; a.picks = [PlanKinds.weights]; a.days = [1, 3, 5]; a.kit = "gym"; a.minutes = 45; a.level = 3
        // very active, but new to lifting: a new lifter's plan
        XCTAssertEqual(PlanMaker.make(a, start: "2026-12-04").experience, "new")
        a.lifting = "some"
        let p: WorkoutPlan = PlanMaker.make(a, start: "2026-12-04")
        XCTAssertEqual(p.sessions.map(\.weekday), [1, 3, 5])
        XCTAssertTrue(p.activities.isEmpty)
        XCTAssertEqual(p.experience, "some")
    }

    /// A session's time counts the rest: 3 minutes a set for the two big lifts, 2 for the rest, and a warm-up.
    func testSessionTimeCountsTheRest() {
        let m: (String, Int) -> PlanMove = { (n: String, sets: Int) in PlanMove(exercise: n, sets: sets, low: 8, high: 12) }
        // 4×3 + 4×3 + 3×2 ×3 + 5 = 47 → 45
        XCTAssertEqual(PlanSession(weekday: 1, name: "Upper", moves: [m("Bench press", 4), m("Row", 4), m("Curl", 3), m("Raise", 3), m("Pushdown", 3)]).minutes, 45)
        XCTAssertEqual(PlanSession(weekday: 1, name: "Short", moves: [m("Squat", 2)]).minutes, 15)
    }

    /// This week's days changed by hand: a swap trades two days, a day off empties one, and it all survives saving.
    func testChangedDays() {
        let p0: WorkoutPlan = PlanMaker.fromRoutines([(routine("r1", "Upper"), [1]), (routine("r2", "Lower"), [4])], start: "2026-11-30")
        let upper: String = p0.sessions[0].id, lower: String = p0.sessions[1].id
        var p: WorkoutPlan = p0
        p.changes = ["2026-11-30": [lower], "2026-12-03": [upper], "2026-12-01": []]
        let q: WorkoutPlan = WorkoutPlan(p.json) ?? p0
        XCTAssertEqual(q.changes["2026-12-03"], [upper])
        XCTAssertEqual(q.items(on: "2026-11-30", today: "2026-11-30").map(\.planId), [lower])
        XCTAssertEqual(q.items(on: "2026-12-03", today: "2026-11-30").map(\.planId), [upper])
        XCTAssertEqual(q.planned(on: "2026-12-03", today: "2026-11-30").map(\.planId), [lower], "the plan itself is as it was")
        // next week, untouched
        XCTAssertEqual(q.items(on: "2026-12-10", today: "2026-11-30").map(\.planId), [lower])
    }

    /// In order, a day off today: it's still up, tomorrow.
    func testInOrderDayOff() {
        var p: WorkoutPlan = PlanMaker.inOrder([routine("r1", "Push"), routine("r2", "Pull")], start: "2026-12-01")
        p.changes = ["2026-12-01": []]
        XCTAssertTrue(p.items(on: "2026-12-01", today: "2026-12-01").isEmpty)
        if case .session(let s)? = p.items(on: "2026-12-02", today: "2026-12-01").first { XCTAssertEqual(s.name, "Push") } else { XCTFail("Push tomorrow") }
    }

    private func routine(_ id: String, _ name: String) -> JSON {
        ["id": id, "name": name, "exercises": [["exercise": "Bench press", "sets": 3, "reps": 8] as JSON]]
    }

    func testYourOwnRoutinesOnDays() {
        let p: WorkoutPlan = PlanMaker.fromRoutines([(routine("r1", "Push"), [1, 4]), (routine("r2", "Pull"), [2])], start: "2026-12-04")
        XCTAssertEqual(p.sessions.map(\.name), ["Push", "Pull", "Push"])
        XCTAssertEqual(p.sessions.map(\.weekday), [1, 2, 4])
        XCTAssertEqual(Set(p.sessions.compactMap(\.routineId)), ["r1", "r2"])
        // the link survives saving
        XCTAssertEqual(WorkoutPlan(p.json)?.sessions.compactMap(\.routineId), ["r1", "r2", "r1"])
    }

    /// Push, Pull, rest, round again: each done one moves it on from the day after; a rest day once its day has gone.
    func testInOrderMovesOnPastWhatsDone() {
        let p: WorkoutPlan = PlanMaker.inOrder([routine("r1", "Push"), routine("r2", "Pull"), nil], start: "2026-12-01")
        XCTAssertEqual(p.order.count, 3)
        XCTAssertEqual(p.order[2], "rest")
        XCTAssertEqual(p.label(of: p.current ?? ""), "Push")
        XCTAssertEqual(p.perWeek, 4)
        let lifted: Set<String> = ["2026-12-01", "2026-12-03"]
        let done: (String) -> (lifted: Bool, types: Set<String>) = { (d: String) in (lifted.contains(d), []) }

        // nothing done yet: Push is still up
        XCTAssertEqual(p.advanced(today: "2026-12-01") { _ in (false, []) }.at, 0)
        // Push done today: Pull is up, from tomorrow, and today shows nothing more
        let a: WorkoutPlan = p.advanced(today: "2026-12-01", done: done)
        XCTAssertEqual(a.at, 1)
        XCTAssertEqual(a.since, "2026-12-02")
        XCTAssertTrue(a.items(on: "2026-12-01", today: "2026-12-01").isEmpty)
        if case .session(let s)? = a.items(on: "2026-12-02", today: "2026-12-01").first { XCTAssertEqual(s.name, "Pull") } else { XCTFail("Pull tomorrow") }
        XCTAssertTrue(a.items(on: "2026-12-03", today: "2026-12-01").isEmpty, "then the rest day")
        // Pull done on the 3rd: the rest day is up on the 4th
        let b: WorkoutPlan = p.advanced(today: "2026-12-04", done: done)
        XCTAssertEqual(b.current, "rest")
        // a day later the rest day's gone by: Push again, nothing missed or started over
        let c: WorkoutPlan = p.advanced(today: "2026-12-05", done: done)
        XCTAssertEqual(c.at, 0)
        XCTAssertEqual(c.since, "2026-12-05")
        // a missed week changes nothing: Push is still up
        XCTAssertEqual(p.advanced(today: "2026-12-12") { _ in (false, []) }.at, 0)
    }

    func testAWalkInThePlanIsAWorkout() {
        XCTAssertEqual(PlanKinds.kind("Walking / hiking")?.type, "Walk")
        XCTAssertEqual(PlanKinds.kind(type: "Hike")?.id, "Walking / hiking")
        XCTAssertEqual(TodayCard.mapKind("Walk"), .walk)
        XCTAssertEqual(TodayCard.mapKind("Cycle"), .ride)
        XCTAssertNil(TodayCard.mapKind("Yoga / stretch"))
    }

    /// 15 Dec: Chest done with Legs up read "Legs done". The one really done takes the place, and Legs is still next.
    func testAnotherOfTheCycleDoneComesUpInItsPlace() {
        let p: WorkoutPlan = PlanMaker.inOrder([routine("r1", "Legs"), routine("r2", "Chest"), routine("r3", "Back")], start: "2026-12-01")
        let legs: String = p.order[0], chest: String = p.order[1]
        let lifted: (String) -> (lifted: Bool, types: Set<String>) = { (d: String) in (d == "2026-12-01", []) }
        let a: WorkoutPlan = p.advanced(today: "2026-12-01", done: lifted, named: { (d: String) -> Set<String> in d == "2026-12-01" ? [chest] : [] })
        XCTAssertEqual(a.label(of: a.upNext(-1) ?? ""), "Chest", "what was done")
        XCTAssertEqual(a.current, legs, "Legs is still up next")
        XCTAssertEqual(a.since, "2026-12-02")
        XCTAssertEqual(a.label(of: a.upNext(1) ?? ""), "Back")
        // the one up, or a workout that is none of the plan's, moves on as before
        let b: WorkoutPlan = p.advanced(today: "2026-12-01", done: lifted, named: { _ in [legs] })
        XCTAssertEqual(b.current, chest)
        XCTAssertEqual(b.order, p.order)
        let c: WorkoutPlan = p.advanced(today: "2026-12-01", done: lifted)
        XCTAssertEqual(c.current, chest)
        // one behind in the cycle comes up too
        var q: WorkoutPlan = p; q.at = 2
        q.bringUp([legs])
        XCTAssertEqual(q.current, legs)
        XCTAssertEqual(q.order.count, 3)
    }
}
