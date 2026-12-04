import Foundation

/// One exercise in a plan: how many sets, and the rep range to work in.
struct PlanMove: Identifiable, Equatable {
    var id = UUID()
    var exercise: String
    var sets: Int
    var low: Int
    var high: Int

    init(exercise: String, sets: Int, low: Int, high: Int) {
        self.exercise = exercise; self.sets = sets; self.low = low; self.high = max(low, high)
    }
    init(_ j: JSON) {
        exercise = str(j["exercise"])
        sets = Int(num(j["sets"]) ?? 3)
        low = Int(num(j["low"]) ?? 8)
        high = max(low, Int(num(j["high"]) ?? Double(low + 2)))
    }
    var json: JSON { ["exercise": exercise, "sets": sets, "low": low, "high": high] }
}

/// One training day in the week.
struct PlanSession: Identifiable, Equatable {
    var id: String
    var weekday: Int          // 0 Sunday … 6 Saturday
    var name: String
    var moves: [PlanMove]
    /// Their own routine, when the day is one (4 Dec, design/own-routines-plan-mockup.html): the routine itself is
    /// what's started and shown, so changing it changes the plan too. The moves here are a copy for the week's sums.
    var routineId: String? = nil

    init(id: String = uid(), weekday: Int, name: String, moves: [PlanMove], routineId: String? = nil) {
        self.id = id; self.weekday = weekday; self.name = name; self.moves = moves; self.routineId = routineId
    }
    init(_ j: JSON) {
        id = str(j["id"]).isEmpty ? uid() : str(j["id"])
        weekday = Int(num(j["weekday"]) ?? 1)
        name = str(j["name"])
        moves = list(j["moves"]).map(PlanMove.init)
        routineId = str(j["routineId"]).isEmpty ? nil : str(j["routineId"])
    }
    var json: JSON {
        var j: JSON = ["id": id, "weekday": weekday, "name": name, "moves": moves.map(\.json)]
        if let routineId { j["routineId"] = routineId }
        return j
    }
    /// About how long it takes: each set and the rest after it (3 min for the first two, the big lifts; 2 for the rest)
    /// and 5 minutes to warm up, to the nearest 5.
    var minutes: Int {
        let sets: Double = moves.enumerated().reduce(0) { (t: Double, m: (offset: Int, element: PlanMove)) -> Double in t + Double(m.element.sets) * (m.offset < 2 ? 3 : 2) }
        return max(15, Int(((sets + 5) / 5).rounded()) * 5)
    }
}

/// A training week that repeats in blocks; the last week of each block is an easier one.
struct WorkoutPlan: Equatable {
    var goal = "muscle"        // muscle, strength, fitness
    var experience = "some"
    var kit = "gym"
    var minutes = 60
    var focus: [String] = []
    var start: String          // the Monday of week 1
    var weeks = 6
    var sessions: [PlanSession]
    /// Everything that isn't a weights session: runs, classes, matches (25 Nov, design/plan-any-workout-mockup.html).
    /// A plan can be only these.
    var activities: [PlanActivity] = []
    /// In order, not on weekdays (4 Dec): the sessions' and activities' ids in the order they're done, "rest" for a
    /// rest day in the cycle. Empty: the plan is on weekdays. `at` is the one up now, current since `since`.
    var order: [String] = []
    var at: Int = 0
    var since: String = ""
    /// This week's days changed by hand (4 Dec): a date and what's on it instead, as plan ids; empty is a day off.
    /// Saved with the plan, so the watch and other devices see a swap or a day off too.
    var changes: [String: [String]] = [:]

    init(goal: String, experience: String, kit: String, minutes: Int, focus: [String], start: String, weeks: Int = 6, sessions: [PlanSession], activities: [PlanActivity] = [],
         order: [String] = [], at: Int = 0, since: String = "") {
        self.goal = goal; self.experience = experience; self.kit = kit; self.minutes = minutes; self.focus = focus
        self.start = start; self.weeks = weeks; self.sessions = sessions; self.activities = activities
        self.order = order; self.at = at; self.since = since
        sort()
    }

    init?(_ any: Any?) {
        guard let j = any as? JSON, !list(j["sessions"]).isEmpty || !list(j["activities"]).isEmpty else { return nil }
        activities = list(j["activities"]).map(PlanActivity.init)
        goal = str(j["goal"]).isEmpty ? "muscle" : str(j["goal"])
        experience = str(j["experience"]).isEmpty ? "some" : str(j["experience"])
        kit = str(j["kit"]).isEmpty ? "gym" : str(j["kit"])
        minutes = Int(num(j["minutes"]) ?? 60)
        focus = j["focus"] as? [String] ?? []
        start = str(j["start"])
        weeks = max(2, Int(num(j["weeks"]) ?? 6))
        sessions = list(j["sessions"]).map(PlanSession.init)
        order = (j["order"] as? [Any] ?? []).map { "\($0)" }
        at = Int(num(j["at"]) ?? 0)
        since = str(j["since"])
        changes = ((j["changes"] as? [String: Any]) ?? [:]).mapValues { (v: Any) -> [String] in ((v as? [Any]) ?? []).map { "\($0)" } }
        sort()
    }

    var json: JSON {
        ["goal": goal, "experience": experience, "kit": kit, "minutes": minutes, "focus": focus, "start": start, "weeks": weeks,
         "sessions": sessions.map(\.json), "activities": activities.map(\.json), "order": order, "at": at, "since": since, "changes": changes, "updatedAt": ISO.now()]
    }

    // MARK: in order

    var inOrder: Bool { !order.isEmpty }
    /// The id up now in an in-order plan ("rest" for a rest day), or nil on weekdays.
    var current: String? { order.isEmpty ? nil : order[((at % order.count) + order.count) % order.count] }
    /// The one after the current, or after that.
    func upNext(_ ahead: Int = 1) -> String? { order.isEmpty ? nil : order[(((at + ahead) % order.count) + order.count) % order.count] }
    func sessionNamed(_ id: String) -> PlanSession? { sessions.first { $0.id == id } }
    func activityNamed(_ id: String) -> PlanActivity? { activities.first { $0.id == id } }
    /// What an id in the order is called: "Push", "Run", "Rest day".
    func label(of id: String) -> String { id == "rest" ? "Rest day" : sessionNamed(id)?.name ?? activityNamed(id)?.label ?? "" }

    /// The cycle moved on past what's been done since the current one came up: each done one moves it on to the next,
    /// from the day after; a rest day moves on once its day has passed. `done` says what was done on a date: a weights
    /// session, and the kinds of activity logged.
    func advanced(today: String, done: (String) -> (lifted: Bool, types: Set<String>)) -> WorkoutPlan {
        guard !order.isEmpty else { return self }
        var p: WorkoutPlan = self
        if p.since.isEmpty { p.since = today }
        var steps: Int = 0
        while steps < order.count * 3 {
            steps += 1
            guard let cur = p.current, p.since <= today else { break }
            if cur == "rest" {
                guard p.since < today else { break }
                p.at = (p.at + 1) % order.count; p.since = DayKey.shift(p.since, days: 1)
                continue
            }
            var found: String? = nil
            var d: String = p.since, n: Int = 0
            while d <= today && n < 60 {
                let o = done(d)
                let hit: Bool
                if p.sessionNamed(cur) != nil { hit = o.lifted }
                else if let a = p.activityNamed(cur) { hit = a.type == "Other" ? !o.types.subtracting(["Gym weights"]).isEmpty : o.types.contains(a.type) }
                else { hit = true }   // an id that's gone: skip past it
                if hit { found = d; break }
                d = DayKey.shift(d, days: 1); n += 1
            }
            guard let f = found else { break }
            p.at = (p.at + 1) % order.count; p.since = DayKey.shift(f, days: 1)
        }
        return p
    }

    /// The activities planned on a date's weekday.
    func activities(on date: String) -> [PlanActivity] {
        let wd: Int = DayKey.weekday(date)
        return activities.filter { $0.days.contains(wd) }
    }
    /// Every weekday with something on it.
    var activeDays: Set<Int> { Set(sessions.map(\.weekday)).union(activities.flatMap(\.days)) }
    /// The next day after a date with something planned, and what: a session, its activities, or both.
    func nextDay(after date: String) -> (date: String, session: PlanSession?, activities: [PlanActivity])? {
        for i in 1...7 {
            let d: String = DayKey.shift(date, days: i)
            let s: PlanSession? = session(on: d), a: [PlanActivity] = activities(on: d)
            if s != nil || !a.isEmpty { return (d, s, a) }
        }
        return nil
    }

    /// Monday first, Sunday last.
    mutating func sort() { sessions.sort { ($0.weekday + 6) % 7 < ($1.weekday + 6) % 7 } }

    static func monday(_ date: String) -> String { DayKey.shift(date, days: -((DayKey.weekday(date) + 6) % 7)) }

    func week(on date: String) -> Int {
        let days = Calendar.current.dateComponents([.day], from: DayKey.date(start), to: DayKey.date(Self.monday(date))).day ?? 0
        return days < 0 ? 1 : (days / 7) % weeks + 1
    }
    func isDeload(on date: String) -> Bool { weeks >= 4 && week(on: date) == weeks }
    func session(on date: String) -> PlanSession? {
        if let c = current { return sessionNamed(c) }
        return sessions.first { $0.weekday == DayKey.weekday(date) }
    }
    func next(after date: String) -> (date: String, session: PlanSession)? {
        for i in 1...7 { let d = DayKey.shift(date, days: i); if let s = session(on: d) { return (d, s) } }
        return nil
    }

    var title: String {
        var seen = Set<String>(), names: [String] = []
        for s in sessions {
            let n = s.name.replacingOccurrences(of: " A", with: "").replacingOccurrences(of: " B", with: "")
            if seen.insert(n).inserted { names.append(n) }
        }
        if activities.isEmpty {
            return names.prefix(3).joined(separator: " / ") + ", \(sessions.count) day\(sessions.count == 1 ? "" : "s")"
        }
        // with activities: what's in it by kind, as the card says it ("Run, weights, yoga · 5 days")
        var kinds: [String] = sessions.isEmpty ? [] : [goal == "steady" ? "strong and steady" : "weights"]
        for a in activities where !kinds.contains(a.label.lowercased()) { kinds.append(a.label.lowercased()) }
        let n: Int = activeDays.count
        return kinds.prefix(4).joined(separator: ", ").capitalizedFirst + " · \(n) day\(n == 1 ? "" : "s")"
    }

    /// Planned hard sets a week for each muscle.
    var volume: [String: Int] { WorkoutPlanner.volume(sessions) }
}

/// A run, a class, a match: something in the plan's week that isn't a weights session, on its days, for so long.
struct PlanActivity: Identifiable, Equatable {
    var id: String
    var type: String          // one of Activities.all: "Run", "Yoga / stretch", "Team sport" …
    var name: String          // their own name for it, for "Other" (empty: the type's)
    var days: [Int]           // 0 Sunday … 6 Saturday
    var minutes: Int
    var effort: String        // easy, moderate, hard
    /// What it's for: "" just keep it up, or "start" for Start running (RunStart), timed by the app.
    var aim: String = ""

    init(id: String = uid(), type: String, name: String = "", days: [Int], minutes: Int, effort: String, aim: String = "") {
        self.id = id; self.type = type; self.name = name; self.days = days; self.minutes = minutes; self.effort = effort; self.aim = aim
    }
    var startRunning: Bool { type == "Run" && aim == "start" }
    init(_ j: JSON) {
        id = str(j["id"]).isEmpty ? uid() : str(j["id"])
        type = str(j["type"]).isEmpty ? "Other" : str(j["type"])
        name = str(j["name"])
        days = ((j["days"] as? [Any]) ?? []).compactMap { (v: Any) -> Int? in num(v).map { Int($0) } }
        minutes = Int(num(j["minutes"]) ?? 30)
        effort = str(j["effort"]).isEmpty ? "moderate" : str(j["effort"])
        aim = str(j["aim"])
    }
    var json: JSON { ["id": id, "type": type, "name": name, "days": days, "minutes": minutes, "effort": effort, "aim": aim] }

    /// What it's called: their name, or the tile's ("Yoga / stretch" is Yoga).
    var label: String { !name.isEmpty ? name : startRunning ? "Start running" : PlanKinds.kind(type: type)?.short ?? type }
    var symbol: String { PlanKinds.kind(type: type)?.symbol ?? Activities.symbol(type) }
    /// "30 min, easy"
    var line: String { "\(minutes) min, \(effort)" }
    /// "Tue and Sat"
    var dayNames: String { PlanKinds.dayNames(days) }
}

/// What's in your week: the tiles a plan starts from, each an activity you log (or weights, or Strong and steady),
/// with the time and effort it starts at.
enum PlanKinds {
    struct Kind { let id: String; let short: String; let symbol: String; let type: String?; let minutes: Int; let effort: String }
    static let weights = "Weights", steady = "Strong and steady"
    static let all: [Kind] = [
        Kind(id: "Running", short: "Run", symbol: "figure.run", type: "Run", minutes: 30, effort: "moderate"),
        Kind(id: weights, short: "Weights", symbol: "dumbbell.fill", type: nil, minutes: 45, effort: "moderate"),
        Kind(id: "Yoga / Pilates", short: "Yoga", symbol: "figure.yoga", type: "Yoga / stretch", minutes: 45, effort: "moderate"),
        Kind(id: "Cycling", short: "Cycle", symbol: "figure.outdoor.cycle", type: "Cycle", minutes: 45, effort: "moderate"),
        Kind(id: "Swimming", short: "Swim", symbol: "figure.pool.swim", type: "Swim", minutes: 30, effort: "moderate"),
        Kind(id: "Classes / HIIT", short: "Class", symbol: "figure.boxing", type: "HIIT", minutes: 45, effort: "hard"),
        Kind(id: "Team sport", short: "Team sport", symbol: "sportscourt.fill", type: "Team sport", minutes: 60, effort: "hard"),
        Kind(id: "Racket sport", short: "Tennis", symbol: "figure.tennis", type: "Tennis / padel", minutes: 60, effort: "moderate"),
        Kind(id: "Climbing", short: "Climb", symbol: "figure.climbing", type: "Climbing", minutes: 60, effort: "moderate"),
        Kind(id: "Dance", short: "Dance", symbol: "figure.dance", type: "Dance", minutes: 45, effort: "moderate"),
        Kind(id: "Walking / hiking", short: "Walk", symbol: "figure.walk", type: "Walk", minutes: 30, effort: "moderate"),
        Kind(id: steady, short: "Strong and steady", symbol: "chair.fill", type: nil, minutes: 30, effort: "easy"),
    ]
    static func kind(_ id: String) -> Kind? { all.first { $0.id == id } }
    static func kind(type: String) -> Kind? { all.first { $0.type == (type == "Hike" ? "Walk" : type) } }

    /// Days for something new, off the ones already taken where it can be: weekends first, then midweek.
    static func freeDays(_ count: Int, taken: Set<Int>) -> [Int] {
        let order: [Int] = [6, 0, 2, 4, 3, 5, 1]
        var out: [Int] = order.filter { !taken.contains($0) }
        out += order.filter { taken.contains($0) }
        return Array(out.prefix(max(1, count))).sorted { ($0 + 6) % 7 < ($1 + 6) % 7 }
    }

    /// "Tue and Sat", "Mon, Wed and Fri"
    static func dayNames(_ days: [Int]) -> String {
        let names: [String] = days.sorted { ($0 + 6) % 7 < ($1 + 6) % 7 }.map { Calendar.current.shortWeekdaySymbols[$0] }
        guard names.count > 1, let last = names.last else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }

    /// A word for the day before a hard run or match, the way a coach would put it, or nil when the week's fine.
    static func tips(sessions: [PlanSession], activities: [PlanActivity]) -> [String] {
        var out: [String] = []
        let legs: [Int] = sessions.filter { s in ["Full body", "Lower", "Legs", "Steady"].contains { s.name.hasPrefix($0) } }.map(\.weekday)
        for a in activities where ["Run", "Team sport", "HIIT"].contains(a.type) {
            for d in a.days where legs.contains((d + 6) % 7) {
                let day: String = Calendar.current.weekdaySymbols[d]
                out.append("\(a.label) on \(day) is the day after legs, so it may feel heavy. Fine if you take it easy.")
            }
        }
        let busy: Int = Set(sessions.map(\.weekday)).union(activities.flatMap(\.days)).count
        if busy == 7 { out.append("Nothing's left as a rest day. One easy day a week helps you come back stronger.") }
        return out
    }
}

/// Which muscle an exercise trains, and how many hard sets a week to aim for.
enum Muscles {
    static let shown = ["Chest", "Back", "Shoulders", "Arms", "Legs", "Core"]
    static func group(_ name: String) -> String? {
        let n = name.lowercased()
        return ExerciseLibrary.groups.first { $0.1.contains { $0.lowercased() == n } }?.0
    }
    /// About 10 a week to start, 14 with some experience, 18 for the experienced; arms and core get a lot from the big lifts.
    static func target(_ group: String, experience: String) -> Int {
        let base = experience == "new" ? 10 : experience == "lots" ? 18 : 14
        return group == "Arms" || group == "Core" ? Int(Double(base) * 0.6) : base
    }
}

/// Builds a plan: a split for the days they have, rep ranges for the goal, trimmed to the time they've got,
/// extra work for the muscles they want more of, and their own routines kept in with the gaps filled.
enum WorkoutPlanner {
    static let maxMoves = [30: 4, 45: 5, 60: 6, 75: 8]
    static let focusOptions = ["Glutes", "Legs", "Chest", "Back", "Shoulders", "Arms", "Core"]
    private static let lowerDays = ["Lower", "Legs", "Full body A", "Full body B"]
    private static let upperDays = ["Upper", "Push", "Pull", "Full body A", "Full body B"]
    private static let focusMoves: [String: (String, [String])] = [
        "Glutes": ("Hip thrust", lowerDays), "Legs": ("Leg extension", lowerDays), "Core": ("Hanging leg raise", lowerDays),
        "Chest": ("Incline dumbbell press", ["Upper", "Push", "Full body A", "Full body B"]),
        "Back": ("Seated cable row", ["Upper", "Pull", "Full body A", "Full body B"]),
        "Shoulders": ("Lateral raise", ["Upper", "Push", "Full body A", "Full body B"]),
        "Arms": ("Dumbbell curl", upperDays)
    ]

    static func ranges(goal: String, compound: Bool) -> (Int, Int) {
        switch goal {
        case "strength": return compound ? (3, 6) : (8, 12)
        case "fitness": return compound ? (8, 12) : (12, 15)
        default: return compound ? (6, 10) : (10, 15)
        }
    }

    static func session(_ template: String, goal: String, experience: String, kit: String, minutes: Int, focus: [String]) -> PlanSession {
        if goal == "steady" {
            let steady: [PlanMove] = Training.steady(template, kit: kit).map { PlanMove(exercise: $0.name, sets: $0.sets, low: $0.low, high: $0.high) }
            return PlanSession(weekday: 1, name: template, moves: steady)
        }
        var moves = Training.moves(template, experience: experience, kit: kit).enumerated().map { pair -> PlanMove in
            let r = ranges(goal: goal, compound: pair.offset < 2)
            let sets = goal == "strength" && pair.offset < 2 ? pair.element.sets + 1 : goal == "fitness" ? min(3, pair.element.sets) : pair.element.sets
            return PlanMove(exercise: pair.element.name, sets: sets, low: r.0, high: r.1)
        }
        let cap = maxMoves[minutes] ?? 6
        if moves.count > cap { moves = Array(moves.prefix(cap)) }
        for f in focus {
            guard let fm = focusMoves[f], fm.1.contains(template) else { continue }
            let n = Training.swap(fm.0, kit: kit)
            if !moves.contains(where: { $0.exercise == n }) { let r = ranges(goal: goal, compound: false); moves.append(PlanMove(exercise: n, sets: 3, low: r.0, high: r.1)) }
        }
        return PlanSession(weekday: 1, name: template, moves: moves)
    }

    static func build(goal: String, days: Int, experience: String, kit: String, minutes: Int, focus: [String], keep: [JSON], start: String, weekdays: [Int]? = nil) -> WorkoutPlan {
        let n = max(1, min(6, days))
        // the days they picked, Monday first; or the usual spread for that many
        var picked: [Int]? = nil
        if let w = weekdays, w.count == n { picked = w.sorted { (x: Int, y: Int) -> Bool in (x + 6) % 7 < (y + 6) % 7 } }
        // a band is only a Strong and steady choice; the gym plans do it as bodyweight
        let kit: String = goal != "steady" && kit == "band" ? "none" : kit
        if goal == "steady" {
            let wds: [Int] = picked ?? Training.weekdays(n)
            let steady: [PlanSession] = (0..<n).map { (i: Int) -> PlanSession in
                var s: PlanSession = session(i % 2 == 0 ? "Steady A" : "Steady B", goal: goal, experience: "new", kit: kit, minutes: minutes, focus: [])
                s.weekday = wds[i % wds.count]
                return s
            }
            return WorkoutPlan(goal: goal, experience: "new", kit: kit, minutes: minutes, focus: [], start: WorkoutPlan.monday(start), sessions: steady)
        }
        var sessions: [PlanSession] = keep.prefix(n).map { r in
            PlanSession(weekday: 1, name: str(r["name"]), moves: list(r["exercises"]).map { e in
                let reps = Int(num(e["reps"]) ?? 8)
                return PlanMove(exercise: str(e["exercise"]), sets: Int(num(e["sets"]) ?? 3), low: reps, high: reps + 2)
            })
        }
        if sessions.isEmpty {
            sessions = Training.split(n).map { session($0, goal: goal, experience: experience, kit: kit, minutes: minutes, focus: focus) }
        } else {
            // fill the gaps: each extra day is the one that does most for the muscles still short of their sets
            let pool = ["Lower", "Upper", "Legs", "Push", "Pull", "Full body A", "Full body B"].map { session($0, goal: goal, experience: experience, kit: kit, minutes: minutes, focus: focus) }
            while sessions.count < n {
                let now = volume(sessions)
                guard let best = pool.max(by: { score($0, now, experience) < score($1, now, experience) }) else { break }
                sessions.append(PlanSession(weekday: 1, name: best.name, moves: best.moves))
            }
        }
        let wds: [Int] = picked ?? Training.weekdays(n)
        for i in sessions.indices { sessions[i].weekday = wds[i % wds.count] }
        return WorkoutPlan(goal: goal, experience: experience, kit: kit, minutes: minutes, focus: focus, start: WorkoutPlan.monday(start), sessions: sessions)
    }

    static func volume(_ sessions: [PlanSession]) -> [String: Int] {
        var v: [String: Int] = [:]
        for s in sessions { for m in s.moves { if let g = Muscles.group(m.exercise) { v[g, default: 0] += m.sets } } }
        return v
    }

    static func score(_ s: PlanSession, _ current: [String: Int], _ experience: String) -> Int {
        var c = current, total = 0
        for m in s.moves {
            guard let g = Muscles.group(m.exercise) else { continue }
            // a muscle with nothing yet counts double, so a missing leg day beats more upper body
            total += min(m.sets, max(0, Muscles.target(g, experience: experience) - c[g, default: 0])) * (current[g, default: 0] == 0 ? 2 : 1)
            c[g, default: 0] += m.sets
        }
        return total
    }
}

/// Double progression: work up the rep range at one weight; when every set reaches the top, the weight goes up.
struct Target { let reps: Int; let kg: Double; let sets: Int; let hint: String; let up: Bool }

enum Progression {
    static func step(_ name: String, kg: Double) -> Double {
        let n = name.lowercased()
        if ["dumbbell", "goblet", "curl", "raise", "fly", "extension", "arnold", "kettlebell"].contains(where: { n.contains($0) }) { return 2 }
        if ["squat", "deadlift", "leg press", "hip thrust"].contains(where: { n.contains($0) }) { return kg >= 40 ? 5 : 2.5 }
        return 2.5
    }

    static func snap(_ kg: Double, _ step: Double) -> Double { max(step, (kg / step).rounded() * step) }

    static func target(_ m: PlanMove, last: [(reps: Double, kg: Double)]?, deload: Bool) -> Target {
        let sets = deload ? max(1, (m.sets + 1) / 2) : m.sets
        let range: String = m.low == m.high ? "\(m.low)" : "\(m.low)–\(m.high)"
        guard let last, !last.isEmpty else {
            if Training.unweighted.contains(m.exercise) {
                return Target(reps: m.low, kg: 0, sets: sets, hint: "New: aim for \(range) reps, slow and steady. Hold onto something whenever you like.", up: false)
            }
            return Target(reps: m.low, kg: 0, sets: sets, hint: "New: pick a weight you could lift about \(m.high) times, then aim for \(range) reps.", up: false)
        }
        let kg = last.map { $0.kg }.max() ?? 0
        let said = last.map { Fmt.one($0.reps) }.joined(separator: ", ")
        let lowest = Int(last.map { $0.reps }.min() ?? 0)
        let top = last.allSatisfy { $0.reps >= Double(m.high) }
        if deload {
            let k = kg > 0 ? snap(kg * 0.9, step(m.exercise, kg: kg)) : 0
            return Target(reps: m.low, kg: k, sets: sets, hint: "Easier week: fewer sets\(k > 0 ? " at \(Fmt.kg(k)) kg" : ""). Leave plenty in the tank so you come back stronger.", up: false)
        }
        if kg <= 0 {
            return top ? Target(reps: m.high, kg: 0, sets: sets, hint: "You hit \(said) last time. Add a set, or slow each rep down to make it harder.", up: true)
                       : Target(reps: max(m.low, min(m.high, lowest + 1)), kg: 0, sets: sets, hint: "Last time \(said). Aim for one more rep on each set.", up: false)
        }
        if top {
            let k = kg + step(m.exercise, kg: kg)
            return Target(reps: m.low, kg: k, sets: sets, hint: "Go up to \(Fmt.kg(k)) kg. You hit \(said) at \(Fmt.kg(kg)) kg last time, the top of \(range).", up: true)
        }
        return Target(reps: max(m.low, min(m.high, lowest + 1)), kg: kg, sets: sets,
                      hint: "Stay at \(Fmt.kg(kg)) kg and beat last time (\(said)). When every set hits \(m.high), the weight goes up.", up: false)
    }
}

extension Store {
    var workoutPlan: WorkoutPlan? { WorkoutPlan(dict(doc["prefs"])["workoutPlan"]) }

    func saveWorkoutPlan(_ plan: WorkoutPlan?) {
        perform(["type": "workoutPlan", "plan": plan?.json ?? NSNull()], syncAfter: 2)
    }

    /// The routine a plan day is, if it's one of theirs and still there.
    func routine(for ps: PlanSession) -> JSON? {
        guard let rid = ps.routineId else { return nil }
        return routines.first { str($0["id"]) == rid }
    }

    /// A plan day's exercises as they are now: their routine's, for one of theirs, else the plan's own.
    func moves(of ps: PlanSession) -> [PlanMove] {
        guard let r = routine(for: ps) else { return ps.moves }
        return list(r["exercises"]).map { (e: JSON) -> PlanMove in
            let reps: Int = Int(num(e["reps"]) ?? 8)
            return PlanMove(exercise: str(e["exercise"]), sets: Int(num(e["sets"]) ?? 3), low: reps, high: reps + 2)
        }
    }

    /// What was done on a date, for moving an in-order plan on: a weights session, and the kinds logged.
    func doneOn(_ date: String) -> (lifted: Bool, types: Set<String>) {
        let ws: [JSON] = workouts(on: date)
        return (ws.contains { !list($0["lifts"]).isEmpty }, Set(ws.map { str($0["type"]) }))
    }

    /// An in-order plan moved on past what's been done; saved only when it moved.
    func moveCycleOn() {
        guard let p = workoutPlan, p.inOrder else { return }
        let n: WorkoutPlan = p.advanced(today: today) { (d: String) -> (lifted: Bool, types: Set<String>) in self.doneOn(d) }
        if n.at != p.at || n.since != p.since { saveWorkoutPlan(n) }
    }

    /// Changing this week's days (a swap, a day off, a workout moved), saved with the plan; past weeks' dropped.
    func changeDays(_ edit: (inout [String: [String]]) -> Void) {
        guard var p = workoutPlan else { return }
        let mon: String = WorkoutPlan.monday(today)
        p.changes = p.changes.filter { $0.key >= mon }
        edit(&p.changes)
        saveWorkoutPlan(p)
    }

    /// Skip the one up now in an in-order plan: the next comes up today.
    func skipCurrent() {
        guard var p = workoutPlan, p.inOrder else { return }
        p.at = (p.at + 1) % p.order.count; p.since = today
        saveWorkoutPlan(p)
    }

    /// A planned day as a live session, with this week's targets filled in. One of their own routines starts as the
    /// routine does, from last time's sets, so finishing it can update the routine as ever.
    func startPlanSession(_ ps: PlanSession, plan: WorkoutPlan) {
        if let r = routine(for: ps) { startSession(r); return }
        let deload = plan.isDeload(on: today)
        let exercises = ps.moves.map { m -> LiveExercise in
            let t = Progression.target(m, last: lastSets(m.exercise), deload: deload)
            return LiveExercise(name: m.exercise, sets: (0..<max(1, t.sets)).map { _ in LiveSet(reps: Double(t.reps), kg: t.kg) })
        }
        saveSession(LiveSession(startedAt: Double(nowMs()), name: ps.name, routineId: "plan:\(ps.id)", exercises: exercises))
    }

    func liftedOn(_ date: String) -> Bool { workouts(on: date).contains { !list($0["lifts"]).isEmpty } }

    /// Hard sets done since Monday, for each muscle.
    var setsThisWeek: [String: Int] {
        cached("setsWeek-" + today) {
            var v: [String: Int] = [:]
            let mon = WorkoutPlan.monday(today)
            for i in 0..<7 {
                let d = DayKey.shift(mon, days: i)
                if d > today { break }
                for w in workouts(on: d) {
                    for l in list(w["lifts"]) {
                        guard let g = Muscles.group(str(l["exercise"])) else { continue }
                        v[g, default: 0] += max(list(l["detail"]).count, Int(num(l["sets"]) ?? 0))
                    }
                }
            }
            return v
        }
    }
}
