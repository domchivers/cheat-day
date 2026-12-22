import Foundation

/// The recipe book (2 Dec): 4,937 home recipes from 63 cuisines and everyday groups, written and checked once on the
/// PC (design/recipes), every ingredient mapped to an exact food in the tables. Bundled as recipe-book.json, made by
/// the scratchpad's recipe-export.js, which also works out ahead of time what the matcher needs: which ingredient
/// "concepts" each recipe has (chicken breast, peppers…) and how much, vegetarian and vegan, spicy, the cuisines it
/// counts as, its big meats. The phone only reads the request and adds up the scores, so a recipe is found without the AI.
struct BookRecipe: Identifiable, Hashable {
    struct Ing: Hashable {
        let name: String
        let grams: Double
        let kcal, p, c, f: Double
        /// A main source of protein (meat, fish, tofu, eggs, lentils): what a protein top-up adds more of.
        let prot: Bool
    }
    let id: Int
    let name: String
    let local: String
    let group: Int
    let cuisine: String
    let meal: String
    let portions: Double
    let minutes: Int
    let kcal, p, c, f: Double
    let veg, vegan, spicy: Bool
    let cuisineGroups: [Int]
    let hits: [Int: Double]
    let mains: [[Int]]
    let ings: [Ing]
    let steps: [String]
    let notes: String

    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

@Observable @MainActor
final class RecipeBook {
    static let shared = RecipeBook()

    private(set) var recipes: [BookRecipe] = []
    private(set) var groups: [String] = []
    var ready: Bool { !recipes.isEmpty }

    // the matcher's words, from the same file
    fileprivate var concepts: [String] = []
    fileprivate var prot: [Bool] = []
    fileprivate var phrases: [(String, Int)] = []
    fileprivate var phraseIndex: [String: Int] = [:]
    fileprivate var cuisines: [(String, [Int])] = []
    fileprivate var meals: [(String, String)] = []
    fileprivate var dish: [String: String] = [:]
    fileprivate var stop: Set<String> = []

    @ObservationIgnored private var loading: Task<Void, Never>?
    /// Each recipe's names, made once: the search box's haystack.
    @ObservationIgnored private var searchKeys: [RecipeNames.Key] = []
    /// What the last search found a recipe by, when that was its name in another language ("닭가슴살" on an English one):
    /// shown under the recipe's name in the results.
    private(set) var foundBy: [Int: String] = [:]

    @ObservationIgnored private var naming: Task<Void, Never>?

    /// The names in every language made ready, once, off the main thread. It takes a second or so: started when the
    /// search box is on screen, so the first search doesn't wait on a blank page (22 Dec).
    func readNames() async {
        guard ready, searchKeys.count != recipes.count else { return }
        if naming == nil {
            let plain: [(String, String)] = recipes.map { ($0.name, $0.local) }
            naming = Task {
                self.searchKeys = await Task.detached(priority: .userInitiated) { RecipeNames.keys(plain) }.value
                self.naming = nil
            }
        }
        await naming?.value
    }

    /// The recipes whose names hold every word typed, looked for off the main thread. The search box filtered all
    /// five thousand on every letter, in the middle of drawing, and typing lagged (9 Dec). Every recipe is found by its
    /// name in thirteen other languages too (recipe-names.json, 22 Dec), and Chinese by either way of writing it.
    func search(_ query: String, limit: Int = 60) async -> [BookRecipe] {
        await readNames()
        let keys = searchKeys
        let hits: [RecipeNames.Hit] = await Task.detached(priority: .userInitiated) { RecipeNames.find(query, in: keys, limit: limit) }.value
        guard !Task.isCancelled else { return [] }
        var by: [Int: String] = [:]
        for h in hits { if let n = h.by { by[h.index] = n } }
        foundBy = by
        return hits.compactMap { recipes.indices.contains($0.index) ? recipes[$0.index] : nil }
    }

    /// Read once, off the main thread (5 MB), the first time anything needs it.
    func load() {
        guard recipes.isEmpty, loading == nil else { return }
        loading = Task {
            let parsed = await Task.detached(priority: .userInitiated) { () -> Parsed? in Self.parse() }.value
            if let parsed { self.apply(parsed) }
        }
    }

    /// Loaded, waiting for it if it's still being read.
    func ensure() async {
        load()
        await loading?.value
    }

    /// The groups in the order they're shown: the main cuisines, then the rest A to Z, then the everyday ones.
    var shownGroups: [Int] {
        let lead = ["Australian and British", "Italian", "Chinese", "Indian", "Japanese", "Korean", "Thai", "Mexican", "Vietnamese", "Greek", "Middle Eastern", "American"]
        let first = lead.compactMap { groups.firstIndex(of: $0) }
        let everyday = groups.indices.filter { groups[$0].hasPrefix("Everyday") && !first.contains($0) }.sorted { groups[$0] < groups[$1] }
        let rest = groups.indices.filter { !first.contains($0) && !everyday.contains($0) }.sorted { groups[$0] < groups[$1] }
        return first + rest + everyday
    }

    private(set) var counts: [Int: Int] = [:]
    func count(_ group: Int) -> Int { counts[group] ?? 0 }

    /// "Everyday: soups" reads "Soups" on a tile.
    func title(_ group: Int) -> String {
        guard groups.indices.contains(group) else { return "" }
        let g = groups[group]
        return g.hasPrefix("Everyday: ") ? String(g.dropFirst(10)).capitalizedFirst : g
    }

    /// One picture for a group: the dish it's best known for, as the food icons draw it.
    func emoji(_ group: Int) -> String {
        let g = groups.indices.contains(group) ? groups[group].lowercased() : ""
        // (2 Dec, the owner: "a lot of places without icons") every group by its full name first, by the dish it's
        // best known for; "Central American" used to catch "american" and get a burger
        let named: [String: String] = [
            "peruvian, bolivian and ecuadorian": "🐟", "burmese": "🍜", "cambodian": "🍲", "georgian, armenian and azerbaijani": "🥟",
            "central asian and afghan": "🍚", "hungarian, czech and balkan": "🥘", "colombian and venezuelan": "🫓", "dutch and belgian": "🍟",
            "lao": "🥗", "mongolian": "🥟", "scandinavian": "🐟", "central american": "🫔", "latin american": "🌮",
            "southern african": "🥩", "west african": "🍚", "east african": "🫓", "african": "🍲"
        ]
        if let e = named[g] { return e }
        let table: [(String, String)] = [
            ("korean", "🍲"), ("japanese", "🍣"), ("taiwanese", "🥟"), ("chinese", "🥟"), ("thai", "🍛"), ("vietnamese", "🍜"),
            ("indian", "🍛"), ("pakistani", "🍛"), ("bangladeshi", "🍛"), ("sri lankan", "🍛"), ("nepali", "🥟"), ("italian", "🍝"),
            ("mexican", "🌮"), ("greek", "🥗"), ("french", "🥐"), ("american", "🍔"), ("canadian", "🥞"), ("australian", "🥧"),
            ("middle eastern", "🧆"), ("turkish", "🥙"), ("persian", "🍚"), ("spanish", "🥘"), ("german", "🥨"), ("polish", "🥟"),
            ("malaysian", "🍜"), ("indonesian", "🍚"), ("filipino", "🍚"), ("caribbean", "🍗"), ("brazilian", "🥩"), ("argentinian", "🥩"),
            ("african", "🍲"), ("moroccan", "🍲"), ("egyptian", "🧆"), ("jewish", "🥯"), ("hawaiian", "🍣"),
            ("breakfast", "🍳"), ("baking", "🍰"), ("soups", "🍲"), ("salads", "🥗"), ("vegetarian", "🥦"), ("air fryer", "🍗"),
            ("slow cooker", "🥘"), ("snacks", "🍿"), ("lunches", "🥪"), ("meal prep", "🍱"), ("15-minute", "🍳"), ("family", "🍝")
        ]
        return table.first { g.contains($0.0) }?.1 ?? "🍽️"
    }

    // MARK: reading the file

    fileprivate struct Parsed: @unchecked Sendable {
        var recipes: [BookRecipe] = []
        var groups: [String] = []
        var concepts: [String] = []
        var prot: [Bool] = []
        var phrases: [(String, Int)] = []
        var cuisines: [(String, [Int])] = []
        var meals: [(String, String)] = []
        var dish: [String: String] = [:]
        var stop: [String] = []
    }

    nonisolated private static func parse() -> Parsed? {
        guard let url = Bundle.main.url(forResource: "recipe-book", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let top = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        func d(_ v: Any?) -> Double { (v as? NSNumber)?.doubleValue ?? 0 }
        func i(_ v: Any?) -> Int { (v as? NSNumber)?.intValue ?? 0 }
        func s(_ v: Any?) -> String { (v as? String) ?? "" }
        func a(_ v: Any?) -> [Any] { (v as? [Any]) ?? [] }
        var p = Parsed()
        p.groups = a(top["groups"]).map { s($0) }
        p.concepts = a(top["concepts"]).map { s($0) }
        p.prot = a(top["prot"]).map { i($0) == 1 }
        p.phrases = a(top["phrases"]).map { x in let y = a(x); return (s(y.first), i(y.count > 1 ? y[1] : nil)) }
        p.cuisines = a(top["cuisines"]).map { x in let y = a(x); return (s(y.first), a(y.count > 1 ? y[1] : nil).map { i($0) }) }
        p.meals = a(top["meals"]).map { x in let y = a(x); return (s(y.first), s(y.count > 1 ? y[1] : nil)) }
        p.dish = (top["dish"] as? [String: String]) ?? [:]
        p.stop = a(top["stop"]).map { s($0) }
        for (n, raw) in a(top["r"]).enumerated() {
            let x = a(raw)
            guard x.count >= 18 else { continue }
            let flags = i(x[11])
            var hits: [Int: Double] = [:]
            for h in a(x[13]) { let y = a(h); if y.count == 2 { hits[i(y[0])] = d(y[1]) / 10 } }
            let ings = a(x[15]).map { g -> BookRecipe.Ing in
                let y = a(g)
                return BookRecipe.Ing(name: s(y.first), grams: d(y.count > 1 ? y[1] : nil), kcal: d(y.count > 2 ? y[2] : nil),
                                      p: d(y.count > 3 ? y[3] : nil), c: d(y.count > 4 ? y[4] : nil), f: d(y.count > 5 ? y[5] : nil),
                                      prot: i(y.count > 6 ? y[6] : nil) == 1)
            }
            p.recipes.append(BookRecipe(
                id: n, name: s(x[0]), local: s(x[1]), group: i(x[2]), cuisine: s(x[3]), meal: s(x[4]), portions: max(1, d(x[5])), minutes: i(x[6]),
                kcal: d(x[7]), p: d(x[8]), c: d(x[9]), f: d(x[10]), veg: flags & 1 != 0, vegan: flags & 2 != 0, spicy: flags & 4 != 0,
                cuisineGroups: a(x[12]).map { i($0) }, hits: hits, mains: a(x[14]).map { a($0).map { i($0) } },
                ings: ings, steps: a(x[16]).map { s($0) }, notes: s(x[17])))
        }
        return p
    }

    private func apply(_ p: Parsed) {
        groups = p.groups; concepts = p.concepts; prot = p.prot; phrases = p.phrases
        phraseIndex = Dictionary(p.phrases.map { ($0.0, $0.1) }, uniquingKeysWith: { a, _ in a })
        cuisines = p.cuisines; meals = p.meals; dish = p.dish; stop = Set(p.stop)
        var n: [Int: Int] = [:]
        for r in p.recipes { n[r.group, default: 0] += 1 }
        counts = n
        recipes = p.recipes
    }
}

// MARK: finding a recipe for a request, no AI (the scratchpad's match-lite.js, checked on 55 requests)

/// What a request asked for.
struct RecipeAsk {
    var want: [Int] = []
    var avoid: [Int] = []
    var cuisines: [Int] = []
    var meal: String?
    var maxKcal: Double?
    var maxMin: Double?
    var minP: Double?
    var maxCarb: Double?
    var maxFat: Double?
    var highProtein = false
    var lowCarb = false
    var veg = false
    var vegan = false
    var spicy = false
    var question = false
    var words: [String] = []
}

/// A book recipe scored against a request, with what the phone changes to fit it.
struct RecipeHit {
    let recipe: BookRecipe
    let score: Double
    let max: Double
    var ratio: Double { max > 0 ? score / max : 0 }
    let tie: Double
    let missing: [Int]
    let unmatched: [String]
    /// Asked for one cut, the recipe has a close one (breast for thigh): swapped on the phone.
    let swaps: [Int]
    let cuisineOk: Bool
    let kcal, p, c, f: Double
    /// Short on protein: this much more of its main protein, for the whole dish.
    let boost: (index: Int, extra: Double)?
    var fits = false
}

struct RecipeFind {
    enum Verdict { case book, close, ai }
    let verdict: Verdict
    let top: [RecipeHit]
    let ask: RecipeAsk
}

@MainActor
enum Rx {
    private static var cache: [String: NSRegularExpression] = [:]
    static func re(_ p: String) -> NSRegularExpression? {
        if let r = cache[p] { return r }
        let r = try? NSRegularExpression(pattern: p, options: [.caseInsensitive])
        cache[p] = r
        return r
    }
    static func test(_ p: String, _ s: String) -> Bool {
        guard let r = re(p) else { return false }
        return r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }
    /// The first match and its groups ("" for a group that didn't take part).
    static func first(_ p: String, _ s: String) -> [String]? {
        guard let r = re(p), let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { k in
            let rg = m.range(at: k)
            guard rg.location != NSNotFound, let sr = Range(rg, in: s) else { return "" }
            return String(s[sr])
        }
    }
    static func replace(_ p: String, _ s: String, _ with: String) -> String {
        guard let r = re(p) else { return s }
        return r.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: with)
    }
    /// Every match's first group, each match taken out of the text.
    static func takeOut(_ p: String, _ s: inout String) -> [String] {
        guard let r = re(p) else { return [] }
        let ns = s as NSString
        let ms = r.matches(in: s, range: NSRange(location: 0, length: ns.length))
        var found: [String] = []
        var out = s
        for m in ms.reversed() {
            let g = m.numberOfRanges > 1 && m.range(at: 1).location != NSNotFound ? ns.substring(with: m.range(at: 1)) : ""
            found.insert(g, at: 0)
            if let sr = Range(m.range, in: out) { out.replaceSubrange(sr, with: " ") }
        }
        s = out
        return found
    }
}

extension RecipeBook {
    /// A message that's asking for something to cook, not saying what they ate: "something Korean with chicken for
    /// dinner", "what can I make with mince", "recipe for laksa". "I had a laksa" is a log, and goes on as before.
    func wantsRecipe(_ text: String) -> Bool {
        let t = " " + text.lowercased() + " "
        if Rx.test(#"\b(i had|i've had|ive had|i ate|just had|just ate|i've eaten|for (breakfast|lunch|dinner) i|i'm having|im having|i drank|log|add)\b"#, t) { return false }
        // asking words only: "chicken and rice for dinner" is a log, said without "I had"
        return Rx.test(#"\b(recipes?|cook|cooking|make|making|something|anything|ideas?|what (can|should|could|shall) (i|we)|thinking|fancy|craving|suggest|feel like|in the mood|meal prep)\b"#, t)
    }

    /// With a recipe on screen a message is about that recipe, unless it names another dish from the book in full
    /// ("the chicken parmigiana instead"). 13 Dec: under salt and pepper chicken, "Have no Thai basil, have coriander and
    /// mint. And no corn starch and thinking of using chicken breast" was answered with slow cooker Tuscan chicken: the
    /// word "thinking" read as asking for a recipe, and chicken breast found one. What it means is the AI's to judge.
    func namesAnother(_ text: String, than current: String) -> Bool {
        let flat: (String) -> String = { " " + Rx.replace(#"[^a-z0-9]+"#, $0.lowercased(), " ").trimmingCharacters(in: .whitespaces) + " " }
        let t = flat(text), now = flat(current)
        return recipes.contains { r in
            [r.name, r.local].contains { title in
                let n = flat(title)   // two words or more, so "curry" in passing isn't a dish asked for
                return n.count >= 8 && n.split(separator: " ").count >= 2 && !now.contains(n) && t.contains(n)
            }
        }
    }

    func parse(_ text: String) -> RecipeAsk {
        var q = " " + Rx.replace(#"\s+"#, Rx.replace(#"[?!.,;:()"]"#, text.lowercased().replacingOccurrences(of: "’", with: "'"), " "), " ") + " "
        var p = RecipeAsk()
        // "no X", "without X": what to leave out
        for x in Rx.takeOut(#"\b(?:no|without|not|hate|don't like|dont like|minus|skip the|leave out)\s+(?:the\s+|any\s+)?([a-z' ]+?)(?=\s(?:and|or|with|for|but|please|,)\s|\s*$)"#, &q) {
            let t = x.trimmingCharacters(in: .whitespaces)
            if let c = phraseIndex[t] ?? (t.hasSuffix("s") ? phraseIndex[String(t.dropLast())] : nil) { p.avoid.append(c) }
        }
        if Rx.test(#"^\s*(can|should|is|are|does|do|why|how much|how many|will|am)\b|goes (well )?with|go with|serve with|is it ok|fit my|still fit"#, q) { p.question = true }
        if Rx.test(#"\b(light|lighter|something small)\b"#, q) { p.maxKcal = 450 }
        q = Rx.replace(#"\b(had|ate|after) (a |an |my )?(big |huge |large )?(breakfast|lunch|dinner|brekkie)\b"#, q, " ")
        if let m = Rx.first(#"(?:under|less than|below|max|at most|around|about)\s*(\d{3,4})\s*(?:kcal|cal|calories)?"#, q), let v = Double(m[1]) {
            p.maxKcal = v * (Rx.test("(around|about)", m[0]) ? 1.1 : 1)
        }
        if p.maxKcal == nil, let m = Rx.first(#"(\d{3,4})\s*(?:kcal|cal|calories)\b"#, q), let v = Double(m[1]) { p.maxKcal = v * 1.1 }
        if let m = Rx.first(#"(?:under|in|less than|within)\s*(\d{1,3})\s*(?:min|mins|minutes)"#, q), let v = Double(m[1]) { p.maxMin = v }
        if p.maxMin == nil, Rx.test(#"\b(quick|fast|easy|weeknight|no time)\b"#, q) { p.maxMin = 30 }
        let g = #"(\d{1,3})\s*(?:g|grams?)?\s*\+?\s*(?:of\s+)?"#
        if let m = Rx.first(g + #"(?:more\s+)?protein"#, q) ?? Rx.first(#"protein\s*(?:over|above|of at least|at least|of|:)?\s*(\d{1,3})\s*(?:g|grams?)?\b"#, q),
           let v = Double(m[1]) { p.minP = min(v, 70); p.highProtein = true }
        if let m = Rx.first(#"(?:under|less than|below|max|at most)\s*"# + g + "carbs?", q), let v = Double(m[1]) { p.maxCarb = v }
        if let m = Rx.first(#"(?:under|less than|below|max|at most)\s*"# + g + "fat", q), let v = Double(m[1]) { p.maxFat = v }
        q = Rx.replace(g + #"(?:more\s+)?(protein|carbs?|fat)\b"#, q, " $1 ")
        if Rx.test(#"high[- ]protein|lots of protein|protein[- ]packed|more protein|protein heavy|protein rich|high in protein|bulking|for the gym|after (the )?gym|post[- ]workout"#, q) { p.highProtein = true }
        if Rx.test(#"low[- ]carb|no carbs|keto"#, q) { p.lowCarb = true }
        if Rx.test(#"low[- ]fat|lean\b"#, q) { p.maxFat = p.maxFat ?? 15 }
        if Rx.test(#"\b(vegan|plant[- ]based)\b"#, q) { p.vegan = true; p.veg = true }
        if Rx.test(#"\b(vegetarian|veggie|meat[- ]free|no meat|meatless)\b"#, q) { p.veg = true }
        if Rx.test(#"\b(spicy|hot and|fiery|kick)\b"#, q) { p.spicy = true }
        for (w, meal) in meals where Rx.test("\\b" + NSRegularExpression.escapedPattern(for: w) + "\\b", q) { p.meal = meal; break }
        for (w, gs) in cuisines {
            let pat = "\\b" + NSRegularExpression.escapedPattern(for: w) + "\\b"
            if Rx.test(pat, q) { p.cuisines += gs; q = Rx.replace(pat, q, " ") }
        }
        for (ph, c) in phrases {
            let pat = "\\b" + NSRegularExpression.escapedPattern(for: ph).replacingOccurrences(of: " ", with: "\\s") + "\\b"
            if Rx.test(pat, q) {
                if !p.want.contains(c) && !p.avoid.contains(c) { p.want.append(c) }
                q = Rx.replace(pat, q, " ")
            }
        }
        // "chicken" alongside "chicken breast" says nothing more
        let names = concepts
        p.want = p.want.filter { c in !p.want.contains { o in o != c && o < names.count && c < names.count && names[o].hasPrefix(names[c] + " ") } }
        p.words = q.split(separator: " ").map(String.init).filter { w in w.count > 2 && !stop.contains(w) && Double(w) == nil }
        if Rx.test(#"leftover rice|left over rice|rice left over|day-old rice|cold rice"#, text.lowercased()) { p.words.append("friedrice") }
        return p
    }

    private func boost(_ r: BookRecipe, _ p: RecipeAsk, target: Double) -> (index: Int, extra: Double, kcal: Double, p: Double, c: Double, f: Double)? {
        guard r.p < target else { return nil }
        let pool = r.ings.indices.filter { r.ings[$0].prot && r.ings[$0].p > 0 }
        let words = p.want.flatMap { c in c < concepts.count ? concepts[c].split(separator: " ").map(String.init) : [] }
        let asked = pool.filter { k in words.contains { r.ings[k].name.lowercased().contains($0) } }
        var pick: Int?
        for k in (asked.isEmpty ? pool : asked) where pick == nil || r.ings[k].p > r.ings[pick!].p { pick = k }
        guard let k = pick else { return nil }
        let ing = r.ings[k]
        let need = (target - r.p) * r.portions
        let extra = (ing.grams * need / ing.p / 10).rounded(.up) * 10
        guard extra <= ing.grams else { return nil }   // more than double it: not the same dish any more
        let x = extra / ing.grams, n = r.portions
        return (k, extra, (r.kcal + ing.kcal * x / n).rounded(), r.p + ing.p * x / n, r.c + ing.c * x / n, r.f + ing.f * x / n)
    }

    private func score(_ r: BookRecipe, _ p: RecipeAsk) -> RecipeHit? {
        var kcal = r.kcal, pr = r.p, cb = r.c, ft = r.f
        var b: (index: Int, extra: Double)?
        if p.avoid.contains(where: { (r.hits[$0] ?? 0) >= 1 }) { return nil }
        if p.veg && !r.veg { return nil }
        if p.vegan && !r.vegan { return nil }
        let target = p.minP ?? (p.highProtein ? (p.veg ? 20 : 30) : 0)
        if target > 0 && pr < target - 0.5 {
            guard let up = boost(r, p, target: target) else { return nil }
            b = (up.index, up.extra); kcal = up.kcal; pr = up.p; cb = up.c; ft = up.f
        }
        if let m = p.maxKcal, kcal > m { return nil }
        if let m = p.maxMin, Double(r.minutes) > m * 1.34 { return nil }
        if p.lowCarb && cb > 30 { return nil }
        if let m = p.maxCarb, cb > m { return nil }
        if let m = p.maxFat, ft > m { return nil }
        var s: Double = b == nil ? 0 : -1.5, max: Double = 0
        var missing: [Int] = [], unmatched: [String] = [], swaps: [Int] = []
        if p.highProtein { max += 3; let per100 = kcal > 0 ? pr / kcal * 100 : 0; s += 3 * Swift.min(1, per100 / 9) }
        for c in p.want {
            let w: Double = c < prot.count && prot[c] ? 4 : 2
            max += w
            let h = r.hits[c] ?? 0
            s += w * h
            if h == 0.8 { swaps.append(c) }
            if h < 0.8 { missing.append(c); s -= w * 0.5 }
        }
        var cuisineOk = true
        if !p.cuisines.isEmpty { max += 4; cuisineOk = r.cuisineGroups.contains { p.cuisines.contains($0) }; if cuisineOk { s += 4 } }
        if let meal = p.meal {
            max += 1.5
            if r.meal == meal { s += 1.5 } else if (meal == "dinner" && r.meal == "lunch") || (meal == "lunch" && r.meal == "dinner") { s += 1 }
        }
        let name = (r.name + " " + r.local).lowercased()
        for w in p.words {
            let dw = dish[w]
            if dw == "" { continue }
            let ww: Double = dw == nil ? 2 : 4
            max += ww
            let pat = dw.map { "\\b(" + $0 + ")" } ?? "\\b(" + NSRegularExpression.escapedPattern(for: w.hasSuffix("s") ? String(w.dropLast()) : w) + ")(s|es|ies|ied|y|ing)?\\b"
            if Rx.test(pat, name) { s += ww } else { unmatched.append(w) }
        }
        if p.spicy { max += 1; if r.spicy { s += 1 } }
        if !p.want.isEmpty && r.mains.contains(where: { cs in !cs.contains { p.want.contains($0) } }) { s -= 1 }
        let home = p.cuisines.isEmpty && r.group < groups.count && Rx.test("^(Australian and British|Everyday|American)", groups[r.group])
        let tie = (p.highProtein ? pr / 10 : pr / 60) + (home ? 1.5 : 0)
        return RecipeHit(recipe: r, score: s, max: max, tie: tie, missing: missing, unmatched: unmatched, swaps: swaps, cuisineOk: cuisineOk,
                         kcal: kcal, p: pr, c: cb, f: ft, boost: b)
    }

    /// The best recipes for a request, and whether the book can answer it, nearly can, or it's for the AI.
    func find(_ text: String, left: Double) -> RecipeFind {
        let p = parse(text)
        let something = !p.want.isEmpty || !p.cuisines.isEmpty || !p.words.isEmpty
            || (p.meal != nil && (p.highProtein || p.veg || p.lowCarb || p.maxCarb != nil || p.maxFat != nil))
        guard ready, !p.question, something else { return RecipeFind(verdict: .ai, top: [], ask: p) }
        var hits = recipes.compactMap { score($0, p) }.filter { $0.score > 0 }
        for k in hits.indices { hits[k].fits = hits[k].kcal <= left }
        hits.sort { a, b in
            if a.score != b.score { return a.score > b.score }
            if a.fits != b.fits { return a.fits }
            return a.tie > b.tie
        }
        let top = Array(hits.prefix(4))
        guard let best = top.first, best.cuisineOk else { return RecipeFind(verdict: .ai, top: top, ask: p) }
        if best.ratio >= 0.75 && best.missing.isEmpty && best.unmatched.isEmpty && best.boost == nil { return RecipeFind(verdict: .book, top: top, ask: p) }
        if best.ratio >= 0.5 { return RecipeFind(verdict: .close, top: top, ask: p) }
        return RecipeFind(verdict: .ai, top: top, ask: p)
    }

    func conceptName(_ c: Int) -> String { c < concepts.count ? concepts[c] : "" }
    func isProtein(_ c: Int) -> Bool { c < prot.count && prot[c] }
}

// MARK: a book recipe as the chat's recipe card

extension RecipeBook {
    static func ingredient(_ i: BookRecipe.Ing) -> JSON {
        ["name": i.name, "grams": i.grams, "kcal": i.kcal, "protein_g": i.p, "carbs_g": i.c, "fat_g": i.f]
    }

    /// A food from the tables as a recipe ingredient at these grams (per 100 g numbers times the weight).
    static func ingredient(_ name: String, _ food: FoodTable.Food, grams g: Double) -> JSON {
        ["name": name, "grams": g, "kcal": food.kcal * g / 100, "protein_g": food.p * g / 100, "carbs_g": food.c * g / 100, "fat_g": food.f * g / 100]
    }

    /// The card the chat shows for a book recipe, with what the phone changed to fit the request: the cut asked for in
    /// place of a close one, the vegetables asked for added, more of its protein to reach a target. Each change says so.
    func card(_ hit: RecipeHit) -> (recipe: JSON, changes: [String]) {
        let r = hit.recipe
        var ings = r.ings.map { Self.ingredient($0) }
        var changes: [String] = []
        if let b = hit.boost, b.index < ings.count {
            let i = r.ings[b.index], x = (i.grams + b.extra) / i.grams
            var g = ings[b.index]
            for k in ["grams", "kcal", "protein_g", "carbs_g", "fat_g"] { g[k] = (num(g[k]) ?? 0) * x }
            g["note"] = "+\(Fmt.int(b.extra)) g for the protein"
            ings[b.index] = g
            changes.append("\(Fmt.int(b.extra)) g more \(i.name.split(separator: ",").first.map(String.init)?.lowercased() ?? "of it") for the protein")
        }
        for c in hit.swaps {
            // the close cut is the recipe's biggest protein that shares the asked-for food's first word (thigh → breast)
            let asked = conceptName(c), head = asked.split(separator: " ").first.map(String.init) ?? asked
            var at: Int?
            for k in r.ings.indices where r.ings[k].prot && r.ings[k].name.lowercased().contains(head) && (at == nil || r.ings[k].p > r.ings[at!].p) { at = k }
            guard let k = at, let food = FoodTable.current.find(asked) else { continue }
            var g = Self.ingredient(asked.capitalizedFirst, food, grams: num(ings[k]["grams"]) ?? r.ings[k].grams)
            g["swappedFrom"] = r.ings[k].name
            ings[k] = g
            changes.append("made with your \(asked)")
        }
        for c in hit.missing where !isProtein(c) {
            let name = conceptName(c)
            guard let food = FoodTable.current.find(name) else { continue }
            var g = Self.ingredient(name.capitalizedFirst, food, grams: 100)
            g["added"] = true
            ings.append(g)
            changes.append("your \(name == "capsicum" ? "peppers" : name) added")
        }
        var rc: JSON = ["name": r.name, "portions": r.portions, "ingredients": ings, "steps": r.steps, "notes": r.notes,
                        "book": true, "bookId": r.id, "cuisine": r.cuisine, "minutes": r.minutes]
        if !r.local.isEmpty { rc["local"] = r.local }
        return (rc, changes)
    }

    /// What the chat says over a book card: the dish, what changed, and two others close behind.
    func reply(_ find: RecipeFind, changes: [String]) -> String {
        guard let best = find.top.first?.recipe else { return "" }
        var s = "From the recipe book: **\(best.name)**" + (best.local.isEmpty ? "" : " (\(best.local))") + "."
        if !changes.isEmpty { s += " " + changes.joined(separator: ", ").capitalizedFirst + "." }
        s += " Change anything on the card, or ask."
        let others = find.top.dropFirst().prefix(2).map { "\($0.recipe.name) (\(Fmt.int($0.kcal)) kcal)" }
        if !others.isEmpty { s += "\nAlso close: " + others.joined(separator: ", ") + "." }
        return s
    }
}

// MARK: changing a recipe card by what's typed, no AI

/// "no rice cakes", "swap spring onion for onion", "double the chicken", "add 100 g mozzarella", "for 4 people": read on
/// the phone and done to the recipe at once. Anything it can't read clearly (two ingredients it could mean, a swap that
/// changes how it's cooked, chicken for tofu) goes to the AI as before.
@MainActor
enum RecipeEdit {
    struct Done { let recipe: JSON; let said: String }

    static func apply(_ rc: JSON, _ text: String) -> Done? {
        var t = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        t = Rx.replace(#"[.!?]+$"#, t, "")
        t = Rx.replace(#"^(?:and|ok|okay|can you|could you|please|now|also|actually)\s+"#, t, "")
        t = Rx.replace(#"\s+(?:please|instead|too|thanks|thank you)$"#, t, "")
        t = t.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, t.count < 80 else { return nil }
        var ings = list(rc["ingredients"])
        var steps = rc["steps"] as? [String] ?? []
        var portions = max(1, num(rc["portions"]) ?? 1)

        // for 4 people / serves 4 / make it for 2
        if let m = Rx.first(#"^(?:make it |cook it |scale it )?(?:for|serves?|serving)\s+(\d{1,2})(?:\s+(?:people|portions?|serves|of us))?$"#, t), let n = Double(m[1]), n >= 1 {
            let f = n / portions
            ings = ings.map { g in var x = g; for k in ["grams", "kcal", "protein_g", "carbs_g", "fat_g"] { if let v = num(g[k]) { x[k] = v * f } }; return x }
            portions = n
            return done(rc, ings, steps, portions, "Made it for \(Fmt.int(n)).")
        }
        // swaps: "swap X for Y", "replace X with Y", "use Y instead of X", "Y instead of X"
        var pair: (old: String, new: String)?
        if let m = Rx.first(#"^(?:swap|replace|change|sub|substitute)\s+(?:the\s+|my\s+)?(.+?)\s+(?:for|with|to)\s+(?:some\s+|a\s+)?(.+)$"#, t) { pair = (m[1], m[2]) }
        else if let m = Rx.first(#"^(?:use|with)\s+(?:some\s+|a\s+)?(.+?)\s+instead of\s+(?:the\s+)?(.+)$"#, t) { pair = (m[2], m[1]) }
        else if let m = Rx.first(#"^(.+?)\s+instead of\s+(?:the\s+)?(.+)$"#, t) { pair = (m[2], m[1]) }
        if let pair {
            guard let i = which(pair.old, in: ings) else { return nil }
            let old = str(ings[i]["name"])
            let newName = pair.new.trimmingCharacters(in: .whitespaces)
            // a swap that changes how it's cooked (chicken for tofu) is for the AI, which rewrites the method
            // (meat or fish for something that isn't, or the other way round, counts as that too: chicken for tofu)
            let animal: Set<FoodKind> = [.meat, .poultry, .fish]
            guard FoodKind.swaps(old, newName), animal.contains(FoodKind.of(old)) == animal.contains(FoodKind.of(newName)),
                  let food = FoodTable.current.find(newName) else { return nil }
            let g = num(ings[i]["grams"]) ?? 100
            var x = RecipeBook.ingredient(newName.capitalizedFirst, food, grams: g)
            x["swappedFrom"] = str(ings[i]["swappedFrom"]).isEmpty ? old : str(ings[i]["swappedFrom"])
            ings[i] = x
            steps = steps.map { swapWords($0, from: pair.old, to: newName) }
            return done(rc, ings, steps, portions, "Swapped: \(newName) instead of \(old.lowercased()).")
        }
        // take out: "no X", "without X", "remove X", "leave out X" (several: "no rice cakes or cabbage")
        if let m = Rx.first(#"^(?:no|without|take out|remove|leave out|skip|drop|minus|hold the)\s+(?:the\s+|any\s+)?(.+)$"#, t) {
            let names = m[1].components(separatedBy: CharacterSet(charactersIn: ",")).flatMap { $0.components(separatedBy: " or ") }.flatMap { $0.components(separatedBy: " and ") }
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            var out: [String] = []
            for n in names {
                guard let i = which(n, in: ings) else { return nil }
                ings[i]["removed"] = true
                out.append(str(ings[i]["name"]).lowercased())
            }
            guard !out.isEmpty else { return nil }
            return done(rc, ings, steps, portions, "Taken out: \(out.joined(separator: ", ")). ↺ on the card puts it back.")
        }
        // amounts: "double the X", "more X", "extra X", "half the X", "less X"
        var factor: Double?, what = ""
        if let m = Rx.first(#"^(?:double|twice)\s+(?:the\s+)?(.+)$"#, t) { factor = 2; what = m[1] }
        else if let m = Rx.first(#"^(?:half|halve)\s+(?:the\s+|of the\s+)?(.+)$"#, t) { factor = 0.5; what = m[1] }
        else if let m = Rx.first(#"^less\s+(?:of the\s+|the\s+)?(.+)$"#, t) { factor = 0.5; what = m[1] }
        else if let m = Rx.first(#"^(?:more|extra)\s+(?:of the\s+|the\s+)?(.+)$"#, t) { factor = 1.5; what = m[1] }
        if let f = factor {
            guard let i = which(what, in: ings) else { return nil }
            for k in ["grams", "kcal", "protein_g", "carbs_g", "fat_g"] { if let v = num(ings[i][k]) { ings[i][k] = v * f } }
            ings[i]["resized"] = true
            let n = str(ings[i]["name"]).lowercased()
            return done(rc, ings, steps, portions, f > 1 ? "More \(n): \(Fmt.int(num(ings[i]["grams"]) ?? 0)) g now." : "Less \(n): \(Fmt.int(num(ings[i]["grams"]) ?? 0)) g now.")
        }
        // add: "add 100 g mozzarella", "add some spinach"
        if let m = Rx.first(#"^add\s+(?:(\d{1,4})\s*(?:g|grams?)\s+(?:of\s+)?|some\s+|a little\s+)?(.+)$"#, t) {
            let name = m[2].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, which(name, in: ings) == nil, let food = FoodTable.current.find(name) else { return nil }
            let g = Double(m[1]) ?? 100
            var x = RecipeBook.ingredient(name.capitalizedFirst, food, grams: g)
            x["added"] = true
            ings.append(x)
            return done(rc, ings, steps, portions, "Added \(Fmt.int(g)) g \(name).")
        }
        return nil
    }

    /// The one ingredient a word means: every word of it in the name (plurals aside). Two that could be meant: nil.
    static func which(_ said: String, in ings: [JSON]) -> Int? {
        let want = FoodTable.words(said)
        guard !want.isEmpty else { return nil }
        let hits = ings.indices.filter { i in
            let have = Set(FoodTable.words(str(ings[i]["name"])))
            return want.allSatisfy { have.contains($0) }
        }
        if hits.count == 1 { return hits[0] }
        // "onion" with onion and spring onion: the one that's just onion
        let exact = hits.filter { FoodTable.words(str(ings[$0]["name"]).split(separator: ",").first.map(String.init) ?? "") == want }
        return exact.count == 1 ? exact[0] : nil
    }

    private static func swapWords(_ step: String, from old: String, to new: String) -> String {
        let pat = "\\b" + NSRegularExpression.escapedPattern(for: old) + "(s|es)?\\b"
        return Rx.replace(pat, step, NSRegularExpression.escapedTemplate(for: new))
    }

    private static func done(_ rc: JSON, _ ings: [JSON], _ steps: [String], _ portions: Double, _ said: String) -> Done {
        var x = rc
        x["ingredients"] = ings; x["steps"] = steps; x["portions"] = portions
        return Done(recipe: x, said: said)
    }
}
