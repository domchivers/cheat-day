import Foundation

/// Gym and runs on the watch (4 Dec, design/watch-app-v5-mockup.html screens 2 to 5). A gym session lives on the
/// phone, as the phone's own does: the watch shows it, and each Done, rest change and Finish is sent there, so the
/// phone's Workouts, lock screen and the watch always show the same session. A run, ride, walk or hike is tracked on
/// the watch alone and sent to the phone when it's done, to land in Workouts with its map and heart rate.
extension WatchKey {
    /// The watch asks for the gym page: a WatchGym comes back. Also in the application context while a session's on.
    static let gym = "gym"
    /// Something done in a session (WatchGymAction): the WatchGym after it comes back.
    static let gymDo = "gymDo"
    /// A finished WatchRun, sent with transferUserInfo so it gets there even if the phone is away for now.
    static let run = "run"
}

/// The gym page: ways to start, the session under way, and the exercises to add from.
struct WatchGym: Codable, Equatable {
    /// Today's from the plan first, then routines, then the plan's other days. "Empty session" is the watch's own.
    var starts: [Start]
    var live: Live?
    var restSeconds: Int
    /// Exercises done lately, newest first, to add to a session.
    var recent: [String]
    /// A word for the watch to show once, like a new best.
    var note: String?

    struct Start: Codable, Equatable, Identifiable {
        /// "plan:<session id>", or a routine's id.
        var id: String
        var name: String
        /// "Today in your plan · 5", "Last done Monday".
        var line: String
        var today: Bool
    }

    struct Live: Codable, Equatable {
        /// When it started (ms since 1970): which session an action is for.
        var startedAt: Double
        var name: String
        /// When the rest ends (ms since 1970), if one is running.
        var restUntil: Double?
        var lifts: [Lift]

        /// The first set not done yet, top to bottom.
        var next: (lift: Int, set: Int)? {
            for (i, l) in lifts.enumerated() { if let j = l.sets.firstIndex(where: { !$0.done }) { return (i, j) } }
            return nil
        }
        var setsDone: Int { lifts.reduce(0) { $0 + $1.sets.filter(\.done).count } }
        var volume: Double { lifts.reduce(0) { $0 + $1.sets.filter(\.done).reduce(0) { $0 + $1.reps * $1.kg } } }
    }

    struct Lift: Codable, Equatable {
        var name: String
        var sets: [LiftSet]
        /// Last time's set at each place ("57.5 × 8"), empty where there wasn't one.
        var last: [String]
        /// The best set ever ("62.5 × 6"), or empty.
        var best: String
        /// What the crown moves the weight by.
        var step: Double
        /// "Go up to 88 kg", when last time earned it (9 Dec); nil otherwise, and from a phone that doesn't send it.
        var aim: String? = nil
    }

    struct LiftSet: Codable, Equatable {
        var reps: Double
        var kg: Double
        var done: Bool
        var pb: Bool
    }
}

/// Something done on the watch in a gym session.
struct WatchGymAction: Codable, Equatable {
    enum Kind: String, Codable { case start, tick, rest, skipRest, add, finish, discard }
    var kind: Kind
    /// start: a Start's id, or "empty".
    var start: String? = nil
    /// Everything but start: the session it's for, so an old tap can't land on a new session.
    var startedAt: Double? = nil
    /// tick: which set, done at what.
    var lift: Int? = nil
    var set: Int? = nil
    var kg: Double? = nil
    var reps: Double? = nil
    /// rest: seconds more (or less, when negative).
    var seconds: Double? = nil
    /// add: the exercise.
    var exercise: String? = nil
    /// finish: what the watch measured.
    var kcal: Double? = nil
    var heart: [WatchBeat]? = nil
}

/// A heart rate reading: seconds into the workout, and beats a minute.
struct WatchBeat: Codable, Equatable {
    var t: Double
    var bpm: Double
}

/// A point of a route: seconds into the workout, and whether a pause came just before it.
struct WatchPoint: Codable, Equatable {
    var lat: Double
    var lon: Double
    var t: Double
    var alt: Double?
    var gap: Bool
}

/// A run, ride, walk or hike done on the watch.
struct WatchRun: Codable, Equatable {
    /// "run", "ride", "walk" or "hike" (the phone's MoveKind).
    var kind: String
    var start: Date
    var end: Date
    /// Moving time, pauses left out.
    var seconds: Double
    var meters: Double
    var kcal: Double
    var route: [WatchPoint]
    var heart: [WatchBeat]
    /// The workout's id in Apple Health, when it was saved there, so the phone doesn't bring it in a second time.
    var health: String?
}
