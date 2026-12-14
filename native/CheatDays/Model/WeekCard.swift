import Foundation

/// The week card (2 Dec, design/week-card-mockup.png v2). It replaced the week review that showed every day on a
/// rolling 7 days and said the same thing all week. Now it comes with the weekly check-in (one card, not two), and
/// mid-week only when a goal slips two days running. Each problem has one button that does the fix, and each card says
/// what's new since the last one.
struct WeekCard {
    enum Kind: Equatable { case monday, protein, budget }
    struct Stat { let value: String; let label: String; let ok: Bool }
    struct Change { let mark: String; let text: String; let up: Bool }

    let kind: Kind
    let title: String
    var stats: [Stat] = []
    /// The strip under the numbers, as Me's "On track." one: a bold opening and the rest.
    var strip: (bold: String, text: String, ok: Bool)? = nil
    var changes: [Change] = []
    /// kcal a day the check-in would change the budget by (its own sums), for the button.
    var step: Double? = nil
    /// The meal it's about (protein: where it drops), for the recipes it offers.
    var meal: String? = nil
    /// Weigh-ins over the last four weeks, oldest first, as (0…1 across, kg), and the plan's kg a week for its line.
    var trend: [(x: Double, kg: Double)] = []
    var want: Double? = nil
    /// Why, in full, behind "Why ›".
    var why: String = ""

    var good: Bool { strip?.ok ?? false }

    /// One week of logged days, added up.
    struct Totals { let days: Int; let under: Int; let proteinDays: Int; let protein: Double }

    static func totals(_ days: [WeekReview.Day], goal: Double?) -> Totals? {
        let d = days.filter { !$0.items.isEmpty }
        guard !d.isEmpty else { return nil }
        let p = d.map { $0.items.reduce(0) { $0 + WeekReview.protein($1) } }
        return Totals(days: d.count, under: d.filter { $0.kcal <= $0.budget + 50 }.count,
                      proteinDays: goal.map { g in p.filter { $0 >= g * 0.9 }.count } ?? 0,
                      protein: p.reduce(0, +) / Double(d.count))
    }

    /// Two days or more in a row (from yesterday back) over budget, or short on protein: what brings the card back
    /// mid-week. Over budget first, as it's the one the budget's about.
    static func slipping(_ recent: [WeekReview.Day], goal: Double?) -> (kind: Kind, days: Int)? {
        func run(_ miss: (WeekReview.Day) -> Bool) -> Int {
            var n = 0
            for d in recent { guard !d.items.isEmpty, miss(d) else { break }; n += 1 }
            return n
        }
        let over = run { $0.kcal > $0.budget + 50 }
        if over >= 2 { return (.budget, over) }
        if let g = goal, g > 0 {
            let short = run { d in d.items.reduce(0) { $0 + WeekReview.protein($1) } < g * 0.9 }
            if short >= 2 { return (.protein, short) }
        }
        return nil
    }

    /// The main meal protein drops at on the short days, against the other days: (meal, grams then, grams usually).
    static func dropMeal(short: [WeekReview.Day], other: [WeekReview.Day]) -> (meal: String, then: Double, usual: Double) {
        func avg(_ ds: [WeekReview.Day], _ m: String) -> Double {
            ds.isEmpty ? 0 : ds.map { d in d.items.filter { Meals.of($0) == m }.reduce(0) { $0 + WeekReview.protein($1) } }.reduce(0, +) / Double(ds.count)
        }
        let rows = ["Breakfast", "Lunch", "Dinner"].map { m in (meal: m, then: avg(short, m), usual: avg(other, m)) }
        // the biggest fall; with no other days to compare, the meal with the least
        let pick = other.isEmpty ? rows.min { $0.then < $1.then } : rows.max { ($0.usual - $0.then) < ($1.usual - $1.then) }
        return pick ?? ("Dinner", 0, 0)
    }

    /// Off the plan's line: which way, in its words ("more" is under the line: losing faster, or gaining too slowly).
    static func offTitle(more: Bool, want: Double) -> String {
        if want < 0 { return more ? "Faster than your plan." : "Slower than your plan." }
        if want > 0 { return more ? "Slower than your plan." : "Faster than your plan." }
        return more ? "Losing, on a plan to hold." : "Gaining, on a plan to hold."
    }

    /// With a budget change from the check-in, why it helps; without one, what the check-in said.
    static func offAdvice(more: Bool, pace: Double, c: CheckIn) -> String {
        guard c.step != nil else { return c.verdict }
        if more { return pace < 0 ? "A little more food protects your muscle." : "A little more food gets it moving." }
        return "A little less food gets it moving again."
    }

    /// To the hundredth when it has one, as the check-in shows it (14 Dec: a 0.25 goal read "−0.3" and −0.03 read "0").
    static func signed(_ v: Double) -> String {
        let cents: Int = Int((abs(v) * 100).rounded())
        let text: String = cents % 10 == 0 ? Fmt.one(Double(cents) / 100) : String(format: "%.2f", Double(cents) / 100)
        return "\(cents == 0 ? "" : v > 0 ? "+" : "−")\(text)"
    }

    /// Monday's card, with the check-in: the week's numbers, what changed since the week before, the weight line, and
    /// the check-in's own fix as a button.
    static func monday(review r: WeekReview, now: Totals, last: Totals?, earlierProtein: [Double], goal: Double?,
                       check c: CheckIn, best: (day: String, p: Double, kcal: Double)?, star: (name: String, p: Double, kcal: Double)?,
                       trend: [(x: Double, kg: Double)]) -> WeekCard {
        var stats = [Stat(value: "\(now.under)/\(now.days)", label: "in budget", ok: WeekReview.mostly(now.under, of: now.days))]
        if goal != nil { stats.append(Stat(value: "\(now.proteinDays)/\(now.days)", label: "protein", ok: WeekReview.mostly(now.proteinDays, of: now.days))) }
        let want = c.want ?? 0
        let weightOff = c.pace.map { Adaptive.off($0, want: want, tol: c.tol ?? 0.12) } ?? false
        if let pace = c.pace { stats.append(Stat(value: signed(pace), label: "kg a week", ok: !weightOff)) }

        // what's new since last week: protein, days in budget, the trend, a record
        var changes: [Change] = []
        if let l = last {
            let dp = now.protein - l.protein
            if abs(dp) >= 3 { changes.append(Change(mark: dp > 0 ? "↑" : "↓", text: "Protein \(dp > 0 ? "up" : "down") \(Int(abs(dp).rounded())) g a day since last week", up: dp > 0)) }
            let du = now.under - l.under
            if du != 0 { changes.append(Change(mark: du > 0 ? "↑" : "↓", text: "\(abs(du)) \(du > 0 ? "more" : "fewer") day\(abs(du) == 1 ? "" : "s") in budget", up: du > 0)) }
        }
        if earlierProtein.count >= 2, let top = earlierProtein.max(), now.protein > top + 1 {
            changes.append(Change(mark: "★", text: "Your best week for protein yet: \(Int(now.protein.rounded())) g a day", up: true))
        }
        if let b = best, changes.count < 3 {
            changes.append(Change(mark: "★", text: "Best day: \(b.day), \(Fmt.int(b.kcal)) kcal and \(Int(b.p.rounded())) g protein", up: true))
        }
        if let s = star, changes.count < 3 {
            changes.append(Change(mark: "♥", text: "\(s.name): \(Int(s.p.rounded())) g protein for \(Fmt.int(s.kcal)) kcal", up: true))
        }

        // the strip: the weight first (it's what the check-in is about), then the goal that's slipping, else on track
        let strip: (bold: String, text: String, ok: Bool)
        if weightOff, c.held, let pace = c.pace {
            strip = ("Giving it time.", "\(signed(pace)) kg a week against \(signed(want)). " + c.verdict, false)
        } else if weightOff, let pace = c.pace {
            let more = pace < want
            strip = (offTitle(more: more, want: want), "\(signed(pace)) kg a week against \(signed(want)). " + offAdvice(more: more, pace: pace, c: c), false)
        } else if !r.rows.allSatisfy(\.ok) {
            strip = ("Nearly there.", r.line.isEmpty ? r.tip : r.line, false)
        } else {
            strip = ("On track.", c.pace.map { "\(signed($0)) kg a week against \(signed(want)). Keep doing what you're doing." } ?? "Keep doing what you're doing.", true)
        }
        let title = strip.ok ? "A good week" : r.title
        return WeekCard(kind: .monday, title: title, stats: stats, strip: strip, changes: Array(changes.prefix(3)), step: c.step,
                        meal: r.plan, trend: trend, want: c.want, why: c.verdict.isEmpty ? r.tip : r.tip + "\n\nThis week's check-in: " + c.verdict)
    }
}

extension Store {
    /// Logged days from `from` to `to` days ago (1 is yesterday), newest first.
    func weekDays(_ from: Int, _ to: Int) -> [WeekReview.Day] {
        (from...to).compactMap { i -> WeekReview.Day? in
            guard let p = pastDay(DayKey.shift(today, days: -i)) else { return nil }
            return WeekReview.Day(items: p.items, budget: p.budget, kcal: p.kcal)
        }
    }

    /// The week card for Today, or none: Monday's with the check-in while it's waiting, otherwise one only when a goal
    /// has slipped two days running.
    var weekCard: WeekCard? {
        let goal = proteinGoal
        let c = checkIn
        if checkInDue, let r = weekReview, let now = WeekCard.totals(weekDays(1, 7), goal: goal) {
            let last = WeekCard.totals(weekDays(8, 14), goal: goal)
            let earlier = [(15, 21), (22, 28), (29, 35)].compactMap { WeekCard.totals(weekDays($0.0, $0.1), goal: goal)?.protein }
                + [last?.protein].compactMap { $0 }
            // the best day: the most protein on a day in budget
            let days = (1...7).compactMap { i -> (day: String, p: Double, kcal: Double)? in
                guard let p = pastDay(DayKey.shift(today, days: -i)), !p.items.isEmpty, p.kcal <= p.budget + 50 else { return nil }
                let name = DayKey.date(DayKey.shift(today, days: -i)).formatted(.dateTime.weekday(.wide))
                return (name, p.items.reduce(0) { $0 + WeekReview.protein($1) }, p.kcal)
            }
            let best = days.max { $0.p < $1.p }
            let star = WeekReview.favourite(weekDays(1, 7), where: WeekReview.proteinRich)
            return WeekCard.monday(review: r, now: now, last: last, earlierProtein: earlier, goal: goal, check: c,
                                   best: best, star: star, trend: weekTrendLine)
        }
        let recent = weekDays(1, 7)
        guard let slip = WeekCard.slipping(recent, goal: goal) else { return nil }
        let short = Array(recent.prefix(slip.days)), other = Array(recent.dropFirst(slip.days))
        if slip.kind == .protein, let g = goal {
            let d = WeekCard.dropMeal(short: short, other: other)
            let name = d.meal == "Lunch" ? "Lunches" : d.meal + "s"
            let usual = other.isEmpty ? "" : ", against \(Int(d.usual.rounded())) g your other days"
            return WeekCard(kind: .protein, title: "Protein's short the last \(slip.days) days",
                            strip: (bold: "\(name) are where it goes.", text: "About \(Int(d.then.rounded())) g on those days\(usual).", ok: false),
                            meal: d.meal,
                            why: "Your goal is \(Int(g.rounded())) g a day. \(name) averaged \(Int(d.then.rounded())) g of protein on the short days. A high-protein \(d.meal.lowercased()) closes most of the gap.")
        }
        let by = short.reduce(0) { $0 + $1.kcal - $1.budget } / Double(max(1, short.count))
        var tip = "About \(Fmt.int(by)) kcal over on those days."
        if let s = weekSwap { tip += " \(s.pick.name) instead of your \(s.food.lowercased()) saves \(Fmt.int(s.pick.saves)) kcal each time." }
        return WeekCard(kind: .budget, title: "Over budget the last \(slip.days) days",
                        strip: (bold: "One lighter meal would do it.", text: tip, ok: false), meal: Meals.now,
                        why: "Two days or more over budget in a row brings this card back. It goes once you're back in budget, or until Monday if you hide it.")
    }

    /// Weigh-ins over the last four weeks for the card's line, placed across 0…1 by date.
    var weekTrendLine: [(x: Double, kg: Double)] {
        let since = DayKey.shift(today, days: -28)
        let rows = bodyRows.compactMap { r -> (day: String, kg: Double)? in
            guard let kg = pos(r["weight"]), str(r["day"]) >= since, str(r["day"]) <= today else { return nil }
            return (str(r["day"]), kg)
        }
        guard rows.count >= 3 else { return [] }
        let start = DayKey.date(since).timeIntervalSince1970, span = DayKey.date(today).timeIntervalSince1970 - start
        return rows.map { (x: span > 0 ? (DayKey.date($0.day).timeIntervalSince1970 - start) / span : 0, kg: $0.kg) }
    }

    /// What hides the card: Monday's goes with the check-in itself; a mid-week one until next week or another slip.
    func weekCardKey(_ c: WeekCard) -> String {
        "\(checkIn.week)|\(c.kind == .monday ? "monday" : c.kind == .protein ? "protein" : "budget")"
    }
}
