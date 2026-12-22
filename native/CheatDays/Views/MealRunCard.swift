import SwiftUI

/// The running card of a meal chat, shown under the latest answer only. Redrawn 22 Dec in the food cards' own style
/// (design/meal-card-usual-mockup.html): a title and one total, then a row a dish with its icon, its kcal and protein,
/// its amount (tap it to change it: one more or less of a count, grams typed) and a tick for "I've had this".
/// 1. Before eating: the plan in the order to eat it, and what it comes to. Nothing counts until it's ticked or said.
/// 2. While eating: had so far, have next. Ticked dishes, at the amounts shown, are what gets added.
/// 3. Done (nothing more to suggest): what they had and one Add; had more later, the same entry is changed.
struct MealRunCard: View {
    let result: JSON
    let turn: UUID
    let meal: String
    @State private var editing: String?
    private var live: AssistantLive { AssistantLive.shared }
    private var store: Store { Store.shared }

    var body: some View {
        let had: [JSON] = MealChat.tally(result), next: [JSON] = MealChat.next(result)
        VStack(alignment: .leading, spacing: 8) {
            top(had, next)
            if !had.isEmpty {
                header(next.isEmpty ? "You had" : "Had so far")
                rows(had, had: true)
            }
            if !next.isEmpty {
                header("Have next, in this order")
                rows(next, had: false)
            }
            Text(foot(next)).font(.caption2).foregroundStyle(.secondary)
            buttons(had, next)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: the top

    @ViewBuilder private func top(_ had: [JSON], _ next: [JSON]) -> some View {
        let t: MealChat.Totals = MealChat.totals(had), n: MealChat.Totals = MealChat.totals(next)
        let named: String = str(dict(result["estimate"])["name"])
        let count: Int = had.count + next.count
        let under: String = had.isEmpty || next.isEmpty ? "\(count) dish\(count == 1 ? "" : "es")" : "\(had.count) had · \(next.count) to go"
        Text(named.isEmpty ? meal : named).font(.headline)
        Text(under).font(.caption).foregroundStyle(.secondary)
        VStack(alignment: .leading, spacing: 2) {
            Text("\(Fmt.int(had.isEmpty ? n.kcal : t.kcal)) kcal").font(.headline.weight(.heavy)).monospacedDigit()
            Text(beside(had, next, t, n)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    /// What goes with the big number: the plan against what's left before eating, the tally and where it's heading while
    /// eating, the macros at the end.
    private func beside(_ had: [JSON], _ next: [JSON], _ t: MealChat.Totals, _ n: MealChat.Totals) -> String {
        let base: JSON = dict(result["mealBase"])
        let left: Double = num(base["kcal"]) ?? 0, need: Double = num(base["p"]) ?? 0
        if had.isEmpty {
            var s: String = "P \(Int(n.p.rounded()))g if you have these"
            if left > 0 {
                let protein: String = need > 0 ? " and \(Int(need.rounded()))g" : ""
                s += " · \(Fmt.int(left)) kcal\(protein) left today"
            }
            return s
        }
        if next.isEmpty { return "P \(Int(t.p.rounded()))g · C \(Int(t.c.rounded()))g · F \(Int(t.f.rounded()))g" }
        return "P \(Int(t.p.rounded()))g so far · \(Fmt.int(t.kcal + n.kcal)) kcal and \(Int((t.p + n.p).rounded()))g if you finish it"
    }

    private func foot(_ next: [JSON]) -> String {
        let pictured: Bool? = result["mealPhotos"] as? Bool
        let from: String = pictured == true ? " from your photos" : pictured == false ? " from what you sent" : ""
        return (next.isEmpty ? "" : "Tick each one as you have it. ") + "Estimates\(from), give or take 20%."
    }

    private func header(_ title: String) -> some View {
        Text(title).font(.caption2.weight(.heavy)).textCase(.uppercase).foregroundStyle(.secondary).padding(.top, 4)
    }

    // MARK: the rows

    @ViewBuilder private func rows(_ items: [JSON], had: Bool) -> some View {
        ForEach(items.indices, id: \.self) { i in
            row(items[i], had: had, index: i)
        }
    }

    /// The dish and its amount, apart: a tally's part is "Lamb chop, 3 pieces", a suggestion has them in two.
    private func words(_ x: JSON, had: Bool) -> (food: String, amount: String) {
        had ? MealChat.split(str(x["name"])) : (str(x["name"]), str(x["amount"]))
    }

    private func row(_ x: JSON, had: Bool, index: Int) -> some View {
        let key: String = (had ? "h" : "n") + "-\(index)"
        let w: (food: String, amount: String) = words(x, had: had)
        let kcal: Double = num(x["kcal"]) ?? 0, p: Double = num(x["protein_g"]) ?? 0
        let m: (n: Double, unit: String)? = MealChat.measure(w.amount)
        let numbers: String = "\(Fmt.int(kcal)) kcal · P \(Int(p.rounded()))g"
        return VStack(alignment: .trailing, spacing: 6) {
            HStack(spacing: 10) {
                FoodDot(name: w.food, size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(w.food).font(.subheadline.weight(.medium)).multilineTextAlignment(.leading)
                    Text(numbers).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                amountButton(w.amount, key: key, can: m != nil, food: w.food)
                tick(had: had, index: index, food: w.food)
            }
            if editing == key, let m { changer(m.n, m.unit, had: had, index: index) }
        }
        .padding(.vertical, 2)
    }

    /// The amount on the right: with a number in it, a tap opens its − and +.
    @ViewBuilder private func amountButton(_ amount: String, key: String, can: Bool, food: String) -> some View {
        if amount.isEmpty { EmptyView() }
        else if can {
            Button { withAnimation(.snappy) { editing = editing == key ? nil : key } } label: {
                Text(amount).font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(editing == key ? Theme.accent : Color.secondary)
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain).accessibilityLabel("\(food), \(amount)").accessibilityHint("Changes how much")
        } else {
            Text(amount).font(.caption).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.trailing)
        }
    }

    private func tick(had: Bool, index: Int, food: String) -> some View {
        Button { toggle(had: had, index: index) } label: {
            Image(systemName: had ? "checkmark.circle.fill" : "circle").font(.title3)
                .foregroundStyle(had ? Color.green : Color(.tertiaryLabel))
                .frame(width: 32, height: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(had ? "Had \(food)" : "Not had \(food) yet")
        .accessibilityIdentifier(had ? "mealHad-\(index)" : "mealNext-\(index)")
    }

    private func toggle(had: Bool, index: Int) {
        editing = nil
        change { (r: JSON) -> JSON in had ? MealChat.unticked(r, had: index) : MealChat.ticked(r, next: index) }
    }

    /// One more or one less of a count; grams ten at a time, or typed in the middle.
    @ViewBuilder private func changer(_ n: Double, _ unit: String, had: Bool, index: Int) -> some View {
        if MealChat.weighed(unit) {
            SizeStepper(less: { set(max(10, n - 10), had: had, index: index) }, more: { set(n + 10, had: had, index: index) }) {
                NumberBox(value: n, unit: unit) { (v: Double) in set(v, had: had, index: index) }
            }
        } else {
            SizeStepper(value: MealChat.said(n, unit), less: { set(max(1, n - 1), had: had, index: index) }, more: { set(n + 1, had: had, index: index) })
        }
    }

    private func set(_ n: Double, had: Bool, index: Int) {
        change { (r: JSON) -> JSON in MealChat.amountSet(r, had: had, index: index, to: n) }
    }

    /// A change made on the card: kept on the chat's answer, so the next message goes with it.
    private func change(_ f: (JSON) -> JSON) {
        guard let i = live.turns.firstIndex(where: { $0.id == turn }) else { return }
        let now: JSON = f(live.turns[i].result ?? result)
        withAnimation(.snappy) { live.turns[i].result = now }
        live.keep(store)
    }

    // MARK: adding

    /// One entry for the whole meal: Added once the day has this tally, Update when they've had more since. Nothing
    /// ticked: Add all. Some ticked: Add what I've had, with Add all beside it.
    @ViewBuilder private func buttons(_ had: [JSON], _ next: [JSON]) -> some View {
        let id: String? = MealChat.entryId(live.turns)
        let item: JSON? = id.flatMap { i in store.todayItems.first { str($0["id"]) == i } }
        let on: Bool = id.map { store.hasItem($0) } ?? false
        let same: Bool = !had.isEmpty && MealChat.matches(item, parts: had)
        let what: String = meal.lowercased()
        let title: String = same ? "Added" : on ? "Update \(what)" : next.isEmpty ? "Add \(what) to today" : "Add what I've had"
        HStack(spacing: 10) {
            if had.isEmpty {
                wide("Add all", icon: "plus.circle.fill", faded: false) { addAll(over: on ? id : nil) }
            } else {
                wide(title, icon: same ? "checkmark" : "plus.circle.fill", faded: same) { add(had, over: on ? id : nil) }
                    .disabled(same)
                if !next.isEmpty { small("Add all") { addAll(over: on ? id : nil) } }
            }
        }
        .padding(.top, 4)
        Text("Adds one entry. Had more later? The same entry updates.").font(.caption2).foregroundStyle(.secondary)
    }

    private func wide(_ title: String, icon: String, faded: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity).frame(height: 40)
                .foregroundStyle(faded ? Color.primary : Theme.onAccent)   // done: dark ink on the faded colour couldn't be read in dark mode
                .background(Theme.accent.opacity(faded ? 0.25 : 1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func small(_ title: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(title).font(.subheadline.weight(.bold)).foregroundStyle(Theme.accent)
                .padding(.horizontal, 14).frame(height: 40)
                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    /// Everything on the card, had: ticked in one go and added.
    private func addAll(over old: String?) {
        editing = nil
        guard let i = live.turns.firstIndex(where: { $0.id == turn }) else { return }
        let all: JSON = MealChat.allTicked(live.turns[i].result ?? result)
        live.turns[i].result = all
        add(MealChat.tally(all), over: old)
    }

    private func add(_ had: [JSON], over old: String?) {
        let named = str(dict(result["estimate"])["name"])
        let id = MealChat.put(had, name: named.isEmpty ? meal : named, meal: meal, over: old, store: store)
        if let i = live.turns.firstIndex(where: { $0.id == turn }) {
            var r = live.turns[i].result ?? [:]
            r["mealEntry"] = id
            withAnimation { live.turns[i].result = r }
        }
        live.keep(store)
    }
}
