import SwiftUI

/// The top of Workouts (4 Dec, design/workouts-home-redesign-mockup.html and own-routines-plan-mockup.html): this
/// week Monday to Sunday with the bars, planned days as dashed outlines, then one Today card: today's workout with
/// one Start, a rest day with a walk, done, or the invitation to a plan.

/// One thing on a plan's day: a weights day, or a run, class or walk.
enum PlanItem: Identifiable {
    case session(PlanSession)
    case activity(PlanActivity)
    var id: String {
        switch self {
        case .session(let s): return "s-" + s.id
        case .activity(let a): return "a-" + a.id
        }
    }
    var planId: String {
        switch self {
        case .session(let s): return s.id
        case .activity(let a): return a.id
        }
    }
}

extension PlanBuilder.Step: Identifiable { var id: Int { rawValue } }

extension WorkoutPlan {
    static func days(_ from: String, _ to: String) -> Int {
        Calendar.current.dateComponents([.day], from: DayKey.date(from), to: DayKey.date(to)).day ?? 0
    }

    /// What's on a date from today on, with this week's changes (a swap, a day off, a workout moved).
    func items(on date: String, today: String) -> [PlanItem] {
        if let ids = changes[date] { return ids.compactMap { item(id: $0) } }
        return planned(on: date, today: today)
    }

    /// What the plan itself has on a date, before any change. On weekdays, that weekday's; in order, the cycle counted
    /// on from the one up now (nothing before it comes up: today, once today's is done; tomorrow, with today off).
    func planned(on date: String, today: String) -> [PlanItem] {
        if inOrder {
            var base: String = since > today ? since : today
            if date > today && base == today && changes[today]?.isEmpty == true { base = DayKey.shift(today, days: 1) }
            guard date >= base, let id = upNext(Self.days(base, date)), id != "rest" else { return [] }
            return item(id: id).map { [$0] } ?? []
        }
        let wd: Int = DayKey.weekday(date)
        return sessions.filter { $0.weekday == wd }.map { PlanItem.session($0) } + activities(on: date).map { PlanItem.activity($0) }
    }

    func item(id: String) -> PlanItem? {
        if let s = sessionNamed(id) { return .session(s) }
        return activityNamed(id).map { PlanItem.activity($0) }
    }

    /// How many workouts a week the plan has: its days, or the cycle's share of a week.
    var perWeek: Int {
        guard inOrder else { return activeDays.count }
        let busy: Int = order.filter { $0 != "rest" }.count
        // with no rest days in the cycle, it's as many a week as they said; with them, the cycle's share of 7 days
        guard order.contains("rest") else { return max(1, min(7, busy)) }
        return max(1, min(7, Int((Double(busy) * 7 / Double(max(1, order.count))).rounded(.down))))
    }
}

extension Store {
    func planLabel(_ x: PlanItem) -> String {
        switch x {
        case .session(let s): return s.name
        case .activity(let a): return a.label
        }
    }
    func planSymbol(_ x: PlanItem, plan: WorkoutPlan) -> String {
        switch x {
        case .session: return plan.goal == "steady" ? "figure.cooldown" : "dumbbell.fill"
        case .activity(let a): return a.symbol
        }
    }
    /// About how long a weights day is, from its exercises as they are now.
    func minutes(of s: PlanSession) -> Int { PlanSession(weekday: s.weekday, name: s.name, moves: moves(of: s)).minutes }
    /// "45 min · 6 exercises", "30 min · easy"
    func planLine(_ x: PlanItem) -> String {
        switch x {
        case .session(let s): let n: Int = moves(of: s).count; return "\(minutes(of: s)) min · \(n) exercise\(n == 1 ? "" : "s")"
        case .activity(let a): return "\(a.minutes) min · \(a.effort)"
        }
    }
    /// One of its kind logged that day (any activity, for one of their own); a weights day, any weights.
    func planDone(_ x: PlanItem, on date: String) -> Bool {
        switch x {
        case .session: return liftedOn(date)
        case .activity(let a): return workouts(on: date).contains { (w: JSON) -> Bool in a.type == "Other" ? list(w["lifts"]).isEmpty : str(w["type"]) == a.type || (a.type == "Walk" && str(w["type"]) == "Hike") }
        }
    }

    /// After a gap of ten days or more, the first workout back in the last week: "Wednesday", 12.
    var backAfterGap: (day: String, gap: Int)? {
        var dates: [String] = Array(Set(pastWorkouts.map(\.date)))
        if !todayWorkouts.isEmpty { dates.append(today) }
        dates.sort(by: >)
        guard dates.count >= 2 else { return nil }
        // the first workout after the gap, so long as it's in the last 7 days
        for i in 0..<(dates.count - 1) {
            let d: String = dates[i], before: String = dates[i + 1]
            guard WorkoutPlan.days(d, today) <= 6 else { return nil }
            let gap: Int = WorkoutPlan.days(before, d)
            if gap >= 10 { return (d == today ? "Today" : DayKey.date(d).formatted(.dateTime.weekday(.wide)), gap) }
        }
        return nil
    }
}

/// This week, Monday to Sunday: the count in big type ("of 4" with a plan), the calories, walking in green, and a bar
/// a day: workouts from the bottom, walking on top, planned days still to come as a dashed outline.
struct WeekHero: View {
    let plan: WorkoutPlan?
    private var store: Store { Store.shared }

    private struct Day: Identifiable { let id: String; let label: String; let kcal: Double; let walk: Double; let today: Bool; let planned: Bool }

    private var days: [Day] {
        let today: String = store.today, mon: String = WorkoutPlan.monday(today)
        let dates: [String] = (0..<7).map { DayKey.shift(mon, days: $0) }
        // in order, only as many outlines as the week still has to go ("3 a week" isn't every day)
        var left: Int = Int.max
        if let p = plan, p.inOrder {
            left = max(0, p.perWeek - dates.filter { $0 <= today }.reduce(0) { (t: Int, d: String) -> Int in t + store.workouts(on: d).count })
        }
        return dates.map { (d: String) -> Day in
            let kcal: Double = d > today ? 0 : store.workouts(on: d).reduce(0) { (t: Double, w: JSON) -> Double in t + (num(w["kcal"]) ?? 0) }
            let walk: Double = d > today ? 0 : Steps.shared.kcal(on: d)
            var planned: Bool = plan.map { (p: WorkoutPlan) -> Bool in d >= today && !p.items(on: d, today: today).isEmpty } ?? false
            if planned && left != Int.max { if left > 0 { left -= 1 } else { planned = false } }
            return Day(id: d, label: String(DayKey.date(d).formatted(.dateTime.weekday(.narrow))), kcal: kcal, walk: walk, today: d == today, planned: planned)
        }
    }

    var body: some View {
        let ds: [Day] = days
        let today: String = store.today
        let count: Int = ds.filter { $0.id <= today }.reduce(0) { (t: Int, d: Day) -> Int in t + store.workouts(on: d.id).count }
        let total: Double = ds.reduce(0) { $0 + $1.kcal }, walked: Double = ds.reduce(0) { $0 + $1.walk }
        let of: Int? = plan?.perWeek
        return VStack(alignment: .leading, spacing: 2) {
            Text("This week").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(count)").font(.system(size: 48, weight: .heavy, design: .rounded)).monospacedDigit()
                Text((of.map { "of \($0) " } ?? "") + (count == 1 && of == nil ? "workout" : "workouts")).font(.headline).foregroundStyle(.secondary)
            }
            kcalLine(total, walked)
            bars(ds).padding(.top, 14)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("This week: \(count)\(of.map { " of \($0)" } ?? "") workout\(count == 1 ? "" : "s"), \(Fmt.int(total)) kcal\(walked > 0 ? ", \(Fmt.int(walked)) more from walking" : "")")
    }

    @ViewBuilder private func kcalLine(_ total: Double, _ walked: Double) -> some View {
        if total > 0 || walked == 0 {
            (Text("\(Fmt.int(total)) kcal") + Text(walked > 0 ? " · " : "") + Text(walked > 0 ? "\(Fmt.int(walked)) more from walking" : "").foregroundColor(Theme.walk))
                .font(.subheadline).monospacedDigit()
        } else {
            Text("\(Fmt.int(walked)) kcal from walking").font(.subheadline).foregroundStyle(Theme.walk).monospacedDigit()
        }
    }

    private func bars(_ ds: [Day]) -> some View {
        let top: Double = max(300, ds.map { $0.kcal + $0.walk }.max() ?? 0)
        return HStack(alignment: .bottom, spacing: 8) {
            ForEach(ds) { (d: Day) in
                VStack(spacing: 6) {
                    bar(d, top: top).frame(height: 92, alignment: .bottom)
                    Text(d.today ? "Today" : d.label).font(.caption2.weight(d.today ? .bold : .regular))
                        .foregroundStyle(d.today ? Color.primary : Color.secondary).lineLimit(1).fixedSize()
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder private func bar(_ d: Day, top: Double) -> some View {
        let all: Double = d.kcal + d.walk
        if all > 0 {
            VStack(spacing: 0) {
                if d.walk > 0 { Theme.walk.frame(height: max(4, 92 * d.walk / top)) }
                if d.kcal > 0 { Theme.accent.frame(height: max(4, 92 * d.kcal / top)) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        } else if d.planned {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
                .frame(height: 24)
        } else {
            Capsule().fill(Theme.track).frame(height: 3)
        }
    }
}

/// The one card that says what today is: today's workout with one Start, Swap and Not today under it; done; a rest
/// day with a walk; or, with no plan, the invitation to one (their own routines first, if they have some).
struct TodayCard: View {
    let plan: WorkoutPlan?
    var start: (PlanSession) -> Void
    var log: (PlanActivity) -> Void
    /// Start running's timer.
    var run: (PlanActivity) -> Void
    /// A run, ride or walk on the map.
    var move: (MoveKind) -> Void
    var build: (PlanBuilder.Step) -> Void
    @AppStorage("plan.routinesInviteHidden") private var inviteHidden = false
    @State private var askedHealth = false
    /// Not today, asked about: move it to the next free day, or skip it.
    @State private var notToday: PlanItem?
    private var store: Store { Store.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(.vertical, 8)
            .confirmationDialog("Not today", isPresented: Binding(get: { notToday != nil }, set: { if !$0 { notToday = nil } }),
                                titleVisibility: .hidden, presenting: notToday) { (x: PlanItem) in
                if let p = plan, let d = freeDay(p) {
                    Button("Move it to \(dayName(d))") { moveToday(x, to: d) }
                }
                Button("Skip it") { skipToday(x) }
                Button("Cancel", role: .cancel) { notToday = nil }
            } message: { _ in
                Text("Either way the plan carries on. Nothing to catch up.")
            }
    }

    private func dayName(_ d: String) -> String {
        d == DayKey.shift(store.today, days: 1) ? "tomorrow" : DayKey.date(d).formatted(.dateTime.weekday(.wide))
    }

    /// The next day in the coming six with nothing on it.
    private func freeDay(_ p: WorkoutPlan) -> String? {
        let today: String = store.today
        for k in 1...6 {
            let d: String = DayKey.shift(today, days: k)
            if p.items(on: d, today: today).isEmpty { return d }
        }
        return nil
    }

    private func todayIds(_ p: WorkoutPlan) -> [String] { p.items(on: store.today, today: store.today).map(\.planId) }

    private func skipToday(_ x: PlanItem) {
        guard let p = plan else { return }
        let ids: [String] = todayIds(p).filter { $0 != x.planId }
        store.changeDays { $0[store.today] = ids }
    }

    private func moveToday(_ x: PlanItem, to d: String) {
        guard let p = plan else { return }
        let ids: [String] = todayIds(p).filter { $0 != x.planId }
        store.changeDays { (c: inout [String: [String]]) in c[store.today] = ids; c[d] = [x.planId] }
    }

    /// Today's was done earlier this week instead (brought forward on a rest day): today's a plain rest day, not a day off.
    private func broughtForward(_ p: WorkoutPlan) -> Bool {
        let today: String = store.today, mon: String = WorkoutPlan.monday(today)
        let was: Set<String> = Set(p.planned(on: today, today: today).map(\.planId))
        for k in 1...6 {
            let d: String = DayKey.shift(today, days: -k)
            guard d >= mon else { break }
            if let c = p.changes[d], c.contains(where: { was.contains($0) }) { return true }
        }
        return false
    }

    /// Where today's moved to, if it was: the day in the next six that has one of today's planned ones.
    private func movedTo(_ p: WorkoutPlan) -> String? {
        let today: String = store.today
        let was: Set<String> = Set(p.planned(on: today, today: today).map(\.planId))
        for k in 1...6 {
            let d: String = DayKey.shift(today, days: k)
            if let c = p.changes[d], c.contains(where: { was.contains($0) }) { return d }
        }
        return nil
    }

    private var mine: [JSON] { store.routines.filter { !list($0["exercises"]).isEmpty } }

    @ViewBuilder private var content: some View {
        if let p = plan { planned(p) }
        else if !mine.isEmpty && !inviteHidden { routinesInvite }
        else { noPlan }
    }

    // MARK: with a plan

    @ViewBuilder private func planned(_ p: WorkoutPlan) -> some View {
        let today: String = store.today
        let items: [PlanItem] = p.items(on: today, today: today)
        if p.inOrder && p.since > today, let last = p.upNext(-1) {
            done(p, p.item(id: last).map { doneName($0, p) } ?? p.label(of: last))
        } else if items.isEmpty && p.changes[today] != nil && !p.planned(on: today, today: today).isEmpty && !broughtForward(p) {
            skippedCard(p)
        } else if let first = items.first {
            if store.planDone(first, on: today) { done(p, doneName(first, p)) } else { itemCard(first, p) }
            ForEach(items.dropFirst()) { (x: PlanItem) in also(x) }
        } else {
            rest(p)
        }
        healthAsk(p)
    }

    /// A weights day is named for the workout really done (15 Dec: Chest, with Legs planned, read "Legs done").
    private func doneName(_ x: PlanItem, _ p: WorkoutPlan) -> String {
        if case .session(let s) = x { return store.doneLabel(s, on: store.today, in: p) }
        return store.planLabel(x)
    }

    private func header(_ left: String, _ right: String) -> some View {
        HStack {
            Text(left).font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
            Spacer()
            Text(right).font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func tile(_ symbol: String, tint: Color = Theme.accent) -> some View {
        Image(systemName: symbol).font(.system(size: 19, weight: .medium)).foregroundStyle(tint)
            .frame(width: 44, height: 44).background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func titled(_ symbol: String, _ title: String, _ sub: String, tint: Color = Theme.accent) -> some View {
        HStack(spacing: 12) {
            tile(symbol, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title3.weight(.bold)).lineLimit(2)
                Text(sub).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func big(_ t: String, _ symbol: String? = nil, quiet: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol) }
                Text(t)
            }
            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
            .foregroundStyle(quiet ? Theme.accent : Theme.onAccent)
            .background(quiet ? Theme.accent.opacity(0.16) : Theme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func link(_ t: String, quiet: Bool = false, action: @escaping () -> Void) -> some View {
        Button(t, action: action).font(.subheadline.weight(quiet ? .regular : .semibold))
            .foregroundStyle(quiet ? Color.secondary : Theme.accent).buttonStyle(.borderless)
    }

    private func right(_ p: WorkoutPlan, _ x: PlanItem) -> String {
        if p.inOrder { return "\(((p.at % p.order.count) + p.order.count) % p.order.count + 1) of \(p.order.count) in your order" }
        if case .session(let s) = x {
            if s.routineId != nil { return "Your routine" }
            return p.isDeload(on: store.today) ? "Easier week" : "Week \(p.week(on: store.today)) of your plan"
        }
        return "Your plan"
    }

    @ViewBuilder private func itemCard(_ x: PlanItem, _ p: WorkoutPlan) -> some View {
        header("Today", right(p, x))
        switch x {
        case .session(let s): sessionBody(s, p)
        case .activity(let a): activityBody(a, p)
        }
        HStack {
            swapMenu(x, p)
            Spacer()
            // in order, a day off just means it's up tomorrow instead; on weekdays, move it or skip it
            link("Not today", quiet: true) { if p.inOrder { skipToday(x) } else { notToday = x } }
        }
    }

    @ViewBuilder private func sessionBody(_ s: PlanSession, _ p: WorkoutPlan) -> some View {
        let moves: [PlanMove] = store.moves(of: s)
        let kcal: Double = store.burn("Gym weights", minutes: Double(store.minutes(of: s)), effort: "moderate")
        titled(store.planSymbol(.session(s), plan: p), s.name, "\(store.planLine(.session(s))) · about \(Fmt.int(kcal)) kcal")
        if !moves.isEmpty {
            (Text(moves.prefix(3).map(\.exercise).joined(separator: " · ")) + Text(moves.count > 3 ? "  +\(moves.count - 3)" : "").foregroundColor(.secondary))
                .font(.subheadline).lineLimit(2)
        }
        big(store.session == nil ? "Start" : "Back to your session") { start(s) }
    }

    @ViewBuilder private func activityBody(_ a: PlanActivity, _ p: WorkoutPlan) -> some View {
        let kcal: Double = store.burn(a.type, minutes: Double(a.minutes), effort: a.effort)
        if a.startRunning {
            let r: (week: Int, run: Int, finished: Bool) = store.startRun
            titled(a.symbol, r.finished ? "A 30-minute run" : "Start running", r.finished ? "Keep it up · about \(Fmt.int(kcal)) kcal" : "Week \(r.week), run \(r.run) · \(RunStart.minutes(week: r.week)) min in all")
            if !r.finished {
                Text("5 min brisk walk, then \(RunStart.middle(week: r.week).lowercasedFirst), then 5 min easy walk").font(.subheadline).foregroundStyle(.secondary)
            }
            big("Start · it times you", "play.fill") { run(a) }
            link("Ran without the app? Log it") { log(a) }
        } else {
            titled(a.symbol, a.label, "\(store.planLine(.activity(a))) · about \(Fmt.int(kcal)) kcal")
            if let k = Self.mapKind(a.type) {
                big("Start", "play.fill") { move(k) }
                link("Done it already? Log it") { log(a) }
            } else {
                big("Log it", "checkmark") { log(a) }
            }
        }
    }

    static func mapKind(_ type: String) -> MoveKind? {
        switch type {
        case "Run": return .run
        case "Walk": return .walk
        case "Hike": return .hike
        case "Cycle": return .ride
        default: return nil
        }
    }

    /// Doing one of the plan's others today instead: started or logged as it would be on its own day.
    private func doIt(_ x: PlanItem) {
        switch x {
        case .session(let s): start(s)
        case .activity(let a):
            if a.startRunning { run(a) } else if let k = Self.mapKind(a.type) { move(k) } else { log(a) }
        }
    }

    /// The plan's other workouts, one of each.
    private func others(_ x: PlanItem, _ p: WorkoutPlan) -> [PlanItem] {
        var seen: Set<String> = [store.planLabel(x)], out: [PlanItem] = []
        let all: [PlanItem] = p.inOrder
            ? (1..<max(1, p.order.count)).compactMap { (k: Int) -> PlanItem? in
                guard let id = p.upNext(k) else { return nil }
                if let s = p.sessionNamed(id) { return .session(s) }
                return p.activityNamed(id).map { PlanItem.activity($0) }
            }
            : p.sessions.map { PlanItem.session($0) } + p.activities.map { PlanItem.activity($0) }
        for o in all where seen.insert(store.planLabel(o)).inserted { out.append(o) }
        return out
    }

    @ViewBuilder private func swapMenu(_ x: PlanItem, _ p: WorkoutPlan) -> some View {
        let os: [PlanItem] = others(x, p)
        if !os.isEmpty {
            Menu {
                Section("Do another of your plan's today") {
                    ForEach(os) { (o: PlanItem) in
                        Button { swap(to: o, p) } label: { Label(store.planLabel(o), systemImage: store.planSymbol(o, plan: p)) }
                    }
                }
            } label: {
                Label("Swap", systemImage: "arrow.left.arrow.right").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
            }
        }
    }

    /// In order, the one picked comes up now and the rest keep their order. On weekdays the two trade days this week:
    /// Thursday's Lower today, today's Upper on Thursday (or, if its day's gone by, the next free day).
    private func swap(to o: PlanItem, _ p: WorkoutPlan) {
        if !p.inOrder {
            let today: String = store.today
            let mine: [String] = todayIds(p)
            let now: String? = mine.first
            let theirs: String? = (1...6).map { DayKey.shift(today, days: $0) }
                .first { (d: String) -> Bool in p.items(on: d, today: today).contains { $0.planId == o.planId } }
            let free: String? = theirs == nil ? freeDay(p) : nil
            store.changeDays { (c: inout [String: [String]]) in
                c[today] = mine.map { $0 == now ? o.planId : $0 }
                if let d = theirs, let now {
                    c[d] = p.items(on: d, today: today).map { $0.planId == o.planId ? now : $0.planId }
                } else if let d = free, let now {
                    c[d] = [now]
                }
            }
        } else if !p.order.isEmpty {
            var q: WorkoutPlan = p
            let at: Int = ((p.at % p.order.count) + p.order.count) % p.order.count
            if let j = (1..<p.order.count).map({ (at + $0) % p.order.count }).first(where: { q.order[$0] == o.planId }) {
                let id: String = q.order.remove(at: j)
                q.order.insert(id, at: j < at ? at - 1 : at)
                q.at = j < at ? at - 1 : at
                store.saveWorkoutPlan(q)
            }
        }
        doIt(o)
    }

    @ViewBuilder private func also(_ x: PlanItem) -> some View {
        Divider()
        HStack(spacing: 12) {
            if case .activity(let a) = x { Image(systemName: a.symbol).foregroundStyle(Theme.accent).frame(width: 28) }
            VStack(alignment: .leading, spacing: 1) {
                Text("Also today: \(store.planLabel(x))").font(.subheadline.weight(.semibold))
                Text(store.planLine(x)).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            if store.planDone(x, on: store.today) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Done")
            } else {
                link(Self.startable(x) ? "Start" : "Log it") { doIt(x) }
            }
        }
    }

    private static func startable(_ x: PlanItem) -> Bool {
        switch x {
        case .session: return true
        case .activity(let a): return a.startRunning || mapKind(a.type) != nil
        }
    }

    @ViewBuilder private func done(_ p: WorkoutPlan, _ what: String) -> some View {
        header("Today", "Done")
        titled("checkmark", "\(what) done", "Nice work. It's in your week.", tint: .green)
        if let n = nextLine(p) { Text(n).font(.subheadline).foregroundStyle(.secondary) }
    }

    private func nextLine(_ p: WorkoutPlan) -> String? {
        let today: String = store.today
        for k in 1...14 {
            let d: String = DayKey.shift(today, days: k)
            if let x = p.items(on: d, today: today).first {
                let when: String = p.inOrder ? "" : (k == 1 ? "tomorrow, " : DayKey.date(d).formatted(.dateTime.weekday(.wide)) + ", ")
                return "Next: \(when)\(store.planLabel(x))"
            }
        }
        return nil
    }

    private func skippedCard(_ p: WorkoutPlan) -> some View {
        let moved: String? = movedTo(p)
        let said: String = moved.map { "Moved to \(dayName($0)). A walk still counts today." }
            ?? (p.inOrder ? "It's up again tomorrow. A walk still counts today." : "The plan carries on. A walk still counts today.")
        return VStack(alignment: .leading, spacing: 12) {
            header("Today", "Not today")
            titled("moon", "Taking today off", said)
            link("Undo") {
                store.changeDays { (c: inout [String: [String]]) in
                    c[store.today] = nil
                    if let moved { c[moved] = nil }
                }
            }
        }
    }

    @ViewBuilder private func rest(_ p: WorkoutPlan) -> some View {
        let today: String = store.today
        header("Today", "Rest day")
        titled("moon", "Nothing planned", "A walk still counts toward your week")
        big("Start a walk", quiet: true) { move(.walk) }
        if p.inOrder {
            if let id = p.upNext(1), id != "rest" {
                link("Do \(p.label(of: id)) today instead") {
                    store.skipCurrent()
                    if let s = p.sessionNamed(id) { start(s) } else if let a = p.activityNamed(id) { doIt(.activity(a)) }
                }
            }
        } else if let n = nextPlanned(p, after: today) {
            link("Do \(DayKey.date(n.date).formatted(.dateTime.weekday(.wide)))'s \(store.planLabel(n.item).lowercased()) today") {
                // it comes forward: today has it, its own day doesn't
                store.changeDays { (c: inout [String: [String]]) in
                    c[today] = [n.item.planId]
                    c[n.date] = p.items(on: n.date, today: today).map(\.planId).filter { $0 != n.item.planId }
                }
                doIt(n.item)
            }
        }
    }

    private func nextPlanned(_ p: WorkoutPlan, after today: String) -> (date: String, item: PlanItem)? {
        for k in 1...6 {
            let d: String = DayKey.shift(today, days: k)
            if let x = p.items(on: d, today: today).first { return (d, x) }
        }
        return nil
    }

    /// Runs and classes a watch saves to Apple Health tick themselves off, once they're allowed to be read.
    @ViewBuilder private func healthAsk(_ p: WorkoutPlan) -> some View {
        if p.activities.contains(where: { HealthSync.ticks($0.type) }) && HealthSync.available && !HealthSync.workoutsAsked && !askedHealth {
            Button {
                askedHealth = true
                Task { await HealthSync.askWorkouts(); await HealthSync.tickPlan() }
            } label: { Label("Tick these off from Apple Health", systemImage: "heart.fill").font(.footnote.weight(.semibold)) }
            .buttonStyle(.borderless)
        }
    }

    // MARK: no plan

    private var routinesInvite: some View {
        let names: [String] = mine.map { str($0["name"]) }
        let shown: [String] = Array(names.prefix(4))
        let said: String = names.count > 4 ? shown.joined(separator: ", ") + " and \(names.count - 4) more"
            : shown.count > 1 ? shown.dropLast().joined(separator: ", ") + " and " + (shown.last ?? "") : (shown.first ?? "Your routines")
        return VStack(alignment: .leading, spacing: 12) {
            header("New", "Takes a few seconds")
            Text("Put your routines on days").font(.title3.weight(.bold))
            Text("\(said), on the days you do them. Then each morning shows what's on today, with one Start.").font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            big("Choose days") { build(.routines) }
            HStack {
                link("Make a new plan instead") { build(.goal) }
                Spacer()
                link("Not now", quiet: true) { inviteHidden = true }
            }
        }
    }

    private var noPlan: some View {
        VStack(alignment: .leading, spacing: 12) {
            header("Your week", "About a minute")
            Text("Get a plan made for you").font(.title3.weight(.bold))
            Text("Tell us what you enjoy and which days suit you. Runs, classes, weights, walks or moves at home. Change any day whenever you like.")
                .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            big("Make my plan") { build(mine.isEmpty ? .goal : .start) }
            link("Browse ready-made plans") { build(.ready) }
        }
    }
}

/// The next two things in the plan after today, for Coming up.
struct UpNext: Identifiable {
    let id: String
    let symbol: String
    let title: String
    let sub: String
    let when: String

    @MainActor static func list(_ p: WorkoutPlan, store: Store) -> [UpNext] {
        let today: String = store.today
        var out: [UpNext] = []
        for k in 1...14 where out.count < 2 {
            let d: String = DayKey.shift(today, days: k)
            for x in p.items(on: d, today: today) where out.count < 2 {
                let when: String = p.inOrder ? (out.isEmpty ? "Next" : "Then") : k == 1 ? "Tomorrow" : DayKey.date(d).formatted(.dateTime.weekday(.abbreviated))
                out.append(UpNext(id: "\(d)-\(x.id)", symbol: store.planSymbol(x, plan: p), title: store.planLabel(x), sub: store.planLine(x), when: when))
            }
        }
        return out
    }
}

extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
