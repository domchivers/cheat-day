import Charts
import SwiftUI

private extension VerticalAlignment {
    /// The middle of the big number and the line under it at the top of Progress: the round + sits level with that.
    private enum NumberCentre: AlignmentID { static func defaultValue(in d: ViewDimensions) -> CGFloat { d[VerticalAlignment.center] } }
    static let numberCentre = VerticalAlignment(NumberCentre.self)
}

/// The Progress tab, laid out like Friends: the big title and round buttons, a quiet line on how you're doing, your
/// weight on one clean chart across the card, the week as bars, protein and streak, then everything else in a list.
struct ProgressPage: View {
    @State private var range = 30
    @State private var weighing = false
    @State private var metric = "weight"
    @State private var picked: Date?   // a day held on the chart
    @State private var editing: JSON?   // a reading being changed
    @State private var weekDay: String?   // a day tapped in This week
    private var store: Store { Store.shared }
    private static let ranges: [(label: String, days: Int)] = [("1W", 7), ("1M", 30), ("3M", 90), ("6M", 180), ("1Y", 365), ("All", 100_000)]

    private struct Point: Identifiable { let id: String; let date: Date; let kg: Double; let trend: Double }
    private struct Reading: Identifiable { let row: JSON; var id: String { str(row["day"]) } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    top.padding(.horizontal, 18).padding(.top, 14)
                    chartCard.padding(.horizontal, 14).padding(.top, 14)
                    if store.checkIn.logged > 0 { checkInRow.padding(.horizontal, 14).padding(.top, 10) }
                    section("Your plan")
                    planCard.padding(.horizontal, 14)
                    weekHeader
                    weekCard.padding(.horizontal, 14)
                    weighInsHeader
                    weighIns.padding(.horizontal, 14)
                    section("Food")
                    food.padding(.horizontal, 14)
                }
                .padding(.bottom, 110)
            }
            .background(Theme.bg)
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await store.sync(); await store.pullBody(); await HealthSync.pull(force: true) }
            .sheet(isPresented: $weighing) { WeighInSheet() }
            .sheet(item: Binding(get: { editing.map { Reading(row: $0) } }, set: { editing = $0?.row })) { r in WeighInSheet(row: r.row) }
        }
    }

    // MARK: the top

    private var header: some View {
        HStack(spacing: 8) {
            Text("Progress").font(.system(size: 30, weight: .heavy))
            Spacer()
        }
        .padding(.horizontal, 16).padding(.top, 6)
    }

    private func round(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { roundLabel(symbol) }.buttonStyle(.plain)
    }
    private func roundLabel(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.accent)
            .frame(width: 38, height: 38).background(Color(.tertiarySystemFill), in: Circle())
    }

    private var goal: Double? { pos(store.doc["goalWeight"]) }
    private var now: Double? { store.lastWeighIn?.kg ?? store.latestWeight?.kg }
    private var firstName: String { Friends.shared.myName.split(separator: " ").first.map(String.init) ?? "" }

    /// Three quiet lines: a word on how it's going, the weight, and how far and how long.
    private var top: some View {
        HStack(alignment: .numberCentre, spacing: 12) {
        VStack(alignment: .leading, spacing: 2) {
            if let sel = selected(points) {
                // a day held on the chart takes over the three lines: its date, its number, and how it compares with now
                let unit = BodyView.metrics.first { $0.key == metric }?.unit ?? ""
                Text(sel.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(unit == "%" ? Fmt.dec(sel.kg) : Fmt.kg(sel.kg)).font(.system(size: 48, weight: .heavy, design: .rounded)).contentTransition(.numericText())
                    Text(unit).font(.headline).foregroundStyle(.secondary)
                }
                .alignmentGuide(.numberCentre) { $0[VerticalAlignment.center] + 11 }   // the middle of the number and the line under it
                Text(heldLine(sel)).font(.subheadline).foregroundStyle(.primary.opacity(0.8))
            } else if metric != "weight", let m = BodyView.metrics.first(where: { $0.key == metric }),
                      let last = store.bodyRows.filter({ pos($0[metric]) != nil && str($0["day"]) <= store.today }).max(by: { str($0["day"]) < str($1["day"]) }),
                      let v = pos(last[metric]) {
                // another measure picked on the chart: the top is that measure's latest reading, not the weight
                Text(m.name).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(m.unit == "%" ? Fmt.dec(v) : Fmt.kg(v)).font(.system(size: 48, weight: .heavy, design: .rounded)).contentTransition(.numericText())
                    Text(m.unit).font(.headline).foregroundStyle(.secondary)
                }
                .alignmentGuide(.numberCentre) { $0[VerticalAlignment.center] + 11 }   // the middle of the number and the line under it
                Text("Latest reading · \(DayKey.date(str(last["day"])).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))").font(.subheadline).foregroundStyle(.primary.opacity(0.8))
            } else if let now {
                greetingLine
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(Fmt.kg(now)).font(.system(size: 48, weight: .heavy, design: .rounded)).contentTransition(.numericText())
                    Text("kg").font(.headline).foregroundStyle(.secondary)
                }
                .alignmentGuide(.numberCentre) { $0[VerticalAlignment.center] + 11 }   // the middle of the number and the line under it
                Text(toGo).font(.subheadline).foregroundStyle(.primary.opacity(0.8))
            } else {
                greetingLine
                Text("Weigh in to start").font(.title2.weight(.heavy)).padding(.top, 2)
                Text("Your trend and the date you'll reach your goal show here after a few weigh-ins.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        Spacer(minLength: 0)
        }
    }

    /// Under a held day's number: how far it is from the latest reading of the same measure.
    private func heldLine(_ sel: Point) -> String {
        let m = BodyView.metrics.first { $0.key == metric }
        guard let last = points.last, last.id != sel.id else { return metric == "weight" ? "Your latest weigh-in" : (m?.name ?? "") }
        let d = sel.kg - last.kg, unit = m?.unit ?? ""
        if abs(d) < 0.05 { return "Same as now" }
        let amount = unit == "%" ? "\(Fmt.dec(abs(d)))%" : "\(Fmt.kg(abs(d)))\(unit.isEmpty ? "" : " " + unit)"
        return "\(amount) \(d > 0 ? "more" : "less") than now"
    }

    /// The greeting, its little picture drawn as one of the app's own icons (it was the phone's emoji, which looks
    /// nothing like the rest of the app).
    private var greetingLine: some View {
        let words = greeting.split(separator: " ").map(String.init)
        let icon = words.last.flatMap { UIImage(named: FoodEmoji.asset($0)) == nil ? nil : $0 }
        return HStack(spacing: 5) {
            Text(icon == nil ? greeting : words.dropLast().joined(separator: " ")).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            if let icon { FluentIcon(emoji: icon, size: 18) }
        }
        .accessibilityElement(children: .combine)
    }

    private var greeting: String {
        let who = firstName.isEmpty ? "" : ", \(firstName)"
        guard let goal, let now else { return "Your progress" }
        let left = abs(now - goal)
        if left < 0.3 { return "You made it\(who) 🎉" }
        let pace = store.weightTrend().map { $0.perDay * 7 }
        let towards = pace.map { $0 != 0 && ($0 < 0) == (goal < now) } ?? false
        if !towards { return pace == nil ? "Keep weighing in\(who)" : "Let's get back on track\(who)" }
        return left <= 1.5 ? "Nearly there\(who) 👋" : "On your way\(who)"
    }

    private var toGo: String {
        guard let goal, let now else { return "Set a goal in Your plan below" }
        let left = abs(now - goal)
        if left < 0.3 { return "At your goal of \(Fmt.kg(goal)) kg" }
        var line = "\(Fmt.kg(left)) kg to go"
        if let d = store.reachDate(goal) {
            let days = max(1, Calendar.current.dateComponents([.day], from: Date(), to: d).day ?? 1)
            line += days <= 45 ? " · about \(days) day\(days == 1 ? "" : "s")" : " · around \(d.formatted(.dateTime.day().month(.abbreviated)))"
        } else if store.nearGoal(goal) { line += " · any day now" }
        return line
    }

    // MARK: the chart

    /// Weigh-ins and the smoothed trend through them, in the range picked.
    private var points: [Point] {
        let rows = store.bodyRows.compactMap { r -> (String, Double)? in
            guard let kg = pos(r[metric]), str(r["day"]) <= store.today else { return nil }
            return (str(r["day"]), kg)
        }.sorted { $0.0 < $1.0 }
        guard !rows.isEmpty else { return [] }
        let trend = rows.count >= 4 ? Trend.fit(days: rows.map(\.0), values: rows.map(\.1)).fit : rows.map(\.1)
        let since = DayKey.shift(store.today, days: -min(range, 20_000))
        return rows.indices.filter { rows[$0].0 >= since }.map { Point(id: rows[$0].0, date: DayKey.date(rows[$0].0), kg: rows[$0].1, trend: trend[$0]) }
    }

    /// The measures with a tab: see the chips.
    private var shownMetrics: [(key: String, name: String, unit: String)] {
        Self.tabs(store.bodyRows, today: store.today)
    }

    /// Weight always; any other measure only with a line to show: 2 readings or more, one of them in the last 60 days
    /// (23 Nov, "maybe only show the ones you have info for??": one old reading made a tab with no line on it).
    static func tabs(_ rows: [JSON], today: String) -> [(key: String, name: String, unit: String)] {
        let recent = DayKey.shift(today, days: -60)
        return BodyView.metrics.filter { (m: (key: String, name: String, unit: String)) -> Bool in
            if m.key == "weight" { return rows.contains { (r: JSON) -> Bool in pos(r[m.key]) != nil } }
            // (BMI is the weight over the height squared: its line was the weight's again. 23 Nov, "yes drop bmi")
            if m.key == "bmi" { return false }
            let days: [String] = rows.compactMap { (r: JSON) -> String? in
                let d: String = str(r["day"])
                guard pos(r[m.key]) != nil, !d.isEmpty, d <= today else { return nil }
                return d
            }
            return days.count >= 2 && days.contains { (d: String) -> Bool in d >= recent }
        }
    }

    /// The chip row's ends fading out over the 14 points before the card's edge.
    private static var chipFade: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 14)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 14)
        }
    }

    private var chartCard: some View {
        let pts = points
        let goalLine = metric == "weight" ? goal : nil
        let vals = pts.map(\.trend) + pts.map(\.kg) + (goalLine.map { [$0] } ?? [])
        let lo = vals.min() ?? 0, hi = vals.max() ?? 1, pad = max(0.5, (hi - lo) * 0.25)   // room above and below the line
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                // Apple Health's measures whenever there are any; the others (muscle, water…, which only a screenshot or
                // typing brings) only with a reading in the last 60 days (21 Nov: Muscle stood as a tab with one reading
                // from October, and the lean mass every weigh-in brings had no tab)
                let have = shownMetrics
                if have.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(have.prefix(6), id: \.key) { m in
                                Button { withAnimation(.easeInOut(duration: 0.25)) { metric = m.key; picked = nil } } label: {
                                    Text(m.name).font(.footnote.weight(.bold)).foregroundStyle(metric == m.key ? .primary : .secondary)
                                        .padding(.horizontal, 10).padding(.vertical, 5)
                                        .background(Color.primary.opacity(metric == m.key ? 0.16 : 0.07), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 14)
                    }
                    // (23 Nov, "getting cut off here and not looking nice": the row stopped 14 points in from the card's
                    // edges, with a hard cut through a chip at each end. It runs to the card's edges now, starting 14 in,
                    // and fades out over that 14 at both ends: at rest the fade's over nothing on the left.)
                    .mask { Self.chipFade }
                } else {
                    // the chips have the row to themselves (a held day shows in the big number above); without them, a hint
                    Text("Your weight").font(.subheadline.weight(.bold))
                    Spacer(minLength: 6)
                    Text(pts.count >= 2 ? "Hold to see a day" : rangeName).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, shownMetrics.count > 1 ? 0 : 14)
            if pts.count >= 2, let first = pts.first, let last = pts.last {
                // a little time either side of the weigh-ins, so the end dots aren't cut by the card; the fill carries on
                // flat to both edges, so it still runs the card's full width
                let span = last.date.timeIntervalSince(first.date), slack = max(span * 0.05, 3600 * 12)
                let x0 = first.date.addingTimeInterval(-slack), x1 = last.date.addingTimeInterval(slack)
                // The line in the theme's own colours (the Gradient theme's blue into violet; else the accent, brightening
                // to where you are now), with a wide soft copy under it for a glow. Everything else steps back: the
                // weigh-ins are small pale dots, the fill fades out under the line and stops at its ends, and the goal
                // is a dashed line with its name at the left, clear of the dot. It was one blue at four strengths
                // before, and they all ran together.
                let ink = Palette.current.gradient ?? [Theme.accent.opacity(0.7), Theme.accent]
                let stroke = LinearGradient(colors: ink, startPoint: .leading, endPoint: .trailing)
                let months = span > 75 * 86400
                Chart {
                    // nothing filled in under the line: whatever its colour, a block of it under the curve was what made the
                    // chart look muddy. The line and its glow stand on the card alone.
                    if let goal = goalLine {
                        RuleMark(y: .value("Goal", goal)).foregroundStyle(Color.primary.opacity(0.38)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            .annotation(position: .bottom, alignment: .leading, spacing: 3) {
                                Text("GOAL \(Fmt.kg(goal))").font(.system(size: 10, weight: .heavy)).foregroundStyle(Color.primary.opacity(0.55)).padding(.leading, 2)
                            }
                    }
                    ForEach(pts) { p in
                        PointMark(x: .value("Day", p.date), y: .value("Weigh-in", p.kg)).symbolSize(9).foregroundStyle((ink.first ?? Theme.accent).opacity(0.5))
                    }
                    ForEach(pts) { p in
                        LineMark(x: .value("Day", p.date), y: .value("Trend", p.trend), series: .value("Line", "glow"))
                            .interpolationMethod(.monotone)
                            .lineStyle(StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
                            .foregroundStyle(stroke.opacity(0.20))
                    }
                    ForEach(pts) { p in
                        LineMark(x: .value("Day", p.date), y: .value("Trend", p.trend), series: .value("Line", "trend"))
                            .interpolationMethod(.monotone)
                            .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                            .foregroundStyle(stroke)
                    }
                    if let sel = selected(pts) {
                        RuleMark(x: .value("Held", sel.date)).foregroundStyle(Color.primary.opacity(0.25)).lineStyle(StrokeStyle(lineWidth: 1))
                        PointMark(x: .value("Held", sel.date), y: .value("Reading", sel.kg)).symbolSize(60).foregroundStyle(ink.last ?? Theme.accent)
                    }
                    // where you are now: a white dot in a soft halo of the line's last colour. No number on it: the
                    // trend there is a touch off the scale's number in big type above, and two different weights
                    // side by side looked like a mistake
                    PointMark(x: .value("Day", last.date), y: .value("Trend", last.trend)).symbolSize(380).foregroundStyle((ink.last ?? Theme.accent).opacity(0.28))
                    PointMark(x: .value("Day", last.date), y: .value("Trend", last.trend)).symbolSize(64).foregroundStyle(.white)
                }
                .chartYScale(domain: (lo - pad)...(hi + pad))
                // a few numbers down the right, so the line can be read, and room there for the last dot
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                        AxisGridLine().foregroundStyle(Color.primary.opacity(0.07))
                        AxisValueLabel().font(.caption2.weight(.semibold)).foregroundStyle(Color.secondary)
                    }
                }
                .chartXAxis {
                    if months {
                        // months along the bottom (with the year once it runs past one)
                        AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                            AxisValueLabel(format: span > 400 * 86400 ? Date.FormatStyle().month(.abbreviated).year(.twoDigits) : Date.FormatStyle().month(.abbreviated))
                                .font(.caption2).foregroundStyle(Color.secondary)
                        }
                    } else {
                        AxisMarks(values: [first.date, mid(first.date, last.date), last.date]) { v in
                            // the end dates hang inwards, so "7 Nov" at the right isn't cut to "7 N"
                            let d0 = v.as(Date.self)
                            let anchor: UnitPoint = d0.map { abs($0.timeIntervalSince(last.date)) < 60 ? .topTrailing : abs($0.timeIntervalSince(first.date)) < 60 ? .topLeading : .top } ?? .top
                            AxisValueLabel(anchor: anchor) {
                                if let d = v.as(Date.self) {
                                    Text(Calendar.current.isDate(d, inSameDayAs: last.date) && last.id == store.today ? "Today" : d.formatted(.dateTime.day().month(.abbreviated)))
                                        .font(.caption2).foregroundStyle(.secondary).typeUpTo(.xLarge)   // the dates met at Extra large
                                }
                            }
                        }
                    }
                }
                .chartXScale(domain: x0...x1)
                .chartPlotStyle { $0.padding(.leading, 14) }
                .padding(.trailing, 10)
                .chartXSelection(value: $picked)
                .frame(height: 170)
                // a fade from one range to the next: reshaping the line between them looked messy
                .id("\(range)|\(metric)")
                .transition(.opacity)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "chart.line.uptrend.xyaxis").font(.system(size: 28)).foregroundStyle(.tertiary)
                    Text(pts.isEmpty ? "Weigh in a few times and your trend shows here." : "One more weigh-in and your line starts.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button { weighing = true } label: { Text("Weigh in").font(.subheadline.weight(.bold)) }
                        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).foregroundStyle(Theme.onAccent)
                }
                .frame(maxWidth: .infinity).frame(height: 170)
            }
            HStack(spacing: 0) {
                ForEach(Self.ranges, id: \.days) { r in
                    Button { picked = nil; withAnimation(.easeInOut(duration: 0.25)) { range = r.days } } label: {
                        Text(r.label).font(.footnote.weight(.bold)).foregroundStyle(range == r.days ? .primary : .secondary)
                            .padding(.horizontal, 11).padding(.vertical, 6)
                            .background(Color.primary.opacity(range == r.days ? 0.16 : 0), in: Capsule())
                    }
                    .buttonStyle(.plain).frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 8)
            // when you last weighed, and the way to weigh in, with the chart they feed (the empty chart has its own button)
            if pts.count >= 2 {
                Divider().padding(.top, 2)
                HStack(spacing: 8) {
                    lastWeighed.font(.subheadline).lineLimit(2).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button { weighing = true } label: {
                        Text("Weigh in").font(.footnote.weight(.heavy)).foregroundStyle(Theme.accent)
                            .padding(.horizontal, 14).padding(.vertical, 8).background(Color(.tertiarySystemFill), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14).padding(.top, 2)
            }
        }
        .padding(.vertical, 14)
        .background(LinearGradient(colors: [Theme.hero, Theme.hero.opacity(0.72)], startPoint: .top, endPoint: .bottom),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    /// "Last weighed Sat 7 Nov · 4 days ago", the date standing out.
    private var lastWeighed: Text {
        guard let last = store.lastWeighIn else { return Text("No weigh-ins yet").foregroundStyle(.secondary) }
        let day = DayKey.date(last.day)
        let ago = Calendar.current.dateComponents([.day], from: day, to: DayKey.date(store.today)).day ?? 0
        let when = ago <= 0 ? "today" : ago == 1 ? "yesterday" : "\(ago) days ago"
        return Text("Last weighed ").foregroundStyle(.secondary)
            + Text(day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))).fontWeight(.bold)
            + Text(" · \(when)").foregroundStyle(.secondary)
    }

    private var rangeName: String {
        switch range { case 7: "Last week"; case 30: "Last month"; case 90: "Last 3 months"; case 180: "Last 6 months"; case 365: "Last year"; default: "Since you started" }
    }
    /// The reading nearest the day held on the chart.
    private func selected(_ pts: [Point]) -> Point? {
        guard let picked else { return nil }
        return pts.min { abs($0.date.timeIntervalSince(picked)) < abs($1.date.timeIntervalSince(picked)) }
    }
    private func value(_ v: Double) -> String {
        let unit = BodyView.metrics.first { $0.key == metric }?.unit ?? ""
        return unit == "%" ? "\(Fmt.dec(v))%" : "\(Fmt.kg(v))\(unit.isEmpty ? "" : " " + unit)"
    }

    private func mid(_ a: Date, _ b: Date) -> Date { Date(timeIntervalSince1970: (a.timeIntervalSince1970 + b.timeIntervalSince1970) / 2) }

    // MARK: the week

    private var checkInRow: some View {
        let due: Bool = store.checkInDue
        return NavigationLink { CheckInView() } label: {
            HStack(spacing: 12) {
                Image(systemName: "calendar.badge.checkmark").font(.system(size: 16, weight: .semibold)).foregroundStyle(due ? Theme.accent : Color.secondary)
                    .frame(width: 34, height: 34).background(Color(.tertiarySystemFill), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(due ? "Your weekly check-in" : "This week's check-in").font(.subheadline.weight(.bold)).foregroundStyle(.primary)
                    Text(due ? "See how the week went and your budget for the next" : store.checkInLine).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
            }
            .padding(14).background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var weekDays: [(date: String, f: Store.DayFacts)] {
        (0..<7).reversed().map { DayKey.shift(store.today, days: -$0) }.map { (date: $0, f: store.dayFacts($0)) }
    }

    /// "This week" with the average a day beside it.
    private var weekHeader: some View {
        let logged = weekDays.map(\.f).filter(\.logged)
        let avg = logged.isEmpty ? 0 : logged.reduce(0) { $0 + $1.kcal } / Double(logged.count)
        return HStack(alignment: .firstTextBaseline) {
            section("This week")
            Spacer()
            if !logged.isEmpty { Text("\(Fmt.int(avg)) a day avg").font(.footnote).foregroundStyle(.secondary).monospacedDigit().padding(.trailing, 18) }
        }
    }

    /// The last seven days as bars against each day's budget (green on it, amber over, grey not logged) with the
    /// calories on top; tap one for that day; then on budget, protein and the streak in a row.
    private var weekCard: some View {
        let days = weekDays
        let top = max(1, days.map { max($0.f.kcal, $0.f.budget) }.max() ?? 1)
        return VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(days, id: \.date) { d in weekBar(d.date, d.f, top: top) }
            }
            .frame(height: 104, alignment: .bottom)
            if let day = weekDay, let d = days.first(where: { $0.date == day }) {
                Divider().padding(.top, 12)
                weekDetail(d.date, d.f).padding(.top, 12)
            }
            Divider().padding(.top, 12)
            weekFigures(days.map(\.f)).padding(.top, 12)
        }
        .padding(14).background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func weekBar(_ date: String, _ f: Store.DayFacts, top: Double) -> some View {
        let on = weekDay == date
        let fill: Color = !f.logged ? Color(.tertiarySystemFill) : store.underBudget(f) ? Theme.walk : Theme.warn
        return Button { withAnimation(.snappy) { weekDay = on ? nil : date } } label: {
            VStack(spacing: 5) {
                Spacer(minLength: 0)
                Text(f.logged ? Fmt.int(f.kcal) : " ").font(.system(size: 10.5, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    .foregroundStyle(on ? .primary : .secondary)
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(fill)
                    .frame(height: f.logged ? max(12, 62 * f.kcal / top) : 12)
                    .opacity(weekDay == nil || on ? 1 : 0.35)
                Text(DayKey.date(date).formatted(.dateTime.weekday(.narrow))).font(.caption2.weight(.semibold)).foregroundStyle(on ? .primary : .secondary)
            }
            .frame(maxWidth: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(DayKey.date(date).formatted(.dateTime.weekday(.wide))), \(f.logged ? "\(Fmt.int(f.kcal)) of \(Fmt.int(f.budget))" : "nothing logged")")
    }

    /// The tapped day: what was eaten against its budget, the protein, and a way in to the day itself.
    private func weekDetail(_ date: String, _ f: Store.DayFacts) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                (Text(date == store.today ? "Today" : DayKey.date(date).formatted(.dateTime.weekday(.wide))).font(.body.weight(.semibold))
                 + Text(store.isCheatDay(date) ? " · cheat day" : "").font(.footnote).foregroundStyle(.secondary))
                Text(f.logged ? "\(Fmt.int(f.kcal)) of \(Fmt.int(f.budget)) kcal · \(Fmt.int(f.p)) g protein" : "Nothing logged")
                    .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer(minLength: 8)
            if date == store.today {
                Button { NotificationCenter.default.post(name: .openTab, object: 0) } label: { openDayLabel }.buttonStyle(.plain)
            } else if f.logged {
                NavigationLink { HistoryView(start: date) } label: { openDayLabel }
            }
        }
    }
    private var openDayLabel: some View {
        HStack(spacing: 3) { Text("Open day"); Image(systemName: "chevron.right").font(.caption2.weight(.bold)) }.font(.subheadline.weight(.bold)).foregroundStyle(Theme.accent)
    }

    /// On budget this week, protein over the last 30 days, and the streak.
    private func weekFigures(_ fs: [Store.DayFacts]) -> some View {
        let logged = fs.filter(\.logged), ok = logged.filter { store.underBudget($0) }.count
        let month = (1...30).map { store.dayFacts(DayKey.shift(store.today, days: -$0)) }.filter(\.logged)
        let hit = store.proteinGoal.map { g in month.filter { $0.p >= g * 0.9 }.count } ?? 0
        let pct = month.isEmpty ? 0 : Int((Double(hit) / Double(month.count) * 100).rounded())
        return HStack(spacing: 0) {
            figure(logged.isEmpty ? "–" : "\(ok)", unit: logged.isEmpty ? "" : "of \(logged.count)", note: "on budget", icon: nil)
            Divider().frame(height: 34)
            figure(store.proteinGoal == nil ? "–" : "\(pct)%", unit: "", note: store.proteinGoal == nil ? "no protein goal" : "protein days", icon: nil)
            Divider().frame(height: 34)
            figure("\(store.streakInfo.days)", unit: "", note: "day streak", icon: "🔥")
        }
    }

    private func figure(_ value: String, unit: String, note: String, icon: String?) -> some View {
        VStack(spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if let icon { FluentIcon(emoji: icon, size: 18) }
                Text(value).font(.title3.weight(.heavy)).monospacedDigit()
                if !unit.isEmpty { Text(unit).font(.footnote.weight(.semibold)).foregroundStyle(.secondary) }
            }
            Text(note).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: your plan, weigh-ins and food

    private func section(_ t: String) -> some View {
        Text(t).font(.headline.weight(.heavy)).foregroundStyle(.secondary).padding(.horizontal, 18).padding(.top, 22).padding(.bottom, 8)
    }

    /// The budget a day and the cheat day, which set everything else: tap to change them.
    private var planCard: some View {
        let base = pos(store.doc["budget"]) ?? store.baseBudget(store.today)
        let cheat = store.cheatWeekday.map { Calendar.current.shortWeekdaySymbols[$0] } ?? "None"
        let goal = pos(store.doc["goalWeight"])
        let fat = store.goalFatShown(now: store.trendWeight ?? store.latestWeight?.kg ?? 0)
        // One screen for both (19 Nov, PlanTabs): Budget and Cheat day open it on Plan, the goal on Goal, where it's set.
        // a link each, so the three are a third of the row each (Budget and Cheat day were one link sharing half, 18 Nov)
        return HStack(spacing: 0) {
            NavigationLink { PlanTabs(start: 0) } label: { planCell("Budget", Fmt.int(base), nil).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel("Budget, \(Fmt.int(base)) a day")
            Divider().frame(height: 40)
            NavigationLink { PlanTabs(start: 0) } label: { planCell("Cheat day", cheat, nil).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel("Cheat day, \(cheat)")
            Divider().frame(height: 40)
            NavigationLink { PlanTabs(start: 1) } label: {
                planCell("Goal", goal.map { "\(Fmt.one($0)) kg" } ?? "Set", fat.map { "\(Fmt.dec($0))%" }).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(goal.map { "Goal \(Fmt.one($0)) kg. Change" } ?? "Set a goal")
        }
        .padding(.trailing, 14)   // room for the chevron, the same for all three
        .overlay(alignment: .trailing) { Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary).padding(.trailing, 10) }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    /// One of Your plan's three: what it is, its value, and a line under it.
    private func planCell(_ title: String, _ value: String, _ under: String?) -> some View {
        VStack(spacing: 3) {
            Text(title).font(.footnote).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.heavy)).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.8)
            if let under { Text(under).font(.caption).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 14).padding(.horizontal, 6)
    }

    private var weighInsHeader: some View {
        HStack {
            Text("Weigh-ins").font(.headline.weight(.heavy)).foregroundStyle(.secondary)
            Spacer()
            NavigationLink { PlanTabs(start: 1) } label: { Text("See all").font(.subheadline.weight(.bold)).foregroundStyle(Theme.accent) }
        }
        .padding(.horizontal, 18).padding(.top, 22).padding(.bottom, 8)
    }

    /// The last three readings; tap one to change it. Everything else about your body (every reading, the scale) is
    /// behind See all.
    private var weighIns: some View {
        let recent = Array(store.bodyRows.filter { pos($0["weight"]) != nil }.sorted { str($0["day"]) > str($1["day"]) }.prefix(3))
        return VStack(spacing: 0) {
            if recent.isEmpty {
                Button { weighing = true } label: {
                    HStack { Text("No weigh-ins yet").foregroundStyle(.secondary); Spacer(); Text("Weigh in").font(.subheadline.weight(.bold)).foregroundStyle(Theme.accent) }
                        .padding(14)
                }
                .buttonStyle(.plain)
            }
            ForEach(recent.indices, id: \.self) { i in
                let r = recent[i]
                Button { editing = r } label: {
                    HStack {
                        Text(DayKey.date(str(r["day"])).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))).font(.body.weight(.semibold)).foregroundStyle(.primary)
                        Spacer()
                        Text(([pos(r["weight"]).map { "\(Fmt.kgRow($0)) kg" }, pos(r["fat"]).map { "\(Fmt.dec($0))%" }].compactMap { $0 }).joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if i < recent.count - 1 { Divider().padding(.leading, 14) }
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var food: some View {
        let meals = CheatDays.list(store.doc["meals"]).count
        let changes = store.habitItems.filter { $0.plan != nil }.count
        var rows: [(icon: String, title: String, value: String, to: AnyView)] = [
            ("book.closed.fill", "Recipes", meals == 0 ? "" : "\(meals) saved", AnyView(RecipesView())),
            ("checkmark", "Food habits", changes == 0 ? "" : "\(changes) change\(changes == 1 ? "" : "s")", AnyView(HabitsView())),
            ("clock.arrow.circlepath", "History", "", AnyView(HistoryView())),
        ]
        if store.isHelper { rows.append(("person.2.fill", "Family", "", AnyView(FamilyView()))) }
        return VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { i in
                let r = rows[i]
                NavigationLink { r.to } label: {
                    HStack(spacing: 12) {
                        Image(systemName: r.icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.accent)
                            .frame(width: 34, height: 34).background(Color(.tertiarySystemFill), in: Circle())
                        Text(r.title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                        Spacer(minLength: 4)
                        if !r.value.isEmpty { Text(r.value).font(.subheadline).foregroundStyle(.secondary).monospacedDigit() }
                        Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 11).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if i < rows.count - 1 { Divider().padding(.leading, 60) }
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
