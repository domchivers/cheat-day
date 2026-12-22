import SwiftUI

/// Recipes (2 Dec, design/recipes-screen-mockup.png): what was Meals, in the app's own look. Your saved recipes and the
/// recipe book on one screen: at the top, what's left today and three book dishes that fit it; then yours; then the
/// book's cuisines. Opened from Me, Progress and the Add sheet, inside their navigation.
struct RecipesView: View {
    enum Shelf: String, CaseIterable { case all = "All", yours = "Yours", book = "The book" }
    @State private var shelf: Shelf = .all
    @State private var editing: JSON?
    @State private var asking = false
    @State private var flash: String?
    /// Searching the book from All: what's above the box steps aside, so the box is at the top and the keyboard can't
    /// cover it (22 Dec).
    @State private var searching = false
    private var store: Store { Store.shared }
    private var book: RecipeBook { RecipeBook.shared }

    private var saved: [JSON] {
        let favs = dict(store.doc["favs"]), all = list(store.doc["meals"])
        let fav = { (m: JSON) in (dict(favs["meal:" + str(m["id"])])["on"] as? Bool) == true }
        return all.filter(fav) + all.filter { !fav($0) }
    }

    /// The page the pager is on (its own scroll position), kept in step with the pills.
    @State private var paged: Shelf? = .all
    /// Each page's own height (the pager is as tall as the page showing), and where the pager's top sits in the scroll.
    @State private var heights: [String: CGFloat] = [:]
    @State private var pagerTop: CGFloat = 0

    var body: some View {
        // (2 Dec, the owner: "you swipe then a little later it swipes… you can click on stuff by accident") the three
        // shelves as real pages side by side: the page follows the finger from the first move, and a swipe is the
        // scroll's own, so it can't land as a tap on a recipe. Each page scrolls up and down on its own.
        // (3 Dec, the owner: "see how we swipe up when in the cuisine? that's how the others should work too, not the odd
        // fade") one page-long scroll like a cuisine's: the big title and the pills go up with the recipes and the title
        // settles small in the bar. The three pages sit side by side inside it, as tall as the one showing.
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    shelves.padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 10)
                    ScrollView(.horizontal) {
                        // all three built up front (only three), so the first swipe to a page doesn't stop to build it
                        HStack(alignment: .top, spacing: 0) {
                            ForEach(Shelf.allCases, id: \.self) { s in
                                VStack(alignment: .leading, spacing: 16) {
                                    if s == .all && !searching { fitsCard }
                                    if s == .yours || (s == .all && !searching) { yours(s) }
                                    if s != .yours { BookBrowse(compact: s == .all, searching: s == .all ? $searching : .constant(false)) { go(.book) } }
                                }
                                .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 28)
                                // (4 Dec, the owner: "you can't scroll down here", the last cuisines cut off) each page at its
                                // own full height, never the pager's: offered the pager's height (the one measured before the
                                // book or its cuisines were in), the page squeezed into it and measured that again, so the
                                // pager never grew and the bottom of the page sat past the end of the scroll
                                .fixedSize(horizontal: false, vertical: true)
                                .background(GeometryReader { g in Color.clear.preference(key: PageHeights.self, value: [s.rawValue: g.size.height]) })
                                .containerRelativeFrame(.horizontal)
                                .id(s)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.paging)
                    .scrollPosition(id: $paged)
                    .scrollIndicators(.hidden)
                    .frame(height: heights[shelf.rawValue] ?? heights[Shelf.all.rawValue] ?? 700, alignment: .top)
                    .background(GeometryReader { g in Color.clear.preference(key: PagerTop.self, value: g.frame(in: .named("recipes")).minY) })
                    .id("pages")
                }
            }
            .coordinateSpace(name: "recipes")
            .scrollDismissesKeyboard(.immediately)
            .onPreferenceChange(PageHeights.self) { heights = $0 }
            .onPreferenceChange(PagerTop.self) { pagerTop = $0 }
            .onChange(of: paged) { _, p in if let p, p != shelf { withAnimation(.snappy(duration: 0.2)) { shelf = p } } }
            .onChange(of: searching) { _, on in if on && pagerTop < 0 { proxy.scrollTo("pages", anchor: .top) } }
            // a page swapped while far down the last one: the new page starts at its top (title stays small)
            .onChange(of: shelf) { _, _ in if pagerTop < 0 { withAnimation(.snappy(duration: 0.25)) { proxy.scrollTo("pages", anchor: .top) } } }
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .task(id: picksKey) { picks = makePicks() }
        .navigationTitle("Recipes")
        .navigationBarTitleDisplayMode(.large)
        .keyboardDone()
        .onAppear { book.load() }
        .overlay(alignment: .bottom) {
            if let flash {
                Text(flash).font(.subheadline.weight(.bold)).padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule()).padding(.bottom, 16).transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .sheet(item: Binding(get: { editing.map { RecipeBox(meal: $0) } }, set: { editing = $0?.meal })) { box in
            MealEditor(meal: box.meal) { editing = nil }
        }
        .sheet(isPresented: $asking) { AssistantView(meal: Meals.now) }
    }

    // MARK: All · Yours · The book

    private var shelves: some View {
        HStack(spacing: 8) {
            ForEach(Shelf.allCases, id: \.self) { s in
                let on = shelf == s
                Button { go(s) } label: {
                    HStack(spacing: 4) {
                        Text(s.rawValue).font(.subheadline.weight(.bold))
                        if s == .yours, !saved.isEmpty { Text("\(saved.count)").font(.subheadline.weight(.semibold)).opacity(0.7) }
                        if s == .book, book.ready { Text(Fmt.int(Double(book.recipes.count))).font(.subheadline.weight(.semibold)).opacity(0.7) }
                    }
                    .lineLimit(1)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .foregroundStyle(on ? Theme.accent : .primary)
                    .background(on ? Theme.accent.opacity(0.18) : Color(.secondarySystemGroupedBackground), in: Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }

    private func go(_ s: Shelf) {
        guard s != shelf else { return }
        // a pill tapped: the pager scrolls to its page (and the pill lights at once)
        shelf = s
        withAnimation(.snappy(duration: 0.3)) { paged = s }
    }

    // MARK: what fits the rest of today

    private var mealKey: String {
        switch Meals.now { case "Breakfast": return "breakfast"; case "Lunch": return "lunch"; case "Dinner": return "dinner"; default: return "snack" }
    }

    /// Three book dishes for this meal that fit what's left, the most protein for their calories first, a different
    /// three each day.
    /// Worked out once (sorting 5,000 recipes on every redraw made the swipe lag), again when the book or what's left changes.
    @State private var picks: [BookRecipe] = []
    private var picksKey: String { "\(book.ready)|\(Int(store.left / 50))|\(mealKey)" }

    private func makePicks() -> [BookRecipe] {
        guard book.ready else { return [] }
        let left = store.left
        let room = left >= 300 ? left : 450
        let key = left >= 300 ? mealKey : "snack"
        let fits = book.recipes.filter { $0.meal == key && $0.kcal <= room && $0.kcal >= 120 }
            .sorted { ($0.p / max($0.kcal, 1)) > ($1.p / max($1.kcal, 1)) }
        let top = Array(fits.prefix(30))
        guard !top.isEmpty else { return [] }
        let day = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 0
        return (0..<min(3, top.count)).map { top[(day * 3 + $0) % top.count] }
    }

    private var fitsCard: some View {
        let left = store.left
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Eyebrow(text: "Fits what's left", color: Theme.accent)
                Spacer(minLength: 8)
                Text(left >= 300 ? Meals.now : "Snacks").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Fmt.int(max(0, left))).font(.system(size: 40, weight: .heavy, design: .rounded)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.7)
                Text("kcal left today").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
            }
            if !book.ready {
                HStack(spacing: 8) { ProgressView(); Text("Opening the recipe book…").font(.footnote).foregroundStyle(.secondary) }
                    .frame(maxWidth: .infinity, minHeight: 90)
            } else if !picks.isEmpty {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(picks) { r in
                        NavigationLink { BookRecipeView(recipe: r) } label: { pickTile(r) }.buttonStyle(.plain)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            Button { asking = true } label: {
                Label("Ask for a recipe", systemImage: "sparkles").font(.headline).foregroundStyle(Theme.onAccent)
                    .frame(maxWidth: .infinity).frame(height: 48)
                    .background(Theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .background(Theme.hero, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func pickTile(_ r: BookRecipe) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FoodDot(name: r.name, size: 30)
            Text(r.name).font(.footnote.weight(.bold)).foregroundStyle(.primary).multilineTextAlignment(.leading)
                .lineLimit(3).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            (Text("\(Fmt.int(r.kcal)) · ").foregroundStyle(.secondary) + Text("\(Int(r.p.rounded())) g").foregroundStyle(BookStyle.green).fontWeight(.bold))
                .font(.caption).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(10)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: your saved recipes

    /// Your saved recipes: the first four on All, every one on Yours.
    private func yours(_ on: Shelf) -> some View {
        let today = Meals.all.filter { m in store.todayItems.contains { Meals.of($0) == m } }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Yours").font(.title3.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 4)
                Spacer(minLength: 8)
                Menu {
                    Button { editing = MealsView.blank() } label: { Label("Build a recipe", systemImage: "plus") }
                    ForEach(today, id: \.self) { m in
                        Button { editing = todays(m) } label: { Label("Save today's \(m.lowercased())", systemImage: "square.and.arrow.down") }
                    }
                } label: {
                    Label("New", systemImage: "plus").font(.subheadline.weight(.bold)).foregroundStyle(Theme.accent)
                        .padding(.horizontal, 12).padding(.vertical, 6).background(Theme.accent.opacity(0.16), in: Capsule())
                }
            }
            if saved.isEmpty {
                Text("Recipes you save come here: from the book, the assistant, or built yourself. They show in Add too, so a whole recipe goes in with one tap.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            } else {
                VStack(spacing: 0) {
                    let rows = keyed(on == .all ? Array(saved.prefix(4)) : saved)
                    ForEach(rows) { entry in
                        savedRow(entry.item)
                        if entry.index < rows.count - 1 { Divider().padding(.leading, 62) }
                    }
                    if on == .all && saved.count > 4 {
                        Divider().padding(.leading, 16)
                        Button { go(.yours) } label: {
                            Text("See all \(saved.count)").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 12)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
        }
    }

    private func savedRow(_ m: JSON) -> some View {
        let basis = store.mealBasis(m), per = num(basis["kcalPerServing"]) ?? 0
        let fav = (dict(dict(store.doc["favs"])["meal:" + str(m["id"])])["on"] as? Bool) == true
        // the Add sheet's row (2 Dec, the owner: match it): name with its portion under, ☆ if starred, calories in
        // blue on the right, and the same + to add it
        return HStack(spacing: 12) {
            Button { editing = m } label: {
                HStack(spacing: 12) {
                    FoodDot(name: str(m["name"]))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(str(m["name"])).font(.body.weight(.semibold)).foregroundStyle(.primary).lineLimit(2).multilineTextAlignment(.leading)
                        Text("\(num(basis["servingSize"]).map { "\(Fmt.int($0)) g a portion · " } ?? "")\(Int(num(basis["pServ"]) ?? 0)) g protein")
                            .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if fav { Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow) }
                    Text(Fmt.int(per)).font(.body.weight(.bold)).monospacedDigit().foregroundStyle(Theme.accent)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button {
                store.add(basis, kcal: per, meal: Meals.now)
                show("Added \(str(m["name"])) to \(Meals.now.lowercased())")
            } label: {
                Image(systemName: "plus.circle.fill").font(.system(size: 28)).foregroundStyle(Theme.accent)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add \(str(m["name"])) to \(Meals.now.lowercased())")
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .contextMenu {
            Button { editing = m } label: { Label("Open", systemImage: "square.and.pencil") }
            Button(role: .destructive) { store.perform(["type": "deleteMeal", "id": str(m["id"]), "at": nowMs()]) } label: { Label("Delete", systemImage: "trash") }
        }
    }

    private func todays(_ m: String) -> JSON {
        let items = store.todayItems.filter { Meals.of($0) == m }.map { it -> JSON in
            var c = it; c["id"] = uid(); c.removeValue(forKey: "meal")
            if pos(c["grams"]) == nil, let g = MealEditor.grams(it) { c["grams"] = g.rounded() }
            return c
        }
        var meal = MealsView.blank(); meal["name"] = "My \(m.lowercased())"; meal["items"] = items
        return meal
    }

    private func show(_ t: String) {
        withAnimation { flash = t }
        Task { try? await Task.sleep(nanoseconds: 2_200_000_000); withAnimation { if flash == t { flash = nil } } }
    }
}

private struct RecipeBox: Identifiable { let meal: JSON; var id: String { str(meal["id"]) } }

private struct PageHeights: PreferenceKey {
    static var defaultValue: [String: CGFloat] { [:] }
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) { value.merge(nextValue()) { $1 } }
}
private struct PagerTop: PreferenceKey {
    static var defaultValue: CGFloat { 0 }
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

enum BookStyle {
    static let green = Color(red: 0.36, green: 0.82, blue: 0.62)
    static let lilac = Color(red: 0.77, green: 0.63, blue: 1.0)
    static let honey = Color(red: 0.98, green: 0.78, blue: 0.40)
}

// MARK: the book: search, cuisines

/// One search over the whole book (names and local names: 닭갈비, phở), then the cuisines as tiles. In All, the first
/// six and a way to the rest.
struct BookBrowse: View {
    var compact: Bool
    /// The box has the keyboard, or something typed in it.
    @Binding var searching: Bool
    var seeAll: () -> Void
    @FocusState private var typing: Bool
    @State private var query = ""
    private var book: RecipeBook { RecipeBook.shared }

    // what the last finished search found, and what it was for: the rows are only rebuilt when typing pauses, not on
    // every letter (each letter filtered the whole book and rebuilt up to 60 rows, and the keyboard lagged, 9 Dec)
    @State private var found: [BookRecipe] = []
    @State private var searched = ""
    private var asked: String { query.trimmingCharacters(in: .whitespaces) }

    private func look() async {
        let q = asked
        guard RecipeNames.enough(q) else { found = []; searched = q; return }
        try? await Task.sleep(for: .milliseconds(180))
        guard !Task.isCancelled else { return }
        let hits = await book.search(q)
        guard !Task.isCancelled else { return }
        found = hits; searched = q
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(book.ready ? "Search \(Fmt.int(Double(book.recipes.count))) recipes" : "Search the recipe book", text: $query)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
                    .focused($typing).accessibilityIdentifier(compact ? "recipeSearchAll" : "recipeSearchBook")
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                        .buttonStyle(.plain).accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 14).frame(height: 46)
            .background(Color(.secondarySystemGroupedBackground), in: Capsule())
            if !book.ready {
                HStack(spacing: 8) { ProgressView(); Text("Opening the recipe book…").font(.footnote).foregroundStyle(.secondary) }
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else if RecipeNames.enough(asked) {
                if found.isEmpty {
                    // (said only once the search for these very letters has come back empty)
                    Text("Nothing in the book called that. Try another word, or ask the assistant.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
                        .opacity(searched == asked ? 1 : 0)
                } else {
                    BookRows(recipes: found, showGroup: true, foundBy: book.foundBy)
                }
            } else {
                let shown = book.shownGroups
                HStack(alignment: .firstTextBaseline) {
                    Text("Cuisines").font(.title3.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 4)
                    Spacer(minLength: 8)
                    if compact {
                        Button("See all \(shown.count)") { seeAll() }.font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent).buttonStyle(.plain)
                    } else {
                        Text("\(shown.count)").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 6)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(compact ? Array(shown.prefix(6)) : shown, id: \.self) { g in
                        NavigationLink { BookList(group: g) } label: { tile(g) }.buttonStyle(.plain)
                    }
                }
            }
        }
        .task(id: query) { await look() }
        .task(id: book.ready) { await book.readNames() }
        .onChange(of: typing) { _, on in searching = on || !query.isEmpty }
        .onChange(of: query) { _, q in searching = typing || !q.isEmpty }
    }

    private func tile(_ g: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FluentIcon(emoji: book.emoji(g), size: 30)
            Text(book.title(g)).font(.headline).foregroundStyle(.primary).lineLimit(2).minimumScaleFactor(0.85)
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Text("\(book.count(g)) recipes").font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        // every tile in a row as tall as its tallest (15 Dec: Italian sat shorter beside the two-line "Australian and British")
        .frame(maxWidth: .infinity, minHeight: 84, maxHeight: .infinity, alignment: .topLeading)
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// Book recipes as card rows: the dish, its local name and time, calories bold and protein green on the right.
struct BookRows: View {
    let recipes: [BookRecipe]
    var showGroup = false
    /// The name a search in another language found it by, shown in place of the dish's own.
    var foundBy: [Int: String] = [:]
    var body: some View {
        LazyVStack(spacing: 0) {
            // by the recipe, not its place in the list: a row that's still there after another letter is kept as it is
            ForEach(recipes) { r in
                NavigationLink { BookRecipeView(recipe: r) } label: { row(r) }.buttonStyle(.plain)
                if r.id != recipes.last?.id { Divider().padding(.leading, 64) }
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func row(_ r: BookRecipe) -> some View {
        let book = RecipeBook.shared
        let also: String = foundBy[r.id] ?? r.local
        let under = [also.isEmpty ? nil : also, showGroup && foundBy[r.id] == nil ? book.title(r.group) : nil, "\(r.minutes) min"].compactMap { $0 }.joined(separator: " · ")
        return HStack(spacing: 12) {
            FoodDot(name: r.name, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(r.name).font(.body.weight(.semibold)).foregroundStyle(.primary).lineLimit(2).multilineTextAlignment(.leading)
                Text(under).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 1) {
                Text(Fmt.int(r.kcal)).font(.headline.weight(.heavy)).monospacedDigit().foregroundStyle(.primary)
                Text("\(Int(r.p.rounded())) g protein").font(.caption.weight(.bold)).foregroundStyle(BookStyle.green)
            }
            .fixedSize()
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

/// One cuisine or everyday group: its meals as chips, sorted the way you choose.
struct BookList: View {
    let group: Int
    // (2 Dec) "Most protein" is the most grams first; the owner found the old per-calorie order put a 34 g ham first
    enum Order: String, CaseIterable {
        case protein = "Most protein", light = "Fewest calories", heavy = "Most calories", fits = "Fits what's left", quick = "Quickest", name = "A to Z"
    }
    @State private var meal = ""
    @State private var order: Order = .protein
    private var book: RecipeBook { RecipeBook.shared }

    var body: some View {
        let all = book.recipes.filter { $0.group == group }
        let meals = ["breakfast", "lunch", "dinner", "snack", "side"].filter { m in all.contains { $0.meal == m } }
        let left = Store.shared.left
        var shown = all.filter { meal.isEmpty || $0.meal == meal }
        switch order {
        case .protein: shown.sort { $0.p != $1.p ? $0.p > $1.p : $0.kcal < $1.kcal }
        case .light: shown.sort { $0.kcal < $1.kcal }
        case .heavy: shown.sort { $0.kcal > $1.kcal }
        case .fits: shown = shown.filter { $0.kcal <= max(left, 0) }.sorted { $0.p > $1.p }
        case .quick: shown.sort { $0.minutes < $1.minutes }
        case .name: shown.sort { $0.name < $1.name }
        }
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Chip(text: "All \(all.count)", on: meal.isEmpty) { meal = "" }
                        ForEach(meals, id: \.self) { m in
                            Chip(text: "\(m.capitalizedFirst) \(all.filter { $0.meal == m }.count)", on: meal == m) { meal = m }
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.horizontal, -16)
                HStack {
                    Text(meal.isEmpty ? "Every recipe" : meal.capitalizedFirst + (meal == "lunch" ? "es" : "s"))
                        .font(.title3.bold())
                    Spacer(minLength: 8)
                    Menu {
                        Picker("Order", selection: $order) { ForEach(Order.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                    } label: {
                        Label(order.rawValue, systemImage: "chevron.down").labelStyle(TrailingIcon())
                            .font(.subheadline.weight(.bold)).foregroundStyle(Theme.accent).lineLimit(1)
                            .padding(.horizontal, 12).padding(.vertical, 6).background(Theme.accent.opacity(0.16), in: Capsule())
                    }
                }
                if shown.isEmpty {
                    Text(order == .fits ? "Nothing here fits the \(Fmt.int(max(0, left))) kcal left today." : "Nothing here yet.")
                        .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
                } else {
                    BookRows(recipes: shown)
                }
            }
            .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 28)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(book.title(group))
        .navigationBarTitleDisplayMode(.large)
    }
}

/// A label with its icon after the words ("High protein ⌄").
private struct TrailingIcon: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.title; configuration.icon.imageScale(.small) }
    }
}

// MARK: one recipe

/// A book recipe (design/recipes-screen-mockup.png, 3): the navy card with the dish, its four numbers, servings and
/// whether it fits today; the ingredients, each with ⇄ (scan a barcode, your own food, the amount, take it out) and an
/// ingredient to add; the method. Every change recounts here, from each ingredient's own numbers. The book's recipe
/// never changes: this is your version, and Back to the original resets it.
struct BookRecipeView: View {
    let recipe: BookRecipe
    @State private var ings: [JSON]
    @State private var portions: Double
    @State private var swapping: SwapRef?
    @State private var scanFor: Int?
    @State private var scanning = false
    @State private var adding = false
    @State private var resizing: Int?
    @State private var resizeText = ""
    @State private var asking = false
    @State private var flash: String?
    @State private var saved = false
    @AppStorage("pantry.scans") private var scansJSON = "[]"
    private var store: Store { Store.shared }

    init(recipe: BookRecipe) {
        self.recipe = recipe
        _ings = State(initialValue: recipe.ings.map { RecipeBook.ingredient($0) })
        _portions = State(initialValue: recipe.portions)
    }

    private var used: [JSON] { ings.filter { $0["removed"] as? Bool != true } }
    private func total(_ k: String) -> Double { used.reduce(0) { $0 + (num($1[k]) ?? 0) } / max(portions, 1) }
    private var edited: Bool {
        portions != recipe.portions || ings.count != recipe.ings.count
            || ings.contains { $0["removed"] as? Bool == true || $0["swappedFrom"] != nil || $0["resized"] as? Bool == true }
    }
    private var meal: String { Meals.now }

    var body: some View {
        let k = total("kcal"), p = total("protein_g"), c = total("carbs_g"), f = total("fat_g")
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                hero(k, p, c, f)
                ingredients
                method
                if !recipe.notes.isEmpty {
                    Text(recipe.notes).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 16)
        }
        .scrollDismissesKeyboard(.immediately)
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                // the app's own bookmark (Glyphs), filling with its pop once saved, as on posts and songs
                Button { if !saved { save(k, p, c, f) } } label: { GlyphIcon(glyph: .save, size: 24, filled: saved).foregroundStyle(saved ? Theme.accent : .primary) }
                    .accessibilityLabel(saved ? "Saved to your recipes" : "Save to your recipes")
            }
        }
        // the two buttons at the foot, over the page with its own background, so the method never runs under them
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if let flash {
                    Text(flash).font(.subheadline.weight(.bold)).padding(.horizontal, 14).padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule()).transition(.opacity)
                }
                HStack(spacing: 10) {
                    Button {
                        store.add(Assistant.basis(name: recipe.name, kcal: k, grams: nil, p: p, c: c, f: f), kcal: k, meal: meal)
                        show("Added a portion to \(meal.lowercased())")
                    } label: {
                        Text("Add a portion").font(.headline).foregroundStyle(Theme.onAccent).lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity).frame(height: 50).background(Theme.accent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    Button { openChat() } label: {
                        Text("Change in chat").font(.headline).foregroundStyle(Theme.accent).lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity).frame(height: 50).background(Color(.secondarySystemGroupedBackground), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 8)
            .background(Color(.systemGroupedBackground).ignoresSafeArea(edges: .bottom))
        }
        .sheet(item: $swapping) { s in
            SwapPicker(original: s.name, grams: s.grams, portions: s.portions, foods: PantryItem.yourFoods,
                       cupboard: PantryItem.Saved.load(scansJSON)) { item in
                swapIn(s.index, item); swapping = nil
            } scan: { mode in
                swapping = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { scanFor = s.index; scanning = true }
                _ = mode
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $scanning) {
            PantryScanSheet(mode: .barcode, swapping: banner) { items in
                let names = Set(items.map { $0.name.lowercased() })
                scansJSON = PantryItem.Saved.save(items + PantryItem.Saved.load(scansJSON).filter { !names.contains($0.name.lowercased()) })
                if let i = scanFor, let first = items.first { swapIn(i, first, scanned: true) }
                scanFor = nil
            }
        }
        .sheet(isPresented: $adding) { FoodPicker { item in add(item) } }
        .sheet(isPresented: $asking) { AssistantView(meal: meal) }
        .alert(howMuch, isPresented: Binding(get: { resizing != nil }, set: { if !$0 { resizing = nil } })) {
            TextField("grams", text: $resizeText).keyboardType(.numberPad)
            Button("Save") {
                if let i = resizing, let v = Double(resizeText.filter(\.isNumber)), v > 0 { setGrams(i, v) }
                resizing = nil
            }
            Button("Cancel", role: .cancel) { resizing = nil }
        } message: { Text("For the whole dish, in grams. Its numbers and the totals follow.") }
    }

    /// What the scanner's banner says: the dish and the ingredient being swapped.
    private var banner: (into: String, what: String)? {
        guard let i = scanFor, i < ings.count else { return nil }
        let g = ings[i]
        let amount = pos(g["grams"]).map { " · \(Fmt.int($0)) g" } ?? ""
        return (into: recipe.name, what: str(g["name"]) + amount)
    }

    private var howMuch: String {
        guard let i = resizing, i < ings.count else { return "" }
        return "How much \(str(ings[i]["name"]).lowercased())?"
    }

    // MARK: the navy card

    private func hero(_ k: Double, _ p: Double, _ c: Double, _ f: Double) -> some View {
        let left = store.left - k
        let book = RecipeBook.shared
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Eyebrow(text: [book.title(recipe.group), recipe.meal.capitalizedFirst, "\(recipe.minutes) min"].joined(separator: " · "), color: Theme.accent)
                    .lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 8)
                Text("Per portion").font(.caption).foregroundStyle(.secondary).fixedSize()
            }
            HStack(alignment: .top, spacing: 12) {
                FoodDot(name: recipe.name, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(recipe.name).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                    if !recipe.local.isEmpty { Text(recipe.local).font(.headline).foregroundStyle(BookStyle.lilac) }
                }
            }
            HStack(spacing: 0) {
                stat(Fmt.int(k), "kcal"); stat("\(Int(p.rounded())) g", "protein"); stat("\(Int(c.rounded())) g", "carbs"); stat("\(Int(f.rounded())) g", "fat")
            }
            .padding(.vertical, 4)
            .contentTransition(.numericText())
            .animation(.snappy, value: k)
            HStack(spacing: 12) {
                Text("Serves").font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                roundButton("minus") { setPortions(portions - 1) }.disabled(portions <= 1).opacity(portions <= 1 ? 0.4 : 1)
                Text(Fmt.int(portions)).font(.headline.monospacedDigit()).frame(minWidth: 24)
                roundButton("plus") { setPortions(portions + 1) }.disabled(portions >= 20)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { fitTag(left); sourceTag }
                VStack(alignment: .leading, spacing: 6) { fitTag(left); sourceTag }
            }
        }
        .padding(16)
        .background(Theme.hero, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func stat(_ v: String, _ l: String) -> some View {
        VStack(spacing: 2) {
            Text(v).font(.title3.weight(.heavy)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(l).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func roundButton(_ symbol: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: symbol).font(.subheadline.weight(.bold)).foregroundStyle(Theme.accent)
                .frame(width: 32, height: 32).background(Theme.accent.opacity(0.14), in: Circle())
        }
        .buttonStyle(.plain)
    }

    private func tag(_ t: String, _ colour: Color) -> some View {
        Text(t).font(.caption.weight(.bold)).foregroundStyle(colour).lineLimit(1)
            .padding(.horizontal, 9).padding(.vertical, 5).background(colour.opacity(0.15), in: Capsule())
    }

    private func fitTag(_ left: Double) -> some View {
        left >= 0 ? tag("✓ Fits · \(Fmt.int(left)) left after", BookStyle.green) : tag("\(Fmt.int(-left)) over today", Theme.warn)
    }

    private var sourceTag: some View { edited ? tag("✎ Your version", BookStyle.honey) : tag("From the book", Theme.accent) }

    // MARK: ingredients

    private var ingredients: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Ingredients").font(.title3.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 4)
                Spacer(minLength: 8)
                if edited {
                    Button("Back to the original") { reset() }.font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent).buttonStyle(.plain)
                }
            }
            VStack(spacing: 0) {
                ForEach(ings.indices, id: \.self) { i in
                    ingredientRow(i)
                    Divider().padding(.leading, 56)
                }
                Button { adding = true } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "plus").font(.subheadline.weight(.heavy)).foregroundStyle(Theme.onAccent)
                            .frame(width: 28, height: 28).background(Theme.accent, in: Circle())
                        Text("Add an ingredient").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func underLine(_ g: JSON, kcal: String, out: Bool, from: String) -> String {
        if out { return "\(kcal) kcal · taken out" }
        if !from.isEmpty { return "\(kcal) kcal · instead of \(from.lowercased())" }
        if g["added"] as? Bool == true { return "\(kcal) kcal · added" }
        return "\(kcal) kcal"
    }

    @ViewBuilder private func ingredientRow(_ i: Int) -> some View {
        // (a row being animated away after Remove can ask for an index that's gone)
        if i < ings.count { ingredientContent(i, ings[i]) }
    }

    @ViewBuilder private func ingredientContent(_ i: Int, _ g: JSON) -> some View {
        let out = g["removed"] as? Bool == true, from = str(g["swappedFrom"])
        let kcal = Fmt.int(num(g["kcal"]) ?? 0)
        let under = underLine(g, kcal: kcal, out: out, from: from)
        HStack(spacing: 12) {
            FoodDot(name: str(g["name"]), size: 30)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(str(g["name"])).font(.subheadline.weight(.semibold)).strikethrough(out).lineLimit(2)
                    if g["scanned"] as? Bool == true, !out {
                        Text("SCANNED").font(.caption2.weight(.heavy)).foregroundStyle(Theme.bg)
                            .padding(.horizontal, 5).padding(.vertical, 1).background(BookStyle.honey, in: RoundedRectangle(cornerRadius: 4))
                            .fixedSize()
                    }
                }
                Text(under).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
            }
            Spacer(minLength: 6)
            if out {
                Button("Put back") { setOut(i, false) }.font(.subheadline.weight(.bold)).foregroundStyle(Theme.accent).buttonStyle(.plain).fixedSize()
            } else {
                Button { resizeText = pos(g["grams"]).map { Fmt.int($0) } ?? ""; resizing = i } label: {
                    Text(pos(g["grams"]).map { "\(Fmt.int($0)) g" } ?? str(g["amount"])).font(.subheadline.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(g["resized"] as? Bool == true ? Theme.accent : .secondary)
                }
                .buttonStyle(.plain).fixedSize().disabled(pos(g["grams"]) == nil)
                Menu {
                    Button { scanFor = i; scanning = true } label: { Label("Scan a barcode", systemImage: "barcode.viewfinder") }
                    Button { swapping = SwapRef(index: i, name: from.isEmpty ? str(g["name"]) : from, grams: num(g["grams"]) ?? 0, portions: portions) } label: {
                        Label("Swap for my own", systemImage: "arrow.left.arrow.right")
                    }
                    if pos(g["grams"]) != nil {
                        Button { resizeText = pos(g["grams"]).map { Fmt.int($0) } ?? ""; resizing = i } label: { Label("Change amount", systemImage: "scalemass") }
                    }
                    if !from.isEmpty, i < recipe.ings.count {
                        Button { undoSwap(i) } label: { Label("Back to \(from.lowercased())", systemImage: "arrow.uturn.backward") }
                    }
                    if g["added"] as? Bool == true {
                        Button(role: .destructive) { withAnimation(.snappy) { _ = ings.remove(at: i) } } label: { Label("Remove", systemImage: "trash") }
                    } else {
                        Button(role: .destructive) { setOut(i, true) } label: { Label("Take it out", systemImage: "minus.circle") }
                    }
                } label: {
                    Image(systemName: "arrow.left.arrow.right").font(.footnote.weight(.bold)).foregroundStyle(Theme.accent)
                        .frame(width: 30, height: 30).background(Theme.accent.opacity(0.14), in: Circle())
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Change \(str(g["name"]))")
            }
        }
        .opacity(out ? 0.5 : 1)
        .padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 6)
    }

    // MARK: method

    @ViewBuilder private var method: some View {
        if !recipe.steps.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Method").font(.title3.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 4)
                    Spacer(minLength: 8)
                    Text("\(recipe.steps.count) step\(recipe.steps.count == 1 ? "" : "s")").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(recipe.steps.indices, id: \.self) { i in
                        HStack(alignment: .top, spacing: 10) {
                            Text("\(i + 1)").font(.footnote.weight(.heavy)).foregroundStyle(Theme.onAccent)
                                .frame(width: 22, height: 22).background(Theme.accent, in: Circle())
                            Text(stepText(recipe.steps[i])).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(16)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
        }
    }

    /// A step with your swaps in it: "the rice cakes" reads as your scanned rice cake's name.
    private func stepText(_ s: String) -> String {
        var t = s
        for (i, g) in ings.enumerated() where i < recipe.ings.count {
            let from = str(g["swappedFrom"]), to = str(g["name"])
            guard !from.isEmpty, !to.isEmpty else { continue }
            let head = from.split(separator: ",").first.map(String.init) ?? from
            t = t.replacingOccurrences(of: head, with: to.lowercased(), options: .caseInsensitive)
        }
        return t
    }

    // MARK: changes

    private func setOut(_ i: Int, _ out: Bool) {
        guard i < ings.count else { return }
        withAnimation(.snappy) { ings[i]["removed"] = out ? true : nil }
    }

    private func setGrams(_ i: Int, _ g: Double) {
        guard i < ings.count, let was = pos(ings[i]["grams"]) else { return }
        let f = g / was
        withAnimation(.snappy) {
            for k in ["kcal", "protein_g", "carbs_g", "fat_g"] { if let v = num(ings[i][k]) { ings[i][k] = v * f } }
            ings[i]["grams"] = g
            ings[i]["resized"] = true
        }
    }

    /// More or fewer portions: every amount scales with them.
    private func setPortions(_ n: Double) {
        let n = min(20, max(1, n))
        guard n != portions else { return }
        let f = n / portions
        withAnimation(.snappy) {
            ings = ings.map { g in var x = g; for k in ["grams", "kcal", "protein_g", "carbs_g", "fat_g"] { if let v = num(g[k]) { x[k] = v * f } }; return x }
            portions = n
        }
    }

    /// Your food in place of an ingredient: its numbers per 100 g at the recipe's grams (a macro the label didn't give
    /// keeps the recipe's), or one of your portions per portion.
    private func swapIn(_ i: Int, _ item: PantryItem, scanned: Bool = false) {
        guard i < ings.count else { return }
        let g0 = ings[i]
        var x: JSON = ["name": item.name, "swappedFrom": str(g0["swappedFrom"]).isEmpty ? str(g0["name"]) : str(g0["swappedFrom"])]
        if scanned { x["scanned"] = true }
        if item.byPortion, let k = item.portionKcal {
            x["kcal"] = k * portions; x["protein_g"] = (item.portionP ?? 0) * portions
            x["carbs_g"] = (item.portionC ?? 0) * portions; x["fat_g"] = (item.portionF ?? 0) * portions
            x["amount"] = "\(Fmt.int(portions)) × \(item.portionLabel ?? "portion")"
        } else {
            let grams = pos(g0["grams"]) ?? 100
            x["grams"] = grams
            x["kcal"] = item.kcal100 * grams / 100
            x["protein_g"] = item.p100.map { $0 * grams / 100 } ?? g0["protein_g"]
            x["carbs_g"] = item.c100.map { $0 * grams / 100 } ?? g0["carbs_g"]
            x["fat_g"] = item.f100.map { $0 * grams / 100 } ?? g0["fat_g"]
        }
        withAnimation(.snappy) { ings[i] = x }
        show(scanned ? "Swapped in your \(item.name.lowercased())" : "Swapped in \(item.name.lowercased())")
    }

    /// The book's own ingredient back, at the servings you have now.
    private func undoSwap(_ i: Int) {
        guard i < ings.count, i < recipe.ings.count else { return }
        var x = RecipeBook.ingredient(recipe.ings[i])
        let f = portions / recipe.portions
        for k in ["grams", "kcal", "protein_g", "carbs_g", "fat_g"] { if let v = num(x[k]) { x[k] = v * f } }
        withAnimation(.snappy) { ings[i] = x }
    }

    private func add(_ item: JSON) {
        let k = num(item["kcal"]) ?? 0
        let m = FoodMath.macros(FoodMath.basisOf(item), kcal: k)
        var x: JSON = ["name": str(item["name"]), "kcal": k, "protein_g": m?.p ?? 0, "carbs_g": m?.c ?? 0, "fat_g": m?.f ?? 0, "added": true]
        if let g = pos(item["grams"]) { x["grams"] = g }
        withAnimation(.snappy) { ings.append(x) }
    }

    private func reset() {
        withAnimation(.snappy) {
            ings = recipe.ings.map { RecipeBook.ingredient($0) }
            portions = recipe.portions
        }
    }

    private func save(_ k: Double, _ p: Double, _ c: Double, _ f: Double) {
        let items: [JSON] = used.map { i in
            var it = Assistant.basis(name: str(i["name"]), kcal: num(i["kcal"]) ?? 0, grams: num(i["grams"]), p: num(i["protein_g"]) ?? 0, c: num(i["carbs_g"]) ?? 0, f: num(i["fat_g"]) ?? 0)
            it["id"] = uid(); it["kcal"] = Int((num(i["kcal"]) ?? 0).rounded())
            if let g = num(i["grams"]) { it["grams"] = g; it["unitLabel"] = "g" }
            return it
        }
        store.perform(["type": "saveMeal", "meal": ["id": uid(), "name": recipe.name, "portions": portions, "items": items, "steps": recipe.steps.map(stepText),
                                                    "saved": true, "updatedAt": ISO.now()] as JSON])
        saved = true
        show("Saved to your recipes")
    }

    /// The chat, with this recipe (as you have it now) already on its card, to change by asking.
    private func openChat() {
        let live = AssistantLive.shared
        var rc: JSON = ["name": recipe.name, "portions": portions, "ingredients": ings, "steps": recipe.steps.map(stepText), "notes": recipe.notes,
                        "book": true, "bookId": recipe.id, "cuisine": recipe.cuisine, "minutes": recipe.minutes]
        if !recipe.local.isEmpty { rc["local"] = recipe.local }
        let text = "Here's \(recipe.name) from the recipe book. Tell me what to change: \"no rice\", \"swap the chicken for prawns\", \"make it for 2\"."
        live.turns = [Assistant.Turn(me: false, text: text, result: ["kind": "recipe", "recipe": rc, "reply": text, "meal": meal])]
        live.chatId = uid(); live.done = [:]; live.addedFoods = [:]; live.mealNames = [:]; live.problem = nil; live.used = Date()
        asking = true
    }

    private func show(_ t: String) {
        withAnimation { flash = t }
        Task { try? await Task.sleep(nanoseconds: 2_000_000_000); withAnimation { if flash == t { flash = nil } } }
    }
}
