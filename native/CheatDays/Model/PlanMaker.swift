import Foundation

/// What the New plan questions were answered with (4 Dec, design/new-plan-flow-mockup.html): what it's for, up to
/// three things they enjoy, which days (or how many, in order), how long, and how active they are now.
struct PlanAnswers {
    var goal: String = "move"          // move, fitter, stronger, muscle, run, steady
    var picks: [String] = []           // PlanKinds ids, in the order picked; "Other" for their own
    var own: String = ""               // their own activity's name
    var days: Set<Int> = [1, 3, 6]     // 0 Sunday … 6 Saturday
    var anyDays: Bool = false          // no set days: this many a week, done in order
    var perWeek: Int = 3
    var minutes: Int = 30              // 20, 30, 45, or 75 for an hour or more
    var level: Int = 0                 // 0 not much yet, 1 now and then, 2 most weeks, 3 a lot
    /// How long they've lifted, asked with weights (4 Dec): new, some, lots. Being active isn't lifting experience.
    var lifting: String = "new"
    var kit: String = "gym"            // gym, dumbbells, none (band for Strong and steady)
    var focus: [String] = []
    var keep: [JSON] = []
    /// Sore spots to work around (4 Dec), and their age from the profile: 65 and over gets balance work.
    var areas: [SoreArea] = []
    var age: Int = 0
}

/// Makes a week from the answers. Each thing picked gets at least a day; what the goal is about gets the rest
/// (weights for muscle or strength, runs for Start running, at most three of those), spread so the same thing
/// doesn't land on days side by side where it can be helped.
enum PlanMaker {
    struct Goal { let id: String; let title: String; let sub: String }
    static let goals: [Goal] = [
        Goal(id: "move", title: "Move more, feel better", sub: "A bit more active, most weeks"),
        Goal(id: "fitter", title: "Get fitter", sub: "More energy, less out of breath"),
        Goal(id: "stronger", title: "Get stronger", sub: "Lift more, feel solid"),
        Goal(id: "muscle", title: "Build muscle", sub: "Weights, with more of what you want"),
        Goal(id: "run", title: "Start running", sub: "Walk-run to 30 minutes in 8 weeks"),
        Goal(id: "steady", title: "Strong and steady", sub: "Gentle strength and balance, at home"),
    ]
    static let levels: [(title: String, sub: String)] = [
        ("Not much yet", "Or getting going again"), ("Now and then", "Something most months"),
        ("Most weeks", "Active 2 or 3 times a week"), ("I train a lot", "4 or more times a week"),
    ]

    /// Three that suit the goal, shown first; the first starts picked.
    static func suggested(_ goal: String) -> [String] {
        switch goal {
        case "fitter": return ["Running", "Classes / HIIT", "Cycling"]
        case "stronger", "muscle": return [PlanKinds.weights, "Running", "Yoga / Pilates"]
        case "run": return ["Running", PlanKinds.weights, "Yoga / Pilates"]
        case "steady": return [PlanKinds.steady, "Walking / hiking", "Yoga / Pilates"]
        default: return ["Walking / hiking", "Yoga / Pilates", "Cycling"]
        }
    }

    static func experience(_ level: Int) -> String { level >= 3 ? "lots" : level == 2 ? "some" : "new" }
    static func liftGoal(_ goal: String) -> String { goal == "stronger" ? "strength" : goal == "muscle" ? "muscle" : goal == "steady" ? "steady" : "fitness" }
    static func liftMinutes(_ m: Int) -> Int { m >= 75 ? 75 : m >= 60 ? 60 : m >= 45 ? 45 : 30 }

    /// How hard an activity starts: easy for anyone starting out, the kind's own once they train a lot.
    static func effort(_ level: Int, kind: PlanKinds.Kind?) -> String {
        level <= 1 ? "easy" : level == 2 ? "moderate" : (kind?.effort ?? "moderate")
    }

    /// The pick the goal is about, if it was picked.
    static func main(_ goal: String, picks: [String]) -> String? {
        let want: String? = ["stronger", "muscle"].contains(goal) ? PlanKinds.weights : goal == "run" ? "Running" : goal == "steady" ? PlanKinds.steady : nil
        if let want, picks.contains(want) { return want }
        return picks.first
    }

    /// How many days each pick gets out of n.
    static func shares(n: Int, picks: [String], goal: String) -> [String: Int] {
        var out: [String: Int] = [:]
        guard !picks.isEmpty else { return out }
        for p in picks { out[p] = 1 }
        var left: Int = max(0, n - picks.count)
        let lead: String? = main(goal, picks: picks)
        let leads: Bool = ["stronger", "muscle", "run", "steady"].contains(goal)
        if leads, let lead {
            // runs and Strong and steady: three a week is the plan; weights take every day going
            let cap: Int = lead == PlanKinds.weights ? 6 : 3
            let more: Int = min(left, max(0, cap - 1))
            out[lead, default: 1] += more; left -= more
        }
        // the rest take turns; with the goal's own capped and nothing else picked, the days left are rest days
        let others: [String] = leads ? picks.filter { $0 != lead } : (lead.map { l in [l] + picks.filter { $0 != l } } ?? picks)
        var i: Int = 0
        while left > 0 && !others.isEmpty && i < 50 {
            out[others[i % others.count], default: 1] += 1; left -= 1; i += 1
        }
        return out
    }

    /// The days in order (Monday first), and what goes on each: taking turns, so one thing isn't bunched up.
    static func spread(days: [Int], shares: [String: Int], picks: [String], goal: String) -> [Int: [String]] {
        var left: [String: Int] = shares
        let lead: String? = main(goal, picks: picks)
        let order: [String] = lead.map { l in [l] + picks.filter { $0 != l } } ?? picks
        var seq: [String] = []
        var guardN: Int = 0
        while left.values.contains(where: { $0 > 0 }) && guardN < 100 {
            for p in order where (left[p] ?? 0) > 0 { seq.append(p); left[p, default: 0] -= 1 }
            guardN += 1
        }
        var out: [Int: [String]] = [:]
        guard !days.isEmpty else { return out }
        for (i, p) in seq.enumerated() { out[days[i % days.count], default: []].append(p) }
        return out
    }

    static func mondayFirst(_ days: [Int]) -> [Int] { days.sorted { ($0 + 6) % 7 < ($1 + 6) % 7 } }

    static func make(_ a: PlanAnswers, start: String) -> WorkoutPlan {
        var picks: [String] = Array(a.picks.prefix(3))
        if picks.isEmpty { picks = [suggested(a.goal)[0]] }
        if picks.contains(PlanKinds.weights) { picks.removeAll { $0 == PlanKinds.steady } }
        let dayList: [Int] = a.anyDays ? Training.weekdays(max(1, min(6, a.perWeek))) : mondayFirst(a.days.isEmpty ? [1, 3, 6] : Array(a.days))
        let plan: [Int: [String]] = spread(days: dayList, shares: shares(n: dayList.count, picks: picks, goal: a.goal), picks: picks, goal: a.goal)
        let daysOf: (String) -> [Int] = { (p: String) -> [Int] in mondayFirst(plan.filter { $0.value.contains(p) }.map(\.key)) }
        let exp: String = a.lifting

        var sessions: [PlanSession] = []
        var lines: [String] = []
        var goal: String = liftGoal(a.goal)
        let lift: [Int] = daysOf(PlanKinds.weights), steady: [Int] = daysOf(PlanKinds.steady)
        if !lift.isEmpty {
            if goal == "steady" { goal = "fitness" }
            let built: WorkoutPlan = WorkoutPlanner.build(goal: goal, days: lift.count, experience: exp, kit: a.kit, minutes: liftMinutes(a.minutes), focus: a.focus,
                                                          keep: a.keep, start: start, weekdays: lift, older: a.age >= 65, areas: a.areas)
            sessions = built.sessions; lines = built.adjusted
        } else if !steady.isEmpty {
            goal = "steady"
            let built: WorkoutPlan = WorkoutPlanner.build(goal: "steady", days: steady.count, experience: "new", kit: a.kit, minutes: 30, focus: [], keep: [],
                                                          start: start, weekdays: steady, areas: a.areas)
            sessions = built.sessions; lines = built.adjusted
        }
        var acts: [PlanActivity] = []
        for p in picks where p != PlanKinds.weights && p != PlanKinds.steady {
            let d: [Int] = daysOf(p)
            guard !d.isEmpty else { continue }
            if p == "Other" {
                guard !a.own.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
                acts.append(PlanActivity(type: "Other", name: a.own.trimmingCharacters(in: .whitespaces), days: d, minutes: min(60, a.minutes), effort: effort(a.level, kind: nil)))
                continue
            }
            guard let k = PlanKinds.kind(p), let t = k.type else { continue }
            let long: Bool = ["Team sport", "Tennis / padel"].contains(t)
            let starting: Bool = a.goal == "run" && t == "Run"
            acts.append(PlanActivity(type: t, days: d, minutes: starting ? 30 : long ? 60 : min(60, a.minutes), effort: starting ? "easy" : effort(a.level, kind: k),
                                     aim: starting ? "start" : ""))
        }
        // Sore spots (4 Dec, design/plan-injury-mockup-v2.html): runs become rides (walks, for a back) where running
        // bothers it.
        if let sore = a.areas.first(where: { $0.noRuns }) {
            for i in acts.indices where acts[i].type == "Run" {
                acts[i].type = sore.area == "back" ? "Walk" : "Cycle"
                acts[i].effort = "easy"; acts[i].aim = ""
                let l: String = sore.area == "back" ? "Runs → walks" : "Runs → rides"
                if !lines.contains(l) { lines.append(l) }
            }
        }
        // a hard run never the day before heavy legs
        if !a.anyDays { acts = PlanRules.spaceRuns(acts, sessions: sessions, allowed: dayList) }
        var order: [String] = []
        if a.anyDays {
            for d in dayList {
                for s in sessions where s.weekday == d { order.append(s.id) }
                for x in acts where x.days.contains(d) { order.append(x.id) }
            }
        }
        var made: WorkoutPlan = WorkoutPlan(goal: goal, experience: goal == "steady" ? "new" : exp, kit: a.kit, minutes: liftMinutes(a.minutes), focus: a.focus,
                                            start: WorkoutPlan.monday(start), sessions: sessions, activities: acts, order: order, at: 0, since: order.isEmpty ? "" : start)
        made.areas = a.areas
        made.adjusted = lines
        return made
    }

    /// Their own routines as the week (4 Dec, design/own-routines-plan-mockup.html): each on the days given, the
    /// routine itself linked so changing it changes the plan.
    static func fromRoutines(_ placed: [(routine: JSON, days: [Int])], start: String) -> WorkoutPlan {
        var sessions: [PlanSession] = []
        for (r, days) in placed {
            for d in days {
                sessions.append(PlanSession(weekday: d, name: str(r["name"]), moves: movesOf(r), routineId: str(r["id"])))
            }
        }
        return WorkoutPlan(goal: "muscle", experience: "some", kit: "gym", minutes: 60, focus: [], start: WorkoutPlan.monday(start), sessions: sessions)
    }

    /// Their own routines in the order they do them, with rest days (nil) where they put them.
    static func inOrder(_ steps: [JSON?], start: String) -> WorkoutPlan {
        var sessions: [PlanSession] = []
        var order: [String] = []
        for (i, r) in steps.enumerated() {
            guard let r else { order.append("rest"); continue }
            // the same routine twice in the cycle is one day of the plan, done twice
            if let s = sessions.first(where: { $0.routineId == str(r["id"]) }) { order.append(s.id); continue }
            let s = PlanSession(weekday: Training.weekdays(6)[i % 6], name: str(r["name"]), moves: movesOf(r), routineId: str(r["id"]))
            sessions.append(s); order.append(s.id)
        }
        return WorkoutPlan(goal: "muscle", experience: "some", kit: "gym", minutes: 60, focus: [], start: WorkoutPlan.monday(start), sessions: sessions,
                           order: order, at: 0, since: start)
    }

    static func movesOf(_ r: JSON) -> [PlanMove] {
        list(r["exercises"]).map { (e: JSON) -> PlanMove in
            let reps: Int = Int(num(e["reps"]) ?? 8)
            return PlanMove(exercise: str(e["exercise"]), sets: Int(num(e["sets"]) ?? 3), low: reps, high: reps + 2)
        }
    }
}
