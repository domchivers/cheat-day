import SwiftUI

/// The week card on Today (design/week-card-mockup.png v2), in the Me screen's own pieces: the navy card and its blue
/// label, big rounded numbers, the "On track." strip, the full-width button like Weigh in, and a tinted pill.
struct WeekCardView: View {
    let card: WeekCard
    let check: CheckIn
    /// The check-in's budget change, taken (true) or not (false); either way Monday's card is done.
    var finish: (Bool) -> Void
    var hide: () -> Void
    var fullCheckIn: () -> Void
    var plan: (String) -> Void
    @State private var why = false
    @State private var picks = false
    @State private var open: BookRecipe?
    private var store: Store { Store.shared }
    private var book: RecipeBook { RecipeBook.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Eyebrow(text: card.kind == .monday ? "Your week" : "Since Monday", color: Theme.heroLabel)
                Spacer(minLength: 8)
                Text(card.kind == .monday ? "Weekly check-in" : "Last few days").font(.caption.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
            }
            Text(card.title).font(.title3.weight(.bold)).fixedSize(horizontal: false, vertical: true)
            if !card.stats.isEmpty {
                HStack(spacing: 0) {
                    ForEach(card.stats.indices, id: \.self) { i in
                        let s = card.stats[i]
                        VStack(spacing: 2) {
                            Text(s.value).font(.system(size: 26, weight: .heavy, design: .rounded)).monospacedDigit()
                                .foregroundStyle(s.ok ? Color.primary : Theme.warn).lineLimit(1).minimumScaleFactor(0.7)
                            Text(s.label).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            if card.trend.count >= 3 { TrendLine(points: card.trend, want: card.want).frame(height: 46) }
            if let s = card.strip {
                (Text(s.bold).bold() + Text(" " + s.text)).font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 11).padding(.vertical, 9).frame(maxWidth: .infinity, alignment: .leading)
                    .background((s.ok ? Color.green : Theme.warn).opacity(0.16), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            }
            if !card.changes.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(card.changes.indices, id: \.self) { i in
                        let c = card.changes[i]
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(c.mark).font(.footnote.weight(.heavy)).foregroundStyle(c.up ? Theme.walk : Theme.warn).frame(width: 14)
                            Text(c.text).font(.footnote).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            if card.kind == .protein { dishes }
            if why {
                Text(card.why).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            action
            HStack {
                pill
                Spacer(minLength: 8)
                Button { if card.kind == .monday { fullCheckIn() } else { withAnimation(.snappy(duration: 0.22)) { why.toggle() } } } label: {
                    HStack(spacing: 2) { Text(card.kind == .monday ? "Why" : (why ? "Less" : "Why")); Image(systemName: "chevron.right") }
                        .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 6)
        .listRowBackground(Theme.hero)
        .accessibilityIdentifier("weekCard")
        .task { if card.kind == .protein { book.load() } }
        .sheet(isPresented: $picks) { NavigationStack { BookPicks(meal: card.meal ?? "Dinner") } }
        .sheet(item: $open) { r in NavigationStack { BookRecipeView(recipe: r) } }
    }

    /// The one fix, as Me's Weigh in: the check-in's budget change, the recipes for the meal that's short, or ideas
    /// for a lighter meal. A good week has none.
    @ViewBuilder private var action: some View {
        switch card.kind {
        case .monday:
            if let step = card.step {
                VStack(spacing: 6) {
                    Button { finish(true) } label: {
                        Label(step > 0 ? "Add \(Fmt.int(step)) kcal a day" : "Take \(Fmt.int(-step)) kcal a day off", systemImage: step > 0 ? "plus" : "minus")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 4)
                    }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).foregroundStyle(Theme.onAccent)
                    Text("\(Fmt.int(check.now)) → \(Fmt.int(check.now + step)) a day from today").font(.caption).foregroundStyle(.secondary)
                }
            }
        case .protein:
            Button { picks = true } label: {
                Label("More high-protein \(BookPicks.plural(card.meal ?? "Dinner"))", systemImage: "magnifyingglass")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).foregroundStyle(Theme.onAccent)
        case .budget:
            Button { plan(card.meal ?? Meals.now) } label: {
                Label("Ideas for a lighter \((card.meal ?? Meals.now).lowercased())", systemImage: "sparkles")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).foregroundStyle(Theme.onAccent)
        }
    }

    /// The quieter choice, as a tinted pill: keep the budget, or put the card away till Monday.
    private var pill: some View {
        let label: String
        if card.kind == .monday { label = card.step != nil ? "Keep \(Fmt.int(check.now))" : (card.good ? "Nice, see you Monday" : "Got it, see you Monday") }
        else { label = "Hide till Monday" }
        return Button { if card.kind == .monday { finish(false) } else { hide() } } label: {
            Text(label).font(.subheadline.weight(.bold)).foregroundStyle(Theme.accent).lineLimit(1).minimumScaleFactor(0.6)
                .padding(.horizontal, 12).padding(.vertical, 7).background(Theme.accent.opacity(0.16), in: Capsule())
        }
        .buttonStyle(.borderless)
    }

    /// Two dishes from the book for the meal that's short, that fit what's left today.
    @ViewBuilder private var dishes: some View {
        let top = BookPicks.top(meal: card.meal ?? "Dinner", left: store.left, count: 2)
        if !top.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Eyebrow(text: "Fits the \(Fmt.int(max(0, store.left))) left today", color: Theme.heroLabel).padding(.bottom, 4)
                ForEach(top) { r in
                    Button { open = r } label: {
                        HStack(spacing: 10) {
                            FoodDot(name: r.name, size: 30)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(r.name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                                Text([r.local.isEmpty ? nil : r.local, "\(r.minutes) min"].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 6)
                            VStack(alignment: .trailing, spacing: 0) {
                                Text(Fmt.int(r.kcal)).font(.subheadline.weight(.heavy)).monospacedDigit()
                                Text("\(Int(r.p.rounded())) g protein").font(.caption2.weight(.bold)).foregroundStyle(BookStyle.green)
                            }
                            .fixedSize()
                        }
                        .padding(.vertical, 7)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    Divider().opacity(0.4)
                }
            }
        }
    }
}

/// The last four weeks' weigh-ins as a line, with the plan's line dashed from where it started.
struct TrendLine: View {
    let points: [(x: Double, kg: Double)]
    let want: Double?
    var body: some View {
        GeometryReader { g in
            let kgs = points.map(\.kg)
            let first = kgs.first ?? 0
            // the plan's line: from the first weigh-in at the plan's pace over four weeks
            let planEnd = first + (want ?? 0) * 4
            let lo = min(kgs.min() ?? 0, planEnd) - 0.2, hi = max(kgs.max() ?? 0, planEnd) + 0.2
            let y = { (kg: Double) -> CGFloat in g.size.height * CGFloat(1 - (kg - lo) / max(hi - lo, 0.1)) }
            ZStack {
                if want != nil {
                    Path { p in p.move(to: CGPoint(x: 0, y: y(first))); p.addLine(to: CGPoint(x: g.size.width, y: y(planEnd))) }
                        .stroke(Theme.walk.opacity(0.8), style: StrokeStyle(lineWidth: 2, dash: [5, 6]))
                }
                Path { p in
                    for (i, pt) in points.enumerated() {
                        let c = CGPoint(x: g.size.width * CGFloat(pt.x), y: y(pt.kg))
                        if i == 0 { p.move(to: c) } else { p.addLine(to: c) }
                    }
                }
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

/// High-protein book recipes for one meal that fit what's left today, most protein first.
struct BookPicks: View {
    let meal: String
    @Environment(\.dismiss) private var dismiss
    private var book: RecipeBook { RecipeBook.shared }

    /// "dinners", "lunches" (not "lunchs"), "snacks".
    static func plural(_ meal: String) -> String { meal == "Lunch" ? "lunches" : meal == "Snacks" ? "snacks" : meal.lowercased() + "s" }

    static func key(_ meal: String) -> String {
        switch meal { case "Breakfast": return "breakfast"; case "Lunch": return "lunch"; case "Dinner": return "dinner"; default: return "snack" }
    }

    @MainActor static func top(meal: String, left: Double, count: Int) -> [BookRecipe] {
        let k = key(meal), room = left >= 300 ? left : 600
        // a lunch can be a dinner and the other way round
        let fits = RecipeBook.shared.recipes.filter { r in (r.meal == k || (k != "breakfast" && k != "snack" && (r.meal == "lunch" || r.meal == "dinner"))) && r.kcal <= room }
        let mine = fits.filter { $0.meal == k }
        return Array((mine.count >= count ? mine : fits).sorted { $0.p > $1.p }.prefix(count))
    }

    var body: some View {
        let left = Store.shared.left
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("The most protein first, all fitting the \(Fmt.int(max(0, left))) kcal left today.").font(.footnote).foregroundStyle(.secondary)
                if !book.ready { ProgressView().frame(maxWidth: .infinity, minHeight: 80) }
                else { BookRows(recipes: Self.top(meal: meal, left: left, count: 40), showGroup: true) }
            }
            .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle("High-protein \(Self.plural(meal))")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        .task { book.load() }
    }
}
