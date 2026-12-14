import SwiftUI

/// Every way to add food in one sheet: search everything you've had and the food list, your usual foods
/// for this meal, favourites and recents. Barcode, photo, assistant and typing open their web screens for now.
struct AddSheet: View {
    @State var meal: String
    let onFlow: (WebFlow) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var settled = ""
    @State private var scanning = false
    @State private var photo = false
    @State private var meals = false
    @State private var typing = false
    @State private var chatting = false
    private var store: Store { Store.shared }

    init(meal: String, onFlow: @escaping (WebFlow) -> Void) {
        _meal = State(initialValue: meal)
        self.onFlow = onFlow
    }

    // a paid part of the app: the paywall in its place once the trial is over (Subscription, 28 Nov)
    var body: some View { Paid { unlocked } }

    @ViewBuilder private var unlocked: some View {
        NavigationStack {
            List {
                // the search as the list's first row (27 Nov): the nav-bar search sat on the title with a big gap under
                // it; here it's even, just under the title and as close to the meal card as the cards are to each other
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Search foods and your history", text: $query)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
                        if !query.isEmpty {
                            Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                                .buttonStyle(.plain).accessibilityLabel("Clear search")
                        }
                    }
                    .padding(.horizontal, 14).frame(height: 46)
                    .background(Color(.tertiarySystemFill), in: Capsule())
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                    .listRowBackground(Color.clear)
                }
                Section {
                    Picker("Meal", selection: $meal) { ForEach(Meals.all, id: \.self) { Text($0).tag($0) } }.pickerStyle(.segmented)
                    HStack(spacing: 8) {
                        way("barcode.viewfinder", "Barcode") { scanning = true }
                        way("camera.fill", "Photo") { photo = true }
                        // the assistant rises straight over this sheet, like Photo, and its Close lands back here (27 Nov:
                        // this sheet dropping, half a second of Today, then the assistant rising looked broken); typing
                        // goes through the chat, with "Type the numbers in" still under a search that finds nothing
                        way("sparkles", "Ask") { chatting = true }
                        way("book.closed.fill", "Recipes") { meals = true }
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
                }
                if settled.trimmingCharacters(in: .whitespaces).isEmpty { suggestions } else { results }
            }
            .listSectionSpacing(14)
            .contentMargins(.top, 10, for: .scrollContent)
            .keyboardDone()
            .task(id: query) {
                if query.isEmpty { settled = ""; return }
                try? await Task.sleep(nanoseconds: 220_000_000)
                if !Task.isCancelled { settled = query }
            }
            .navigationTitle(store.logDay.map { "\(meal), \(Store.when($0))" } ?? "Add to \(meal)")   // a past day says which
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .navigationDestination(for: EditTarget.self) { t in AmountView(target: t) { dismiss() } }
            .navigationDestination(isPresented: $typing) { ManualEntry(meal: meal) { dismiss() } }
            .navigationDestination(isPresented: $meals) { RecipesView() }
            .sheet(isPresented: $chatting) { AssistantView(meal: meal) }
            .sheet(isPresented: $photo) {
                PhotoSheet(meal: meal, onAdded: { photo = false; dismiss() }, onFlow: { f in photo = false; onFlow(f) })
            }
            .sheet(isPresented: $scanning) {
                ScanSheet(meal: meal, onAdded: { scanning = false; dismiss() }, onFlow: { f in
                    scanning = false
                    if f.view == "scan" { DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { photo = true } } else { onFlow(f) }
                })
            }
        }
    }

    @ViewBuilder private var suggestions: some View {
        let usual = store.usual(for: meal)
        let saved = store.quickEntries.filter { e in e.kind == .meal && !usual.contains(where: { $0.key == e.key }) }
        let shown = Set((usual + saved).map(\.key))
        let rest = store.quickEntries.filter { !shown.contains($0.key) }.prefix(20)
        if !usual.isEmpty {
            Section { ForEach(usual) { row($0) } } header: { Text("Your \(meal == "Snacks" ? "snacks" : meal == "Lunch" ? "lunches" : meal.lowercased() + "s")") }   // (not "lunchs")
                footer: { Text("Starred foods first, then what you have most at \(meal.lowercased()).") }
        }
        let ideas = store.ideaEntries(for: meal).filter { i in !usual.contains(where: { $0.name.lowercased() == i.name.lowercased() }) }
        if !ideas.isEmpty {
            Section { ForEach(ideas) { row($0) } } header: { Text("Ideas from your food plan") }
        }
        if !saved.isEmpty {
            Section {
                ForEach(saved) { row($0) }
            } header: {
                HStack { Text("Your recipes"); Spacer(); Button("See all") { meals = true }.font(.caption.weight(.bold)).textCase(nil) }
            }
        }
        if !rest.isEmpty {
            Section { ForEach(Array(rest)) { row($0) } } header: { Text("Recent") } footer: { Text("Swipe right on a food to star it. Stars stay at the top.") }
        }
        if usual.isEmpty && saved.isEmpty && rest.isEmpty {
            Section { Text("Foods you add come back here, so next time is one tap. Search above, or scan a barcode.").foregroundStyle(.secondary) }
        }
    }

    @ViewBuilder private var results: some View {
        let found = store.search(settled)
        // scanned foods with your own labels first, above anything generic
        let q = settled.lowercased()
        let cupboard = PantryItem.Saved.load(UserDefaults.standard.string(forKey: "pantry.scans") ?? "[]")
            .filter { s in q.split(separator: " ").allSatisfy { s.name.lowercased().contains($0) } }
        if !cupboard.isEmpty {
            Section("Your cupboard") {
                ForEach(cupboard) { s in
                    let b: JSON = ["name": s.name, "source": "label", "unit": "g", "kcalPer100": s.kcal100,
                                   "p100": s.p100 ?? 0, "c100": s.c100 ?? 0, "f100": s.f100 ?? 0, "servingSize": 100.0]
                    row(QuickEntry(key: "pantry:" + s.id, basis: b, kcal: s.kcal100, detail: s.line, uses: 0, lastUsed: "", kind: .food))
                }
            }
        }
        if !found.mine.isEmpty { Section("Things you've had") { ForEach(found.mine) { row($0) } } }
        if !found.foods.isEmpty {
            Section("Foods") {
                ForEach(found.foods.indices, id: \.self) { i in
                    let f = found.foods[i]
                    let kcal = pos(f["kcalPerServing"]) ?? pos(f["kcalPer100"]) ?? 0
                    let label = str(f["unitLabel"])
                    row(QuickEntry(key: "food:" + str(f["name"]), basis: f, kcal: kcal,
                                   detail: label.isEmpty ? "\(Fmt.int(num(f["kcalPer100"]) ?? 0)) kcal per 100 \(str(f["unit"]))" : "1 \(label)",
                                   uses: 0, lastUsed: "", kind: .food))
                }
            }
        }
        if found.mine.isEmpty && found.foods.isEmpty {
            Section {
                Text("Nothing matches \"\(settled)\".").foregroundStyle(.secondary)
                Button("Ask the assistant about it") { onFlow(WebFlow(view: "ask", opts: ["meal": meal, "q": query], title: "Assistant")) }
                Button("Type the numbers in") { typing = true }
            }
        }
    }

    private func row(_ e: QuickEntry) -> some View {
        let fav = store.isFavourite(e.key)
        return HStack(spacing: 12) {
            NavigationLink(value: EditTarget(basis: e.basis, kcal: e.kcal, editId: nil, meal: meal)) {
                HStack(spacing: 12) {
                    FoodDot(name: e.name)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.name).font(.body.weight(.semibold)).lineLimit(3)
                        if !e.detail.isEmpty { Text(e.detail).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer(minLength: 4)
                    if fav { Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow) }
                    Text(Fmt.int(e.kcal)).font(.body.weight(.bold)).monospacedDigit().foregroundStyle(Theme.accent)
                }
            }
            Button {
                store.add(e.basis, kcal: e.kcal, meal: meal)
                dismiss()
            } label: {
                Image(systemName: "plus.circle.fill").font(.system(size: 28)).foregroundStyle(Theme.accent)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Add \(e.name)")
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if e.kind != .food {
                Button { store.setFavourite(e, on: !fav) } label: { Label(fav ? "Unstar" : "Star", systemImage: fav ? "star.slash" : "star.fill") }
                    .tint(.yellow)
            }
        }
    }

    private func way(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            // four to a row since Type it went (27 Nov): a bigger icon and label, a little taller, to fill it
            VStack(spacing: 7) {
                // every icon in the same box, so a taller symbol (sparkles, book) can't make its tile taller (28 Nov)
                Image(systemName: symbol).font(.title).foregroundStyle(Theme.accent).frame(height: 32)
                Text(label).font(.subheadline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 6)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 16)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}
