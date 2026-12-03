import XCTest
@testable import CheatDays

/// Gym and runs on the watch (4 Dec). Only what doesn't change the record: the messages, and the words worked out.
@MainActor
final class WatchWorkoutTests: XCTestCase {
    private func live() -> WatchGym.Live {
        let s = { (done: Bool) in WatchGym.LiftSet(reps: 8, kg: 60, done: done, pb: false) }
        return WatchGym.Live(startedAt: 1_764_800_000_000, name: "Push day", restUntil: nil, lifts: [
            WatchGym.Lift(name: "Bench press", sets: [s(true), s(true)], last: ["57.5 × 8", ""], best: "62.5 × 6", step: 2.5),
            WatchGym.Lift(name: "Chest fly", sets: [s(true), s(false), s(false)], last: [], best: "", step: 2)
        ])
    }

    func testGymGoesThereAndBack() {
        let g = WatchGym(starts: [WatchGym.Start(id: "plan:a", name: "Push day", line: "Today in your plan · 5", today: true)],
                         live: live(), restSeconds: 90, recent: ["Squat"], note: "New best: 60 kg × 8")
        XCTAssertEqual(WatchCoding.value(WatchGym.self, WatchCoding.data(g)), g)
    }

    func testNextSetIsTheFirstNotDone() {
        let l = live()
        XCTAssertEqual(l.next?.lift, 1)
        XCTAssertEqual(l.next?.set, 1)
        XCTAssertEqual(l.setsDone, 3)
        XCTAssertEqual(l.volume, 3 * 8 * 60)
    }

    func testActionGoesThereAndBack() {
        let a = WatchGymAction(kind: .finish, startedAt: 1_764_800_000_000, kcal: 212, heart: [WatchBeat(t: 5, bpm: 101)])
        XCTAssertEqual(WatchCoding.value(WatchGymAction.self, WatchCoding.data(a)), a)
    }

    func testRunGoesThereAndBack() {
        let start = Date(timeIntervalSince1970: 1_764_800_000)
        let r = WatchRun(kind: "run", start: start, end: start.addingTimeInterval(1308), seconds: 1300, meters: 3420, kcal: 241,
                         route: [WatchPoint(lat: -37.84, lon: 144.97, t: 0, alt: 12, gap: false)], heart: [WatchBeat(t: 10, bpm: 156)], health: "X")
        XCTAssertEqual(WatchCoding.value(WatchRun.self, WatchCoding.data(r)), r)
        XCTAssertNotNil(MoveKind(rawValue: r.kind), "the phone knows every kind the watch sends")
        for k in ["run", "ride", "walk", "hike"] { XCTAssertNotNil(MoveKind(rawValue: k)) }
    }

    func testLastDoneWords() {
        let today = "2026-12-04"   // a Friday
        XCTAssertEqual(WatchGymSide.dayWord("2026-12-03", today: today), "yesterday")
        XCTAssertEqual(WatchGymSide.dayWord("2026-11-30", today: today), WatchGymSide.weekday(1))
        XCTAssertFalse(WatchGymSide.dayWord("2026-11-10", today: today).isEmpty)
    }
}
