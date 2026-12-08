import XCTest
@testable import CheatDays

/// The plan's rules (4 Dec, design/plan-rules-sheet.html): sets counted per muscle with helpers at half, the weekly
/// aim met within a session's cap, rep ranges, sore spots worked around, runs spaced from leg days, and the new
/// progression (reps left, a sore spot holding the weight, one set fewer the morning after).
@MainActor
final class PlanRulesTests: XCTestCase {
    func testASetCountsFullyForItsMuscleAndHalfForHelpers() {
        XCTAssertEqual(MuscleWork.work("Bench press"), ["Chest": 1, "Triceps": 0.5, "Shoulders": 0.5])
        XCTAssertEqual(MuscleWork.work("Leg curl"), ["Hamstrings": 1])
        XCTAssertEqual(MuscleWork.work("Lat pulldown"), ["Back": 1, "Biceps": 0.5])
        XCTAssertEqual(MuscleWork.work("Romanian deadlift")["Hamstrings"], 1)
        XCTAssertEqual(MuscleWork.work("Hammer curl"), ["Biceps": 1])
        XCTAssertEqual(MuscleWork.work("Overhead tricep extension"), ["Triceps": 1])
        XCTAssertTrue(MuscleWork.work("Rowing machine").isEmpty, "cardio isn't a hard set")
        let v = MuscleWork.volume([[PlanMove(exercise: "Bench press", sets: 3, low: 6, high: 10), PlanMove(exercise: "Tricep pushdown", sets: 2, low: 8, high: 15)]])
        XCTAssertEqual(v["Chest"], 3)
        XCTAssertEqual(v["Triceps"], 3.5)
    }

    func testAimsAndRanges() {
        XCTAssertEqual(MuscleWork.aim("new"), 6...10)
        XCTAssertEqual(MuscleWork.aim("some"), 10...16)
        XCTAssertEqual(MuscleWork.aim("lots"), 12...20)
        XCTAssertTrue(PlanRules.ranges(goal: "muscle", compound: true, experience: "some") == (6, 10))
        XCTAssertTrue(PlanRules.ranges(goal: "muscle", compound: true, experience: "new") == (8, 12))
        XCTAssertTrue(PlanRules.ranges(goal: "muscle", compound: false) == (8, 15))
        XCTAssertTrue(PlanRules.ranges(goal: "muscle", compound: true, kit: "none") == (12, 20))
        XCTAssertTrue(PlanRules.ranges(goal: "muscle", compound: true, older: true) == (12, 20))
        XCTAssertTrue(PlanRules.ranges(goal: "strength", compound: true, experience: "lots") == (3, 6))
    }

    func testBalanceLiftsAMuscleToItsAimWithinTheSessionCap() {
        let s = [PlanSession(weekday: 1, name: "A", moves: [PlanMove(exercise: "Bench press", sets: 2, low: 6, high: 10), PlanMove(exercise: "Squat", sets: 2, low: 6, high: 10)])]
        let out = PlanRules.balance(s, experience: "new", minutes: 60)
        let v = MuscleWork.volume(out.map(\.moves))
        XCTAssertLessThanOrEqual(out[0].moves.map(\.sets).max() ?? 0, 4, "no more than 4 sets a move")
        XCTAssertGreaterThan(v["Chest"] ?? 0, 2, "chest was under its aim: sets added")
        XCTAssertLessThanOrEqual(v["Chest"] ?? 0, 10, "no more than 10 in one session")
    }

    func testAKneeSwapsDeepSquatsAndAddsHipWork() {
        var knee = SoreArea(area: "knee")
        knee.feel = "some"; knee.bother = ["Deep squats"]
        let s = [PlanSession(weekday: 1, name: "Lower", moves: [PlanMove(exercise: "Squat", sets: 3, low: 6, high: 10), PlanMove(exercise: "Leg curl", sets: 3, low: 8, high: 15)])]
        let r = PlanRules.adjust(s, areas: [knee], kit: "gym")
        let names = r.sessions[0].moves.map(\.exercise)
        XCTAssertTrue(names.contains("Box squat"))
        XCTAssertFalse(names.contains("Squat"))
        XCTAssertTrue(names.contains("Hip thrust"))
        XCTAssertTrue(r.lines.contains("Squat → Box squat"))
        XCTAssertTrue(r.lines.contains("More hip work: Hip thrust"))
    }

    func testAFlaggedAreaIsLeftOutUntilClearedThenStartsGently() {
        var sh = SoreArea(area: "shoulder")
        sh.flagged = true
        XCTAssertTrue(sh.leftOut)
        let s = [PlanSession(weekday: 1, name: "Upper", moves: [PlanMove(exercise: "Overhead press", sets: 3, low: 6, high: 10), PlanMove(exercise: "Seated cable row", sets: 3, low: 8, high: 15)])]
        let out = PlanRules.adjust(s, areas: [sh], kit: "gym")
        XCTAssertEqual(out.sessions.first?.moves.map(\.exercise), ["Seated cable row"])
        XCTAssertTrue(out.lines.contains("Overhead press: left out for now"))
        sh.cleared = true; sh.feel = "fine"
        XCTAssertFalse(sh.leftOut)
        let gentle = PlanRules.adjust(s, areas: [sh], kit: "gym").sessions[0].moves.first { $0.exercise == "Overhead press" }
        XCTAssertEqual(gentle?.sets, 2)
        XCTAssertEqual(gentle?.low, 12)
    }

    func testMostlyFineSwapsOnlyWhatBothersIt() {
        var back = SoreArea(area: "back")
        back.feel = "fine"
        XCTAssertNil(back.swap("Deadlift", kit: "gym"))
        back.bother = ["Bending to lift"]
        XCTAssertEqual(back.swap("Deadlift", kit: "gym"), "Trap bar deadlift")
        XCTAssertNil(back.swap("Barbell row", kit: "gym"), "rows weren't ticked")
        XCTAssertEqual(back.swap("Deadlift", kit: "none"), "Glute bridge")
    }

    func testRunsBecomeRidesForASoreKnee() {
        var knee = SoreArea(area: "knee")
        knee.feel = "some"
        XCTAssertTrue(knee.noRuns)
        var a = PlanAnswers()
        a.goal = "fitter"; a.picks = ["Running", PlanKinds.weights]; a.days = [1, 3, 5]; a.level = 2; a.lifting = "some"
        a.areas = [knee]
        let p = PlanMaker.make(a, start: "2026-12-07")
        XCTAssertFalse(p.activities.contains { $0.type == "Run" })
        XCTAssertTrue(p.activities.contains { $0.type == "Cycle" })
        XCTAssertTrue(p.adjusted.contains("Runs → rides"))
        XCTAssertEqual(p.areas.map(\.area), ["knee"])
    }

    func testAHardRunMovesOffTheDayBeforeLegs() {
        let legs = PlanSession(weekday: 2, name: "Lower", moves: [PlanMove(exercise: "Squat", sets: 4, low: 6, high: 10)])
        let run = PlanActivity(type: "Run", days: [1], minutes: 30, effort: "hard")
        let out = PlanRules.spaceRuns([run], sessions: [legs])
        XCTAssertNotEqual(out[0].days, [1])
        XCTAssertFalse(out[0].days.contains { ($0 + 1) % 7 == 2 })
        // an easy one stays
        XCTAssertEqual(PlanRules.spaceRuns([PlanActivity(type: "Run", days: [1], minutes: 30, effort: "easy")], sessions: [legs])[0].days, [1])
    }

    func testSoreAreasRoundTripThroughThePlan() {
        var knee = SoreArea(area: "knee")
        knee.side = "right"; knee.bother = ["Lunges"]; knee.limits = "No deep bending"; knee.cleared = true
        var p = WorkoutPlan(goal: "muscle", experience: "some", kit: "gym", minutes: 60, focus: [], start: "2026-12-07",
                            sessions: [PlanSession(weekday: 1, name: "A", moves: [PlanMove(exercise: "Lunge", sets: 3, low: 8, high: 12)])])
        p.areas = [knee]; p.adjusted = ["Lunge → Reverse lunge"]; p.deloadSnooze = "2026-12-04"
        let back = WorkoutPlan(p.json)
        XCTAssertEqual(back?.areas, [knee])
        XCTAssertEqual(back?.adjusted, ["Lunge → Reverse lunge"])
        XCTAssertEqual(back?.deloadSnooze, "2026-12-04")
        XCTAssertEqual(knee.name, "right knee")
        XCTAssertEqual(knee.note, "Your right knee: No deep bending")
    }

    func testRepsLeftPainAndTheMorningAfter() {
        let m = PlanMove(exercise: "Chest press machine", sets: 3, low: 8, high: 12)
        let last: [(reps: Double, kg: Double)] = [(10, 40), (10, 40), (10, 40)]
        // not at the top, but 4 left: it felt easy, so up early
        let easy = Progression.target(m, last: last, deload: false, left: 4)
        XCTAssertTrue(easy.up)
        XCTAssertEqual(easy.kg, 42.5)
        // 1 left: stay, beat it
        XCTAssertFalse(Progression.target(m, last: last, deload: false, left: 1).up)
        // every set at the top goes up whatever's left
        let top: [(reps: Double, kg: Double)] = [(12, 40), (12, 40), (12, 40)]
        XCTAssertTrue(Progression.target(m, last: top, deload: false, left: 0).up)
        // a sore spot that hurt 4–5 last time holds the weight
        let held = Progression.target(m, last: top, deload: false, hold: "left knee")
        XCTAssertFalse(held.up)
        XCTAssertEqual(held.kg, 40)
        // still sore this morning: one set fewer, nothing going up
        let eased = Progression.target(m, last: top, deload: false, ease: "left knee")
        XCTAssertEqual(eased.sets, 2)
        XCTAssertFalse(eased.up)
    }

    func testSixtyFivePlusGetsBalanceWork() {
        let s = [PlanSession(weekday: 1, name: "A", moves: []), PlanSession(weekday: 3, name: "B", moves: []),
                 PlanSession(weekday: 5, name: "C", moves: []), PlanSession(weekday: 6, name: "D", moves: [])]
        let out = PlanRules.balanceWork(s)
        XCTAssertEqual(out.filter { $0.moves.contains { $0.exercise == "Heel-to-toe walk" } }.count, 3)
    }

    /// Their own routine (9 Dec): the bar is the best set of the first time at this weight, at least two above its
    /// lowest, and it stays there while they work up to it.
    func testTheirOwnRoutineGetsATarget() {
        typealias Sets = [(reps: Double, kg: Double)]
        let first: Sets = [(16, 86), (13, 86), (12, 86)]
        var m = Progression.ownMove("Chest flies", last: first, past: [first])
        XCTAssertEqual(m.high, 16)
        var t = Progression.target(m, last: first, deload: false)
        XCTAssertFalse(t.up)
        XCTAssertEqual(t.kg, 86)
        XCTAssertTrue(t.hint.contains("every set hits 16"), t.hint)
        // every set there: up by the step for a fly, and the bar didn't move on the way (16, 14, 13 in between)
        let top: Sets = [(16, 86), (16, 86), (16, 86)]
        m = Progression.ownMove("Chest flies", last: top, past: [top, [(16, 86), (14, 86), (13, 86)], first, [(12, 84), (12, 84), (12, 84)]])
        XCTAssertEqual(m.high, 16)
        t = Progression.target(m, last: top, deload: false)
        XCTAssertTrue(t.up)
        XCTAssertEqual(t.kg, 88)
        // three equal sets aren't the top straight away: two more reps first
        let flat: Sets = [(8, 60), (8, 60), (8, 60)]
        m = Progression.ownMove("Bench press", last: flat, past: [flat])
        XCTAssertEqual(m.high, 10)
        XCTAssertFalse(Progression.target(m, last: flat, deload: false).up)
    }
}
