import Foundation

/// The new plan's rules (4 Dec, design/plan-rules-sheet.html, research_notes/.../evidence_program_design.md): sets
/// counted per muscle with helpers at half, weekly aims by how long they've lifted, a cap per session, and sore
/// spots worked around. All rules, no AI: the same answers always make the same plan.
enum MuscleWork {
    /// The muscles the week's table shows, in order.
    static let shown: [String] = ["Chest", "Back", "Shoulders", "Biceps", "Triceps", "Quads", "Hamstrings", "Glutes"]

    /// What a set of an exercise counts for: 1 for the muscle it mainly trains, 0.5 for each helper (Pelland 2026).
    static func work(_ name: String) -> [String: Double] {
        let n: String = name.lowercased()
        func has(_ words: [String]) -> Bool { words.contains { n.contains($0) } }
        if has(["rowing machine", "swing", "carry", "burpee", "box jump", "sled", "battle rope", "walk", "single-leg stand"]) { return [:] }
        if has(["leg curl"]) { return ["Hamstrings": 1] }
        if has(["leg extension", "wall sit"]) { return ["Quads": 1] }
        if has(["calf", "heel raise"]) { return ["Calves": 1] }
        if has(["hip thrust", "glute bridge", "side leg raise"]) { return ["Glutes": 1, "Hamstrings": 0.5] }
        if has(["romanian", "deadlift", "back extension"]) { return ["Hamstrings": 1, "Glutes": 0.5, "Back": 0.5] }
        if has(["squat", "leg press", "lunge", "step-up", "sit to stand"]) { return ["Quads": 1, "Glutes": 0.5] }
        if has(["skull", "pushdown", "tricep", "close-grip"]) { return ["Triceps": 1] }
        if has(["curl"]) { return ["Biceps": 1] }
        if has(["lateral raise", "front raise", "rear delt", "face pull", "upright row", "shrug"]) { return ["Shoulders": 1] }
        if has(["overhead press", "shoulder press", "arnold", "landmine"]) { return ["Shoulders": 1, "Triceps": 0.5] }
        if has(["row", "pulldown", "pull-up", "chin-up"]) { return ["Back": 1, "Biceps": 0.5] }
        if has(["bench", "chest press", "push-up", "fly", "crossover", "dip", "dumbbell press"]) { return ["Chest": 1, "Triceps": 0.5, "Shoulders": 0.5] }
        if has(["plank", "crunch", "leg raise", "dead bug", "bird dog", "twist", "rollout"]) { return ["Core": 1] }
        return [:]
    }

    /// Hard sets a week per muscle for a list of days' moves.
    static func volume(_ days: [[PlanMove]]) -> [String: Double] {
        var v: [String: Double] = [:]
        for moves in days { for m in moves { for (k, w) in work(m.exercise) { v[k, default: 0] += Double(m.sets) * w } } }
        return v
    }

    /// The weekly aim by how long they've lifted: under 6 months 6–10, to 2 years 10–16, longer 12–20.
    static func aim(_ experience: String) -> ClosedRange<Double> {
        experience == "new" ? 6...10 : experience == "lots" ? 12...20 : 10...16
    }

    /// The bigger lifts, which get the longer rest.
    static func compound(_ name: String) -> Bool {
        let n: String = name.lowercased()
        return ["squat", "deadlift", "bench", "overhead press", "shoulder press", "leg press", "pull-up", "chin-up", "hip thrust", "lunge",
                "barbell row", "t-bar", "chest press", "landmine", "dip"].contains { n.contains($0) }
    }
}

/// A sore or injured spot the plan works around, never treats.
struct SoreArea: Equatable, Identifiable {
    var id: String { area }
    var area: String              // shoulder, back, knee, hip, ankle, wrist
    var side: String = ""         // left, right, both; "" for the lower back
    var feel: String = "some"     // fine, some, hard
    var bother: [String] = []     // which moves bother it, from options(for:)
    var limits: String = ""       // what a physio said, word for word
    var flagged: Bool = false     // a warning sign ticked: left out until cleared
    var urgent: Bool = false
    var cleared: Bool = false     // they've been cleared to train it

    init(area: String) { self.area = area; side = area == "back" ? "" : "left" }
    init(_ j: JSON) {
        area = str(j["area"]); side = str(j["side"]); feel = str(j["feel"]).isEmpty ? "some" : str(j["feel"])
        bother = j["bother"] as? [String] ?? []; limits = str(j["limits"])
        flagged = j["flagged"] as? Bool ?? false; urgent = j["urgent"] as? Bool ?? false; cleared = j["cleared"] as? Bool ?? false
    }
    var json: JSON { ["area": area, "side": side, "feel": feel, "bother": bother, "limits": limits, "flagged": flagged, "urgent": urgent, "cleared": cleared] }

    /// Nothing that loads it until they've been cleared.
    var leftOut: Bool { (flagged && !cleared) || feel == "hard" }

    static let all: [(id: String, title: String, symbol: String)] = [
        ("shoulder", "Shoulder", "figure.arms.open"), ("back", "Lower back", "figure.walk"), ("knee", "Knee", "figure.run"),
        ("hip", "Hip", "figure.step.training"), ("ankle", "Ankle or foot", "shoeprints.fill"), ("wrist", "Elbow or wrist", "hand.raised.fill"),
    ]
    var title: String { Self.all.first { $0.id == area }?.title ?? area.capitalized }
    /// "left knee", "lower back".
    var name: String {
        let base: String = area == "back" ? "lower back" : area == "wrist" ? "elbow or wrist" : area
        if side.isEmpty || area == "back" { return base }
        if side == "both" { return area == "wrist" ? "elbows or wrists" : base + "s" }
        return side + " " + base
    }
    /// "Your left knee".
    var your: String { "Your " + name }

    static func options(for area: String) -> [String] {
        switch area {
        case "knee": return ["Deep squats", "Lunges", "Stairs and step-ups", "Jumping or running", "Kneeling"]
        case "back": return ["Bending to lift", "Squats", "Rows bent over", "Sit-ups and crunches", "Running"]
        case "shoulder": return ["Pressing overhead", "Bench and push-ups", "Dips", "Pull-ups", "Lifting out to the side"]
        case "hip": return ["Deep squats", "Lunges", "Running"]
        case "ankle": return ["Running", "Jumping", "Deep squats and lunges", "Calf raises"]
        default: return ["Curls", "Push-ups and pressing", "Gripping heavy weights"]
        }
    }

    /// The warning signs worth a professional's look before training it; the urgent ones last.
    static func flags(for area: String) -> (check: [String], urgent: [String]) {
        var c: [String] = ["Started with a fall, a pop or sudden swelling"]
        if ["knee", "hip", "ankle", "shoulder"].contains(area) { c.append("Locks, or gives way") }
        c += ["Aches at night, even at rest", "Getting worse week by week", "Hot, red and swollen, or a fever"]
        if area == "back" { c.append("Numbness or tingling spreading down a leg") }
        if ["shoulder", "wrist"].contains(area) { c.append("Numbness or tingling spreading down your arm") }
        c.append("Surgery, a fracture or a dislocation in the last year")
        let u: [String] = area == "back" ? ["New trouble controlling your bladder or bowels", "Numbness between your legs", "Both legs feel weak"] : []
        return (c, u)
    }

    /// The line on every workout move that uses it.
    var note: String {
        if !limits.trimmingCharacters(in: .whitespaces).isEmpty { return "\(your): \(limits.trimmingCharacters(in: .whitespaces))" }
        switch area {
        case "knee", "hip": return "\(your): to a depth that feels OK."
        case "back": return "\(your): keep it braced, to a range that feels OK."
        default: return "\(your): to a range that feels OK."
        }
    }

    /// For each area: a move that can bother it, what it becomes at a gym and at home, and which answer it goes with.
    /// Physio practice, not trials (Low on the rule sheet): a shorter range or a steadier move first, then a swap.
    static let swaps: [String: [(from: String, gym: String, home: String, option: String)]] = [
        "knee": [("Squat", "Box squat", "Box squat", "Deep squats"), ("Front squat", "Box squat", "Box squat", "Deep squats"),
                 ("Goblet squat", "Box squat", "Box squat", "Deep squats"), ("Hack squat", "Leg press", "Box squat", "Deep squats"),
                 ("Leg extension", "Wall sit", "Wall sit", "Deep squats"),
                 ("Bulgarian split squat", "Leg press", "Glute bridge", "Lunges"), ("Lunge", "Reverse lunge", "Reverse lunge", "Lunges"),
                 ("Step-up", "Leg press", "Glute bridge", "Stairs and step-ups"),
                 ("Box jump", "Rowing machine", "Glute bridge", "Jumping or running"), ("Burpee", "Rowing machine", "Glute bridge", "Jumping or running")],
        "back": [("Deadlift", "Trap bar deadlift", "Glute bridge", "Bending to lift"), ("Romanian deadlift", "Hip thrust", "Glute bridge", "Bending to lift"),
                 ("Back extension", "Bird dog", "Bird dog", "Bending to lift"),
                 ("Squat", "Leg press", "Box squat", "Squats"), ("Front squat", "Leg press", "Box squat", "Squats"),
                 ("Barbell row", "Chest-supported row", "Chest-supported row", "Rows bent over"), ("Bent-over row", "Chest-supported row", "Chest-supported row", "Rows bent over"),
                 ("T-bar row", "Chest-supported row", "Chest-supported row", "Rows bent over"), ("Dumbbell row", "Chest-supported row", "Chest-supported row", "Rows bent over"),
                 ("Crunch", "Dead bug", "Dead bug", "Sit-ups and crunches"), ("Russian twist", "Side plank", "Side plank", "Sit-ups and crunches"),
                 ("Hanging leg raise", "Dead bug", "Dead bug", "Sit-ups and crunches")],
        "shoulder": [("Overhead press", "Landmine press", "Incline push-up", "Pressing overhead"), ("Dumbbell shoulder press", "Landmine press", "Incline push-up", "Pressing overhead"),
                     ("Arnold press", "Landmine press", "Incline push-up", "Pressing overhead"), ("Overhead tricep extension", "Tricep pushdown", "Incline push-up", "Pressing overhead"),
                     ("Bench press", "Neutral-grip dumbbell press", "Neutral-grip dumbbell press", "Bench and push-ups"),
                     ("Incline bench press", "Neutral-grip dumbbell press", "Neutral-grip dumbbell press", "Bench and push-ups"),
                     ("Dumbbell bench press", "Neutral-grip dumbbell press", "Neutral-grip dumbbell press", "Bench and push-ups"),
                     ("Incline dumbbell press", "Neutral-grip dumbbell press", "Neutral-grip dumbbell press", "Bench and push-ups"),
                     ("Chest fly", "Machine chest press", "Incline push-up", "Bench and push-ups"), ("Push-up", "Incline push-up", "Incline push-up", "Bench and push-ups"),
                     ("Chest dip", "Machine chest press", "Incline push-up", "Dips"), ("Tricep dip", "Tricep pushdown", "Incline push-up", "Dips"),
                     ("Pull-up", "Lat pulldown", "Chest-supported row", "Pull-ups"), ("Chin-up", "Lat pulldown", "Chest-supported row", "Pull-ups"),
                     ("Upright row", "Face pull", "Rear delt fly", "Lifting out to the side"), ("Lateral raise", "Face pull", "Rear delt fly", "Lifting out to the side")],
        "hip": [("Squat", "Box squat", "Box squat", "Deep squats"), ("Front squat", "Box squat", "Box squat", "Deep squats"),
                ("Goblet squat", "Box squat", "Box squat", "Deep squats"), ("Hack squat", "Leg press", "Box squat", "Deep squats"),
                ("Deadlift", "Trap bar deadlift", "Glute bridge", "Deep squats"),
                ("Bulgarian split squat", "Leg press", "Glute bridge", "Lunges"), ("Lunge", "Step-up", "Step-up", "Lunges")],
        "ankle": [("Squat", "Leg press", "Glute bridge", "Deep squats and lunges"), ("Front squat", "Leg press", "Glute bridge", "Deep squats and lunges"),
                  ("Goblet squat", "Leg press", "Glute bridge", "Deep squats and lunges"), ("Hack squat", "Leg press", "Glute bridge", "Deep squats and lunges"),
                  ("Lunge", "Leg press", "Glute bridge", "Deep squats and lunges"), ("Bulgarian split squat", "Leg press", "Glute bridge", "Deep squats and lunges"),
                  ("Step-up", "Leg extension", "Glute bridge", "Deep squats and lunges"),
                  ("Calf raise", "Seated calf raise", "Seated calf raise", "Calf raises"), ("Heel raise", "Seated calf raise", "Seated calf raise", "Calf raises"),
                  ("Box jump", "Rowing machine", "Glute bridge", "Jumping"), ("Burpee", "Rowing machine", "Glute bridge", "Jumping")],
        "wrist": [("Barbell curl", "Hammer curl", "Hammer curl", "Curls"), ("Dumbbell curl", "Hammer curl", "Hammer curl", "Curls"),
                  ("Preacher curl", "Hammer curl", "Hammer curl", "Curls"), ("Cable curl", "Hammer curl", "Hammer curl", "Curls"),
                  ("Push-up", "Machine chest press", "Neutral-grip dumbbell press", "Push-ups and pressing"),
                  ("Bench press", "Machine chest press", "Neutral-grip dumbbell press", "Push-ups and pressing"),
                  ("Skull crusher", "Tricep pushdown", "Overhead tricep extension", "Push-ups and pressing"),
                  ("Close-grip bench press", "Tricep pushdown", "Overhead tricep extension", "Push-ups and pressing"),
                  ("Front squat", "Goblet squat", "Goblet squat", "Gripping heavy weights"), ("Deadlift", "Trap bar deadlift", "Glute bridge", "Gripping heavy weights"),
                  ("Farmer's carry", "Sled push", "Glute bridge", "Gripping heavy weights"), ("Chin-up", "Lat pulldown", "Chest-supported row", "Gripping heavy weights")],
    ]

    /// Whether a move is one that uses this area: one it would swap, or one it swaps in.
    func uses(_ exercise: String) -> Bool {
        let n: String = exercise.lowercased()
        let rows = Self.swaps[area] ?? []
        if rows.contains(where: { $0.from.lowercased() == n || $0.gym.lowercased() == n || $0.home.lowercased() == n }) { return true }
        // plain leg work for a knee, hip or ankle; pressing for a shoulder
        let extra: [String: [String]] = ["knee": ["leg press", "sit to stand"], "hip": ["leg press", "hip thrust", "sit to stand"], "ankle": ["calf"], "shoulder": ["overhead", "shoulder press", "chest press", "bench"]]
        return (extra[area] ?? []).contains { n.contains($0) }
    }

    /// What this move becomes for this area, if it changes: the swap for their answers, at a gym or at home.
    func swap(_ exercise: String, kit: String) -> String? {
        guard feel != "fine" || !bother.isEmpty else { return nil }
        let n: String = exercise.lowercased()
        guard let r = (Self.swaps[area] ?? []).first(where: { $0.from.lowercased() == n }) else { return nil }
        if feel == "fine" && !bother.contains(r.option) { return nil }
        return kit == "gym" ? r.gym : r.home
    }

    /// Runs become rides (or walks, for a back) when running's one of the things that bothers it, or it's left out.
    var noRuns: Bool {
        guard ["knee", "hip", "ankle", "back"].contains(area) else { return false }
        return leftOut || feel == "some" && area != "back" || bother.contains { $0.contains("Running") || $0 == "Jumping or running" }
    }
}

enum PlanRules {
    /// Rep ranges (rule sheet): big lifts 6–10, others 8–15; new lifters 8–12 on the big lifts; bodyweight and 65+
    /// 12–20; for "stronger", the main lifts 3–6; for "fitter", lighter.
    static func ranges(goal: String, compound: Bool, experience: String = "some", kit: String = "gym", older: Bool = false) -> (Int, Int) {
        switch goal {
        case "strength": return compound && experience != "new" && !older ? (3, 6) : (8, 12)
        case "fitness": return compound ? (8, 12) : (12, 15)
        default:
            if older || kit == "none" { return (12, 20) }
            if compound { return experience == "new" ? (8, 12) : (6, 10) }
            return (8, 15)
        }
    }

    /// Sets put where the week needs them (rule sheet: weekly aim by experience, no more than 10 a muscle in one
    /// session, 2 to 4 sets an exercise): a set added to the main move of a muscle short of its aim, or taken off one
    /// well over it, until it fits or nothing more can change.
    static func balance(_ sessions: [PlanSession], experience: String, minutes: Int = 60) -> [PlanSession] {
        var out: [PlanSession] = sessions
        let aim: ClosedRange<Double> = MuscleWork.aim(experience)
        func perSession(_ s: PlanSession, _ muscle: String) -> Double { MuscleWork.volume([s.moves])[muscle] ?? 0 }
        // no more than the time they've got allows: about 2.5 minutes a set with its rest, after a warm-up
        let most: Int = max(8, Int(Double(minutes - 5) / 2.5))
        func room(_ s: PlanSession) -> Bool { s.moves.reduce(0) { $0 + $1.sets } < most }
        for _ in 0..<60 {
            let v: [String: Double] = MuscleWork.volume(out.map(\.moves))
            var changed: Bool = false
            for m in MuscleWork.shown {
                let have: Double = v[m] ?? 0
                guard have > 0 else { continue }   // not in these days at all: nothing to add to
                if have < aim.lowerBound {
                    // the session with the least of it, its move that counts fully for it
                    let order: [Int] = out.indices.sorted { perSession(out[$0], m) < perSession(out[$1], m) }
                    for i in order where perSession(out[i], m) + 1 <= 10 && room(out[i]) {
                        if let j = out[i].moves.firstIndex(where: { (MuscleWork.work($0.exercise)[m] ?? 0) == 1 && $0.sets < 4 }) {
                            out[i].moves[j].sets += 1; changed = true; break
                        }
                    }
                } else if have > aim.upperBound + 2 {
                    let order: [Int] = out.indices.sorted { perSession(out[$0], m) > perSession(out[$1], m) }
                    for i in order {
                        if let j = out[i].moves.lastIndex(where: { (MuscleWork.work($0.exercise)[m] ?? 0) == 1 && $0.sets > 2 }) {
                            out[i].moves[j].sets -= 1; changed = true; break
                        }
                    }
                }
            }
            if !changed { break }
        }
        return out
    }

    /// The week worked around their sore spots: moves swapped, or left out where the area is, the swaps listed, more
    /// hip work for a knee, and the area's moves kept gentle once cleared. Returns the lines for "Adjusted for".
    static func adjust(_ sessions: [PlanSession], areas: [SoreArea], kit: String) -> (sessions: [PlanSession], lines: [String]) {
        guard !areas.isEmpty else { return (sessions, []) }
        var out: [PlanSession] = sessions
        var lines: [String] = []
        func line(_ l: String) { if !lines.contains(l) { lines.append(l) } }
        for area in areas {
            for i in out.indices {
                var moves: [PlanMove] = []
                for var m in out[i].moves {
                    if area.leftOut {
                        if area.uses(m.exercise) {
                            line("\(m.exercise): left out for now"); continue
                        }
                    } else if let to = area.swap(m.exercise, kit: kit), to != m.exercise {
                        line("\(m.exercise) → \(to)")
                        m.exercise = to
                    }
                    // cleared after a warning sign: the gentlest level, whatever their experience
                    if area.cleared && area.uses(m.exercise) { m.sets = min(m.sets, 2); m.low = 12; m.high = 15 }
                    if !moves.contains(where: { $0.exercise == m.exercise }) { moves.append(m) }
                }
                out[i].moves = moves
            }
            // a knee: more from the hips, where the day has legs in it
            if area.area == "knee" {
                let hip: String = kit == "none" ? "Glute bridge" : "Hip thrust"
                for i in out.indices where out[i].moves.contains(where: { MuscleWork.work($0.exercise)["Quads"] != nil || MuscleWork.work($0.exercise)["Hamstrings"] != nil }) {
                    if !out[i].moves.contains(where: { $0.exercise == hip }) {
                        out[i].moves.append(PlanMove(exercise: hip, sets: 3, low: 8, high: 15)); line("More hip work: \(hip)")
                    }
                }
            }
        }
        out.removeAll { $0.moves.isEmpty }
        return (out, lines)
    }

    /// 65 and over (WHO 2020): a balance move on up to three days a week.
    static func balanceWork(_ sessions: [PlanSession]) -> [PlanSession] {
        var out: [PlanSession] = sessions
        for i in out.indices.prefix(3) where !out[i].moves.contains(where: { $0.exercise == "Heel-to-toe walk" }) {
            out[i].moves.append(PlanMove(exercise: "Heel-to-toe walk", sets: 2, low: 10, high: 10))
        }
        return out
    }

    /// Days with legs in them.
    static func legDay(_ s: PlanSession) -> Bool { (MuscleWork.volume([s.moves])["Quads"] ?? 0) >= 3 }

    /// A hard run never the day before heavy legs (rule sheet, Schumann 2022): it moves to a free day where it can.
    static func spaceRuns(_ acts: [PlanActivity], sessions: [PlanSession], allowed: [Int] = Array(0...6)) -> [PlanActivity] {
        var out: [PlanActivity] = acts
        let legs: Set<Int> = Set(sessions.filter(legDay).map(\.weekday))
        for i in out.indices where out[i].type == "Run" && out[i].effort != "easy" {
            for (k, d) in out[i].days.enumerated() where legs.contains((d + 1) % 7) {
                let taken: Set<Int> = Set(sessions.map(\.weekday)).union(out.flatMap(\.days))
                if let f = PlanMaker.mondayFirst(allowed).first(where: { !taken.contains($0) && !legs.contains(($0 + 1) % 7) }) {
                    out[i].days[k] = f
                }
            }
            out[i].days = PlanMaker.mondayFirst(out[i].days)
        }
        return out
    }
}
