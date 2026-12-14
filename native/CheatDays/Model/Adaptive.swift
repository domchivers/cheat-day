import Foundation

/// The weekly check-in's maths, kept apart from the record so it can be tested on real numbers: the weight rate from
/// the right weigh-ins, whether it's off the goal for long enough to act on, and how a change spreads over the week.
/// From the owner's adaptive check-in spec (design/adaptive-calorie-checkin.md).
enum Adaptive {
    static let kcalPerKg = 7700.0
    static let maxStep = 150.0, deadZone = 75.0, swingKg = 0.8

    struct Reading: Equatable { let day: String; let kg: Double; var usual = true }

    /// The weight rate and how it was got: which readings counted, which were left out, and whether the latest
    /// one sits so far off the earlier trend that it's likely water.
    struct Rate {
        let perWeek: Double
        let used: [Reading]
        let left: [Reading]         // on the chart but not counted: another day than the weigh-in day
        let method: String          // "last 5 Saturdays", "last 4 weeks"
        var swing: Double? = nil    // kg the latest reading sits off the earlier trend, when it's over 0.8
        var eased: [Reading] = []   // counted, but for less: over half a kilo off the middle line through them all
        var perDay: Double { perWeek / 7 }
    }

    /// Least squares through the readings, x in days from the first; with weights, a reading counts for that much.
    static func line(_ pts: [Reading], weights: [Double]? = nil) -> (slope: Double, intercept: Double)? {
        guard pts.count >= 2, let first = pts.first else { return nil }
        let t0: Double = DayKey.date(first.day).timeIntervalSince1970 / 86400
        let xs: [Double] = pts.map { DayKey.date($0.day).timeIntervalSince1970 / 86400 - t0 }, ys: [Double] = pts.map(\.kg)
        let ws: [Double] = weights?.count == pts.count ? (weights ?? []) : Array(repeating: 1.0, count: pts.count)
        let sw: Double = ws.reduce(0, +)
        guard sw > 0 else { return nil }
        let mx: Double = xs.indices.reduce(0.0) { $0 + ws[$1] * xs[$1] } / sw
        let my: Double = xs.indices.reduce(0.0) { $0 + ws[$1] * ys[$1] } / sw
        let den: Double = xs.indices.reduce(0.0) { $0 + ws[$1] * pow(xs[$1] - mx, 2) }
        guard den > 0 else { return nil }
        let slope: Double = xs.indices.reduce(0.0) { $0 + ws[$1] * (xs[$1] - mx) * (ys[$1] - my) } / den
        return (slope, my - slope * mx)
    }

    /// How much each reading counts (7 Dec: the 80.75 after a bigger week tilted six Saturdays). The middle line through
    /// them all (the median of every pair's slope) isn't moved by one high or low reading; a reading over 0.6 kg off
    /// it counts for less the further off it is. Under five readings there's too little to tell, so all count. The
    /// latest always counts in full: whether that one's water is the swing check's call.
    static let easeKg = 0.6
    static func steadied(_ pts: [Reading]) -> [Double] {
        let all: [Double] = Array(repeating: 1.0, count: pts.count)
        guard pts.count >= 5, let first = pts.first else { return all }
        func med(_ a: [Double]) -> Double { let b = a.sorted(), m = b.count / 2; return b.count % 2 == 1 ? b[m] : (b[m - 1] + b[m]) / 2 }
        let t0: Double = DayKey.date(first.day).timeIntervalSince1970 / 86400
        let xs: [Double] = pts.map { DayKey.date($0.day).timeIntervalSince1970 / 86400 - t0 }
        var slopes: [Double] = []
        for a in pts.indices { for b in pts.indices where b > a && xs[b] > xs[a] { slopes.append((pts[b].kg - pts[a].kg) / (xs[b] - xs[a])) } }
        guard !slopes.isEmpty else { return all }
        let slope: Double = med(slopes)
        let base: Double = med(pts.indices.map { pts[$0].kg - slope * xs[$0] })
        return pts.indices.map { i -> Double in
            let off: Double = abs(pts[i].kg - (base + slope * xs[i]))
            return off <= easeKg || i == pts.count - 1 ? 1 : pow(easeKg / off, 2)
        }
    }

    /// With a weigh-in day: the latest 6 readings on it. Without one: every reading in the last 4 weeks (6 when there
    /// aren't 4), unusual-looking ones dropped. A reading marked "something was different" counts like any other
    /// (14 Dec: half the owner's Saturdays were "no toilet", so the rate came from three of seven and read flat while
    /// they were losing); the mark is a note, and one far off the line is eased by steadied() whatever it's marked. Needs 3 readings over 2 weeks or more.
    static func rate(_ all: [Reading], weighDay: Int?, end: String) -> Rate? {
        let rows = all.filter { $0.day <= end && $0.day >= DayKey.shift(end, days: -70) }.sorted { $0.day < $1.day }
        var used: [Reading], method: String
        if let wd = weighDay {
            used = Array(rows.filter { DayKey.weekday($0.day) == wd }.suffix(6))
            method = "last \(used.count) \(Calendar.current.weekdaySymbols[wd])s"
        } else {
            let usual = rows
            let odd = usual.count >= 4 ? Trend.fit(days: usual.map(\.day), values: usual.map(\.kg)).odd : Array(repeating: false, count: usual.count)
            let kept = usual.indices.filter { !odd[$0] }.map { usual[$0] }
            let four = kept.filter { $0.day >= DayKey.shift(end, days: -28) }
            used = four.count >= 4 ? four : kept.filter { $0.day >= DayKey.shift(end, days: -42) }
            method = four.count >= 4 ? "last 4 weeks" : "last 6 weeks"
        }
        guard used.count >= 3, let first = used.first, let last = used.last,
              DayKey.date(last.day).timeIntervalSince(DayKey.date(first.day)) >= 14 * 86400 - 3600,
              line(used) != nil else { return nil }
        let weights: [Double] = steadied(used)
        guard let fit = line(used, weights: weights) else { return nil }
        let left = rows.filter { r in r.day >= first.day && !used.contains(r) }
        var rate = Rate(perWeek: fit.slope * 7, used: used, left: left, method: method)
        rate.eased = used.indices.filter { weights[$0] < 1 }.map { used[$0] }
        // the latest reading against the line through the ones before it
        if used.count >= 4, let before = line(Array(used.dropLast())) {
            let x = (DayKey.date(last.day).timeIntervalSince1970 - DayKey.date(first.day).timeIntervalSince1970) / 86400
            let off = last.kg - (before.intercept + before.slope * x)
            if abs(off) > swingKg { rate.swing = off }
        }
        return rate
    }

    /// The weekday they usually weigh on: 70% or more of the days with a weigh-in over the last 8 weeks (at least 4),
    /// so a Saturday weigher's midweek readings stay off the line without them finding the setting. Nil for daily weighers.
    static func usualDay(_ all: [Reading], end: String) -> Int? {
        let days = Set(all.filter { $0.day <= end && $0.day > DayKey.shift(end, days: -56) }.map(\.day))
        guard days.count >= 4 else { return nil }
        let counts = Dictionary(grouping: days, by: DayKey.weekday).mapValues(\.count)
        guard let best = counts.max(by: { ($0.value, -$0.key) < ($1.value, -$1.key) }), Double(best.value) >= Double(days.count) * 0.7 else { return nil }
        return best.key
    }

    /// How far from the goal still counts as on it, in kg a week: 0.15% of body weight losing, 0.1% holding or gaining.
    static func tolerance(want: Double, kg: Double) -> Double { kg * (want < 0 ? 0.0015 : 0.001) }

    static func off(_ pace: Double, want: Double, tol: Double) -> Bool { abs(pace - want) > tol }

    /// So far off that one week is enough: twice the goal (losing 0.9 on a 0.45 goal), or going the wrong way.
    static func farOff(_ pace: Double, want: Double, tol: Double) -> Bool { abs(pace - want) >= max(abs(want), 2 * tol) }

    /// The change to the daily average budget: nothing under 75, never more than 150 at once.
    static func step(target: Double, now: Double) -> Double? {
        let d = target - now
        guard abs(d) >= deadZone else { return nil }
        return min(maxStep, max(-maxStep, d))
    }

    /// A daily change as the week's budgets: the week's total spread over every day but the treat day, rounded to 25.
    static func spread(_ change: Double, budget: Int, days: [Int: Int], treat: Int?) -> (budget: Int, days: [Int: Int]) {
        let n = treat == nil ? 7.0 : 6.0
        let per = Int((change * 7 / n / 25).rounded() * 25)
        var out: [Int: Int] = [:]
        for (d, v) in days where d != treat { out[d] = v + per }
        if let t = treat { out[t] = days[t] ?? budget }   // the treat day keeps what it had, even when it was the everyday budget
        return (budget + per, out)
    }

    // MARK: a budget change gets time to show (7 Dec: raised one week, the check-in said take it off the next)

    /// The week's average daily budget in a record.
    static func average(_ d: JSON) -> Double {
        let days: JSON = dict(d["dayBudgets"])
        return (0...6).reduce(0.0) { $0 + (pos(days[String($1)]) ?? pos(d["budget"]) ?? 1600) } / 7
    }

    /// Kept with the record whenever the average budget moves by 20 kcal or more: the day, from what to what, and who
    /// did it. Several changes on one day are one entry; back where it started is none. The last 20.
    static func note(_ d: inout JSON, was: Double?, op: JSON, today: String) {
        guard let was else { return }
        let now: Double = average(d)
        guard abs(now - was) >= 20 else { return }
        var log: [JSON] = list(d["budgetLog"])
        let type: String = str(op["type"])
        var entry: JSON = ["day": today, "from": Int(was.rounded()), "to": Int(now.rounded()),
                           "by": type == "checkIn" ? "checkIn" : type == "override" ? "helper" : "you"]
        if let last = log.last, str(last["day"]) == today {
            log.removeLast()
            entry["from"] = last["from"] ?? Int(was.rounded())
            if abs(now - (num(entry["from"]) ?? was)) < 20 { d["budgetLog"] = log; return }
        }
        log.append(entry)
        d["budgetLog"] = Array(log.suffix(20))
    }

    /// For a change made before the log was kept: the day the budget stepped, from each day's own budget against the
    /// same weekday a week earlier. Four days or more must step the same way by about the same amount, so a treat day
    /// or a day's workout isn't taken for one.
    static func inferChange(base: [String: Double], today: String) -> String? {
        var steps: [(ago: Int, by: Double)] = []
        for ago in 1...20 {
            let day: String = DayKey.shift(today, days: -ago)
            guard let b = base[day], let before = base[DayKey.shift(day, days: -7)], abs(b - before) >= 50 else { continue }
            steps.append((ago, b - before))
        }
        guard let first = steps.first else { return nil }
        let same = steps.filter { $0.ago <= first.ago + 6 && ($0.by > 0) == (first.by > 0) && abs($0.by - first.by) <= 60 }
        guard same.count >= 4, let oldest = same.map(\.ago).max() else { return nil }
        return DayKey.shift(today, days: -oldest)
    }

    /// Still too soon to judge a change. A 150 kcal step moves the scale about 0.14 kg a week, and one weigh-in swings
    /// about 0.4 kg, so a weekly weigher needs four weeks and four weigh-ins since; weighing most days (12 or more
    /// readings) gets there in three. Without the weigh-ins it stops waiting after six weeks.
    static func holdWeeks(changed: String, readings: [Reading]) -> Int { readings.filter { $0.day > changed }.count >= 12 ? 3 : 4 }
    static func holding(changed: String, readings: [Reading], today: String) -> Bool {
        let days: Double = DayKey.date(today).timeIntervalSince(DayKey.date(changed)) / 86400
        let since: Int = readings.filter { $0.day > changed && $0.day <= today }.count
        if since >= 12 { return days < 20.5 }
        if days < 27.5 { return true }
        return since < 4 && days < 41.5
    }
}

extension Store {
    /// What they picked: a weekday (0 Sunday … 6 Saturday), -1 for any day, or nil to let the app work it out.
    var weighDaySetting: Int? { num(dict(doc["prefs"])["weighDay"]).map { Int($0) } }
    /// The day of the week whose weigh-ins count, or nil when any day's do: their pick, or the day they usually weigh.
    var weighDay: Int? {
        if let s = weighDaySetting { return s < 0 ? nil : s }
        return Adaptive.usualDay(weighReadings, end: today)
    }
    func setWeighDay(_ d: Int?) { perform(["type": "weighDay", "day": d.map { $0 as Any } ?? NSNull()]) }

    var weighReadings: [Adaptive.Reading] {
        bodyRows.compactMap { r in pos(r["weight"]).map { Adaptive.Reading(day: str(r["day"]), kg: $0, usual: (r["usual"] as? Bool) != false) } }
    }

    /// The last time the budget changed: from the log, or for a change from before the log, worked out from History.
    var budgetChange: (day: String, from: Double?, to: Double?)? {
        if let e = list(doc["budgetLog"]).last, !str(e["day"]).isEmpty { return (str(e["day"]), num(e["from"]), num(e["to"])) }
        let eat: Bool = doc["eatBack"] as? Bool ?? false
        var base: [String: Double] = [:]
        for h in list(doc["history"]) {
            if let b = pos(h["budget"]) { base[str(h["date"])] = b - (eat ? (num(h["burned"]) ?? 0) : 0) }
        }
        guard let day = Adaptive.inferChange(base: base, today: DayKey.string(Date())) else { return nil }
        return (day, nil, nil)
    }

    func weightRate(asOf end: String? = nil) -> Adaptive.Rate? {
        Adaptive.rate(weighReadings, weighDay: weighDay, end: end ?? DayKey.string(Date()))
    }

    /// Whether a weigh-in was taken the usual way, and what was different when it wasn't. Kept in the record only:
    /// the scale table has no column for it.
    func markWeighIn(_ day: String, usual: Bool, why: [String] = []) {
        perform(["type": "body", "row": ["day": day, "usual": usual, "why": why] as JSON])
    }

    /// The weigh-in-day reading still waiting for a yes or no: one Apple Health brought in today or yesterday.
    var weighInToConfirm: (day: String, kg: Double, at: Date?)? {
        guard let wd = weighDay, let r = bodyRows.last(where: { pos($0["weight"]) != nil && str($0["day"]) <= today }),
              DayKey.weekday(str(r["day"])) == wd, str(r["day"]) >= DayKey.shift(today, days: -1),
              r["usual"] == nil || r["usual"] is NSNull, str(r["from"]) == "health" else { return nil }
        return (str(r["day"]), pos(r["weight"]) ?? 0, ISO.date(str(r["takenAt"])))
    }

    static func applyWeighDayOp(_ op: JSON, to d: inout JSON) {
        guard str(op["type"]) == "weighDay" else { return }
        var prefs = dict(d["prefs"])
        prefs["weighDay"] = op["day"] ?? NSNull()
        d["prefs"] = prefs
    }
}
