import Foundation

/// A country's official food table, per 100 g, for finding a food by its everyday name: Australia's FSANZ AFCD Release 3
/// (then AUSNUT 2023), the UK's CoFID 2021 (McCance and Widdowson's) and the US's USDA SR Legacy. Same matching as
/// tools/ai-test/tables.js (and jobs.js for Australia, which AusFoodsTests checks it against). Rebuilt with tools/native-data.sh.
final class FoodTable {
    struct Food { let name: String; let main: Bool; let kcal, p, c, f: Double }
    private struct Row { let food: Food; let words: Set<String>; let raw: Bool; let kind: [String]; let lead: [String] }

    static let au = FoodTable(foods: "aus-foods", aliases: "aus-aliases", main: "AFCD3", src: "afcd")
    static let uk = FoodTable(foods: "uk-foods", aliases: "uk-aliases", main: "CoFID2021", src: "cofid")
    static let us = FoodTable(foods: "us-foods", aliases: "us-aliases", main: "SRLegacy", src: "usda")
    /// Dishes as eaten (USDA FNDDS 2021-2023, public domain: "Pad Thai with chicken", "Cheesecake, chocolate"), for any
    /// country when its own table has no such dish, before the part is left as the AI's guess.
    static let dishes = FoodTable(foods: "dishes-foods", aliases: "dishes-aliases", main: "FNDDS2021", src: "fndds", strict: true)
    /// Other countries' official tables (Germany, France, Norway, Denmark, Sweden, Switzerland; open licences, credited in Food data
    /// sources), last before a part is left as the AI's guess: moussaka, quiche Lorraine, kebab meat, rösti.
    static let world = FoodTable(foods: "world-foods", aliases: "world-aliases", main: "", src: "world", strict: true)
    /// Taiwan's and Japan's official tables, for the dishes and foods the Western ones don't have (28 Nov: a youtiao was
    /// counted as toast, then a glazed doughnut; Taiwan measured it at 548 kcal a 100 g). Only their prepared foods,
    /// snacks, drinks, soy foods, noodles, rice products and sauces, under English names (tools/food-data/build-asia-db.js),
    /// right after the country's own table. Credited in Food data sources as their licences ask.
    static let taiwan = FoodTable(foods: "tw-foods", aliases: "tw-aliases", main: "", src: "tfda", strict: true, named: true)
    static let japan = FoodTable(foods: "jp-foods", aliases: "jp-aliases", main: "", src: "mext", strict: true, named: true)
    /// Our own dishes (28 Nov): 155 everyday dishes no usable table has (curries, pho, nasi lemak, jollof, bibimbap,
    /// jianbing…), each worked out from a typical recipe over the tables above (tools/food-data/recipes, dish-calc.js).
    /// Before the US dish table, whose Asian dishes are American versions (its bibimbap is 76 kcal a 100 g).
    static let built = FoodTable(foods: "built-foods", aliases: "built-aliases", main: "", src: "built", strict: true, named: true)
    /// World ingredients no table had (28 Nov): gochujang, candlenut, kecap manis, egusi… One published measured value each
    /// (USDA FoodData Central, studies, product labels) or, for mixed ones like za'atar, worked out from a recipe.
    static let ingredients = FoodTable(foods: "ing-foods", aliases: "ing-aliases", main: "", src: "ing", strict: true, named: true)

    /// The table for where they live (the Settings country).
    static var current: FoodTable { testing ?? table(for: Region.current) }
    /// Tests pin a country here so they don't depend on the simulator's time zone (Australia unless a test says otherwise).
    static var testing: FoodTable? = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil ? nil : .au
    static func table(for region: Region) -> FoodTable {
        switch region { case .au: return au; case .uk: return uk; case .us: return us }
    }

    /// What a checked part's `src` says for this table.
    let src: String
    /// A fallback table (the US dishes, the world tables): its entries mustn't add a word that makes them another food.
    private let strict: Bool
    /// The four tables added 28 Nov: an entry is only that food when every word of its own food name was said ("Pork bun"
    /// isn't "Pork, loin, grilled" just because it has pork in it; "Youtiao" needs only youtiao). Their other names still work.
    private let named: Bool
    private func unsaid(_ r: Row, _ said: Set<String>) -> Bool { named && !Set(r.kind).isSubset(of: said) }
    /// Words that turn an entry into a different food when the name didn't say them: "Pork dumplings, steamed" found
    /// Palatine pork liver dumplings, "Spätzle, cheese" spätzle flour, "Goulash, beef" the raw goulash meat.
    private static let changers: Set<String> = ["liver", "flour", "powder", "mix", "dough", "concentrate", "seasoning", "stock", "raw", "uncooked", "dry", "dried", "substitute", "imitation", "diet"]
    /// Another food in the entry's own name ("Potato dumpling w/ pork" for pork dumplings, "Goulash soup" for goulash).
    private static let otherFoods: Set<String> = ["potato", "soup", "sauce", "salad", "bread", "rice", "pasta", "noodle", "cake", "pie", "pastry",
                                                  "sandwich", "pizza", "juice", "drink", "dressing", "dip", "spread", "filling", "baby",
                                                  // a mixed drink made with it ("Champagne" found "Champagne punch", 105 kcal
                                                  // made 180: a shared chat, 5 Dec)
                                                  "punch", "cocktail", "spritzer", "sangria", "cooler"]
    /// Only the dish's own name counts for that, before "with" or "in" ("Swedish meatballs with cream or white sauce" is
    /// still meatballs).
    private func strayed(_ r: Row, from said: Set<String>) -> Bool {
        let dish = (r.food.name.split(separator: ",").first.map(String.init) ?? "")
            .components(separatedBy: CharacterSet(charactersIn: "(")).first ?? ""
        let own = dish.replacingOccurrences(of: #"\s(with|w/|in)\s.*"#, with: "", options: [.regularExpression, .caseInsensitive])
        return !r.words.subtracting(said).isDisjoint(with: Self.changers) || !Set(Self.words(own)).subtracting(said).isDisjoint(with: Self.otherFoods)
    }
    private let rows: [Row]
    private let aliases: [String: Food]

    private init(foods: String, aliases file: String, main: String, src: String, strict: Bool = false, named: Bool = false) {
        self.src = src
        self.strict = strict
        self.named = named
        rows = ((Self.load(foods) as? [JSON]) ?? []).map { r in
            let name = str(r["name"]), parts = name.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            let food = Food(name: name.trimmingCharacters(in: .whitespaces), main: str(r["source"]) == main, kcal: num(r["kcal"]) ?? 0, p: num(r["p"]) ?? 0, c: num(r["c"]) ?? 0, f: num(r["f"]) ?? 0)
            let raw = name.range(of: #"\braw\b|uncooked"#, options: [.regularExpression, .caseInsensitive]) != nil
            return Row(food: food, words: Set(Self.words(name)), raw: raw, kind: Self.words(parts[0]), lead: Self.words(parts.prefix(2).joined(separator: " ")))
        }
        var named: [String: Food] = [:]
        for pair in (Self.load(file) as? [[String]]) ?? [] where pair.count == 2 {
            guard let row = rows.first(where: { $0.food.name == pair[1].trimmingCharacters(in: .whitespaces) }) else { continue }
            for n in pair[0].split(separator: "|") { named[Self.words(String(n)).joined(separator: " ")] = row.food }
        }
        self.aliases = named
    }

    private static let filler: Set<String> = ["fresh", "chopped", "sliced", "diced", "large", "small", "medium", "finely", "peeled", "boneless", "skinless", "lean", "of", "and", "for", "to", "taste", "grated", "minced", "crushed", "dried", "ground", "whole", "extra", "virgin", "cubed", "thinly", "roughly", "optional", "brushed", "washed"]

    static func words(_ s: String) -> [String] {
        let plain = String(s.lowercased().map { $0.isASCII && $0.isLetter ? $0 : " " })
        return plain.split(separator: " ").map(String.init).filter { !filler.contains($0) }.map { w in
            if w.hasSuffix("oes") { return String(w.dropLast(3)) + "o" }
            if w.hasSuffix("ies") { return String(w.dropLast(3)) + "y" }
            return w.hasSuffix("s") ? String(w.dropLast()) : w
        }
    }

    private static func load(_ name: String) -> Any? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"), let d = try? Data(contentsOf: url) else { return nil }
        return try? JSONSerialization.jsonObject(with: d)
    }

    /// The food an ingredient's name means: its everyday name first, otherwise the food's own kind must match
    /// ("vegetable oil" never finds puff pastry made with it). Raw unless the name says cooked, the table's own measured data first.
    func find(_ name: String) -> Food? {
        let first = name.split(whereSeparator: { $0 == "," || $0 == "(" }).first.map(String.init) ?? ""
        // "Cooked lamb leg" is lamb leg: an entry needn't have the word, but must be a cooked one (see foodWords)
        let firstWords: [String] = Self.words(first), want: [String] = Self.foodWords(firstWords)
        let ledCooked: Bool = firstWords.count != want.count
        guard let head = want.last else { return nil }
        let cooked = name.range(of: "cooked|boil|grill|roast|fried|fry|bake|steam|brais|stew|simmer|poach|casserol", options: [.regularExpression, .caseInsensitive]) != nil
        let plainNamed: Food? = ledCooked ? aliases[want.joined(separator: " ")].flatMap { (f: Food) -> Food? in Self.cookedEntry(f.name) ? f : nil } : nil
        // "potato, boiled" isn't the raw potato its everyday name means, and dried noodles aren't boiled ones
        let dry = name.range(of: #"\b(dry|dried|uncooked)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
        if let named = aliases[firstWords.joined(separator: " ")] ?? plainNamed, !(cooked && named.name.range(of: #"\braw\b|uncooked"#, options: [.regularExpression, .caseInsensitive]) != nil),
           !(dry && named.name.range(of: #"\b(boiled|cooked|drained)\b"#, options: [.regularExpression, .caseInsensitive]) != nil) { return named }
        let said = Set(Self.words(name))
        let hits = Self.narrow(name, rows.filter { r in
            want.allSatisfy { r.words.contains($0) } && (r.kind.contains(head) || r.kind.contains(want[0]) || want.allSatisfy { r.lead.contains($0) })
                && !(strict && strayed(r, from: said)) && !unsaid(r, said) && (!ledCooked || Self.cookedEntry(r.food.name))
        }, want: want)
        var best: (rank: Int, food: Food)?
        for r in hits {
            let rank = (r.raw == !cooked ? 0 : 100) + (r.food.main ? 0 : 20) + r.words.count * 2
            if rank < (best?.rank ?? .max) { best = (rank, r.food) }
        }
        return best?.food
    }

    /// Raw meat and fish for the assistant to work a batch from, each the exact entry in that country's table ("chicken
    /// breast" is a cooked entry in the UK and US ones). Left to its own memory, 135 g of the same 654 g raw batch came
    /// out anywhere from 173 to 201 kcal (16 Dec).
    static let rawMeats: [Region: [(name: String, entry: String)]] = [
        .au: [("chicken breast", "Chicken, breast, lean flesh, raw"), ("chicken thigh", "Chicken, thigh, lean flesh, raw"),
              ("chicken mince", "Chicken, mince, raw"), ("turkey breast", "Turkey, breast, lean flesh, raw"),
              ("turkey mince", "Turkey, mince, raw"), ("lean beef mince", "Beef, mince, lower fat, raw"),
              ("regular beef mince", "Beef, mince, regular fat, raw"), ("beef rump steak, lean", "Beef, rump steak, lean, raw"),
              ("pork mince", "Pork, mince, untrimmed, raw"), ("pork loin steak, lean", "Pork, medallion or loin steak, lean, raw"),
              ("lamb mince", "Lamb, mince, raw"), ("salmon", "Salmon, Atlantic, fillet, raw"), ("prawns, peeled", "Prawn, flesh, raw (green)")],
        .uk: [("chicken breast", "Chicken, light meat, raw"), ("chicken thigh", "Chicken, dark meat, raw"),
              ("turkey breast", "Turkey, light meat, raw"), ("lean beef mince", "Beef, mince, raw, extra lean"),
              ("regular beef mince", "Beef, mince, raw"), ("beef rump steak, lean", "Beef, rump steak, raw, lean"),
              ("pork mince", "Pork, mince, raw"), ("pork loin steak, lean", "Pork, loin steaks, raw, lean"),
              ("lamb mince", "Lamb, mince, raw"), ("salmon", "Salmon, farmed, flesh only, raw"),
              ("cod", "Cod, flesh only, raw"), ("prawns, peeled", "Prawns, king, raw")],
        .us: [("chicken breast", "Chicken, broiler or fryers, breast, skinless, boneless, meat only, raw"),
              ("chicken thigh", "Chicken, broilers or fryers, dark meat, thigh, meat only, raw"), ("ground chicken", "Chicken, ground, raw"),
              ("turkey breast", "Turkey, whole, breast, meat only, raw"), ("ground turkey", "Turkey, Ground, raw"),
              ("ground beef 93% lean", "Beef, ground, 93% lean meat / 7% fat, raw"), ("ground beef 80% lean", "Beef, ground, 80% lean meat / 20% fat, raw"),
              ("ground pork", "Pork, fresh, ground, raw"), ("pork tenderloin", "Pork, fresh, loin, tenderloin, separable lean only, raw"),
              ("ground lamb", "Lamb, ground, raw"), ("salmon", "Fish, salmon, Atlantic, farmed, raw"),
              ("cod", "Fish, cod, Atlantic, raw"), ("shrimp, peeled", "Crustaceans, shrimp, raw")],
    ]

    /// Those as one line for the assistant; an entry the table doesn't have is left out.
    static func rawMeatLine(_ region: Region = Region.current) -> String {
        let items: [String] = rawMeatFoods(region).map { (m: (name: String, food: Food)) -> String in
            "\(m.name) \(Fmt.int(m.food.kcal)) kcal P\(Fmt.one(m.food.p)) F\(Fmt.one(m.food.f))"
        }
        return items.joined(separator: "; ")
    }

    static func rawMeatFoods(_ region: Region) -> [(name: String, food: Food)] {
        let want: [(name: String, entry: String)] = rawMeats[region] ?? []
        let names: Set<String> = Set(want.map { $0.entry })
        var found: [String: Food] = [:]
        for r in table(for: region).rows where names.contains(r.food.name) && found[r.food.name] == nil { found[r.food.name] = r.food }
        return want.compactMap { (m: (name: String, entry: String)) -> (name: String, food: Food)? in
            found[m.entry].map { (name: m.name, food: $0) }
        }
    }

    /// The tags the AI puts on a part, and the words in a table name that agree or disagree with each.
    static let tagWords: [String: (yes: [String], no: [String])] = {
        let cookedWords = ["cooked", "baked", "grilled", "fried", "roasted", "roast", "boiled", "steamed", "casseroled", "bbq", "microwaved"]
        return [
            // bought only rules out homemade: most bought food isn't called "commercial" in the tables
            "homemade": (["homemade"], ["commercial", "purchased"]), "bought": ([], ["homemade"]),
            "natural": (["natural"], ["processed"]), "processed": (["processed"], ["natural"]),
            "raw": (["raw", "uncooked"], cookedWords), "cooked": (cookedWords, ["raw", "uncooked"]),
            "skin on": (["skin"], []), "skin off": ([], ["skin"]),
            // cooked another way isn't fried: baked tofu cubes went to fried tofu, grilled tenders to breaded ones (weighed plates, 17 Nov)
            "fried": (["fried"], []), "baked": (["baked", "roasted", "roast"], ["fried", "battered", "breaded"]),
            "grilled": (["grilled", "bbq"], ["fried", "battered", "breaded"]),
            "boiled": (["boiled"], ["fried"]), "steamed": (["steamed"], ["fried"]),
            "plain": (["plain", "unfilled"], ["filled", "filling"]), "filled": (["filled", "filling"], ["unfilled"]),
            "coated": (["coated", "crumbed", "breadcrumb", "battered"], []), "reduced fat": (["reduced", "light", "lite"], []),
        ]
    }()
    /// Words that make a row a special version of its food: chosen only when the name or a tag asks for it.
    private static let special: Set<String> = ["processed", "reduced", "light", "lite", "flavoured", "coated", "crumbed", "breadcrumb", "battered", "breaded",
                                               "canned", "smoked", "marinated", "frozen", "vitamin", "free", "skin", "homemade",
                                               // a part of the animal, or a takeaway version ("Chicken, shredded, cooked" found chicken feet;
                                               // grilled chicken pieces the coated fast-food ones)
                                               "feet", "liver", "giblet", "neck", "gizzard", "kidney", "tongue", "offal", "tripe", "fast", "outlet", "takeaway"]
    /// Words for a piece of a food, not which food: "Chicken pieces" is chicken.
    private static let pieceWords: Set<String> = ["piece", "chunk", "strip", "bite", "cube", "slice", "portion"]

    /// The food for a part the AI tagged (bought, natural, cooked, skin on, filled…): the everyday entry find gives, unless a
    /// relative of it fits the name and tags clearly better (a "skin on" chicken is a with-skin entry, a bakery's cheese the
    /// natural one, a "matcha cream cake" a cream-filled sponge). Untagged, it's find, unchanged.
    /// Whether this food is our own pairing for the whole name (aus-aliases): chosen by hand, so the checks that catch the
    /// matcher's guesses don't turn it down (7 Dec: "Bagel, sesame" lost the plain bagel to the flavour check, "Burger bun"
    /// went to a veggie burger on a bun, "Dried spaghetti" to spaghetti squash).
    func listed(_ name: String, as food: Food) -> Bool {
        aliases[Self.words(name).joined(separator: " ")]?.name == food.name
    }

    func best(_ name: String, tags given: [String]) -> Food? {
        // an everyday name for the whole thing ("Beef, rare" is pho's lean slices, not the plain beef find gives: mince),
        // and a "rare" one even when the name says it's cooked in the broth
        let first = name.split(whereSeparator: { $0 == "," || $0 == "(" }).first.map(String.init) ?? ""
        let rare = name.range(of: #"\brare\b"#, options: [.regularExpression, .caseInsensitive]) != nil
        // only when there's more than the first part: a plain "Cheese" goes through find and its tags as before (processed is processed)
        let whole = Self.words(name).joined(separator: " "), lead = Self.words(first).joined(separator: " ")
        if let named = (whole != lead ? aliases[whole] : nil) ?? (rare && whole != lead ? aliases[lead] : nil) { return named }
        // and the everyday name without how it was cooked ("Lamb, kebab meat, grilled" is the kebab meat), unless that
        // name means it raw (cooked rice isn't "rice", the raw grain)
        let cookingSaid: Set<String> = ["cooked", "baked", "grilled", "fried", "roasted", "roast", "boiled", "steamed", "bbq", "microwaved"]
        let bare: String = Self.words(name).filter { !cookingSaid.contains($0) }.joined(separator: " ")
        let cookedName: Bool = name.range(of: "cooked|boil|grill|roast|fried|fry|bake|steam|brais|stew|simmer|poach|casserol", options: [.regularExpression, .caseInsensitive]) != nil
            || given.contains { ["cooked", "baked", "fried", "grilled", "boiled", "steamed"].contains($0) }
        if bare != whole, bare != lead, let named = aliases[bare],
           !(cookedName && named.name.range(of: #"\braw\b|uncooked"#, options: [.regularExpression, .caseInsensitive]) != nil) { return named }
        let base = find(name)
        // the everyday name's own entry is the one meant ("Hot chips" are the takeaway shop's, not some other chips)
        let curated: Bool = base != nil && aliases[lead]?.name == base?.name
        // an entry that's another food made with it isn't it: "Black beans" found "Sauce, black bean, commercial"
        let saidWords = Set(Self.words(name))
        // (only the entry's own dish, before "with" or "in": "Swedish meatballs with cream or white sauce" is meatballs)
        let otherFood: Bool = !curated && (base.map { b -> Bool in
            let dish = (b.name.split(separator: ",").first.map(String.init) ?? "").components(separatedBy: CharacterSet(charactersIn: "(")).first ?? ""
            let own = dish.replacingOccurrences(of: #"\s(with|w/|in)\s.*"#, with: "", options: [.regularExpression, .caseInsensitive])
            return !Set(Self.words(own)).subtracting(saidWords).isDisjoint(with: Self.otherFoods)
        } ?? false)
        // how it's cooked says nothing about which cheese or cake it is (a "cooked" melted cheese found fried mozzarella)
        let cooking: Set<String> = ["raw", "cooked", "fried", "baked", "grilled", "boiled", "steamed"]
        let plain = [FoodKind.dairy, .sweet].contains(FoodKind.of(name))
        let tags = given.filter { Self.tagWords[$0] != nil && !(plain && cooking.contains($0)) }
        // an entry from any table that's another form or flavour of the food isn't it (see changesFood)
        // Not for a bare name that's one of our own (7 Dec: "Crumpet" is the toasted one, the way they're sold), unless
        // it's the raw food for a cooked part ("Rice" is the raw grain)
        let changedBase: Bool = base.map { b -> Bool in
            let rawEntry: Bool = b.name.range(of: #"\braw\b|uncooked"#, options: [.regularExpression, .caseInsensitive]) != nil
            if curated && whole == lead && !(cookedName && rawEntry) { return false }
            return Self.changesFood(b.name, said: name, tags: given)
        } ?? false
        // the words after the food's own name that say which one it is ("almond" in "Croissant, almond", "rye" in "Bread,
        // rye"), not how it's cooked or what it's in: find goes by the first part alone ("Croissant, plain" for an
        // almond one, "Muffin, cake-style, berry" for a banana one)
        let described = Set(Self.tagWords.values.flatMap { $0.yes + $0.no })
        let saidPlain: String = Self.plainName(name)
        let which: Set<String> = Self.saidWords(saidPlain).subtracting(Self.saidWords(first)).subtracting(described)
            .subtracting(Self.pieceWords).subtracting(["on", "off", "with", "and", "or", "in", "style", "type", "dough", "raw", "uncooked"])
        let exact: Set<String> = Set(Self.words(saidPlain))
        let baseRow = base.flatMap { b in rows.first { $0.food.name == b.name } }
        let gap: Bool = baseRow.map { !which.isSubset(of: $0.words) } ?? false
        guard !tags.isEmpty || changedBase || gap else { return otherFood ? nil : base }
        let want = Self.words(first), all = Set(Self.words(name)), main = Set(want)
        guard !want.isEmpty else { return changedBase ? nil : base }
        // a coating said is any coating: a "crumbed" schnitzel is the "breadcrumb coating" one
        // (said in the name itself, not a note in brackets)
        let outside: [String] = Self.words(name.replacingOccurrences(of: #"\([^)]*\)?"#, with: " ", options: .regularExpression))
        let coatSaid: Bool = outside.contains { Self.coatWords.contains($0) || $0 == "schnitzel" }
        let asked = all.union(tags.flatMap { Self.tagWords[$0]!.yes }).union(coatSaid ? Self.coatWords : [])
        // relatives: the base's own kind (cheddar's other cheeses), or with no base, a kind the name names
        let kinds = Set(baseRow?.kind ?? want)
        /// How many tags a row agrees with, less the ones it goes against.
        func fit(_ r: Row) -> Int {
            tags.reduce(0) { n, t in let w = Self.tagWords[t]!; return n + (w.yes.contains(where: r.words.contains) ? 1 : 0) - (w.no.contains(where: r.words.contains) ? 1 : 0) }
        }
        // and the same as narrow: a variety only when it's said, and an added-fat entry only when oil or fat is (21 Nov:
        // "Tomato, simmered", tagged cooked, went past narrow's raw tomato to "Tomato, cooked, added fat")
        let fatSaid = name.range(of: #"\b(oil|fat|butter|ghee|lard|fried|fry)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
        func addedFat(_ r: Row) -> Bool { let s = r.food.name.lowercased(); return s.contains("added fat") && !s.contains("no added fat") }
        func specialVersion(_ r: Row) -> Bool {
            r.words.contains { Self.special.contains($0) && !asked.contains($0) } || Self.strayVariety(r.food.name, name) || (!fatSaid && addedFat(r))
        }
        func unasked(_ r: Row) -> Bool { specialVersion(r) || Self.fatOnly(r.food.name, name) || Self.changesFood(r.food.name, said: name, tags: given) }
        func score(_ r: Row) -> Double {
            // the food's own words count most; a descriptor ("skin" in "skin on") a little, and a row that's about it
            // ("Chicken, skin") isn't the food
            var s = 3 * Double(r.words.intersection(main).count) + Double(r.words.intersection(all.subtracting(main)).count)
            // (a word saying which one it is is the food: "Bread, rye, dark" for "Bread, rye")
            if r.lead.contains(where: { all.contains($0) && !main.contains($0) && !which.contains($0) }) { s -= 5 }
            for t in tags { let w = Self.tagWords[t]!; if w.yes.contains(where: r.words.contains) { s += 4 }; if w.no.contains(where: r.words.contains) { s -= 6 } }
            s -= 3 * Double(r.words.filter { Self.special.contains($0) && !asked.contains($0) }.count)
            s -= 0.5 * Double(r.words.subtracting(all).subtracting(asked).count)
            return s + (r.food.main ? 1 : 0) + (r.food.name == base?.name ? 2 : 0)
        }
        // the name's food itself, before what it's with or in: "Braised meat with grain and tomato" found tomato paste,
        // "Quinoa patty" a deep-fried fish patty, "Frittata-style vegetable slice" mixed vegetables
        let head = Set(Self.words(first.replacingOccurrences(of: #"\s(with|in|on|for|and)\s.*$"#, with: "", options: [.regularExpression, .caseInsensitive])))
        let pool = rows.filter { !Set($0.kind).isDisjoint(with: kinds) && (baseRow != nil || $0.words.intersection(all).count >= min(2, want.count))
            && (baseRow != nil || Set($0.kind).isSubset(of: head))
            && !(strict && strayed($0, from: asked)) && !unsaid($0, all) }
        guard let baseRow else { return pool.filter { !unasked($0) }.max(by: { score($0) < score($1) })?.food }
        // a relative only when it's still the food they named (the pho's rice noodles went to egg noodles for matching
        // "plain" too: 166 kcal and 7.5 g protein a 100 g, not 119 and 2.5), fits more of the tags and isn't a special
        // version nobody asked for. How it's cooked isn't the food: "cooked chicken" can be a baked one
        // every word of theirs the entry has ("Rice, white, cooked" went to brown rice, matching only "rice")
        var named = all.intersection(baseRow.words).subtracting(described)
        // the entry found is a version nobody asked for (coated fast-food chicken for "Chicken pieces, grilled"): its
        // plain relatives instead, by the food alone. An everyday name's own entry is never one. Another form or flavour
        // of it is wrong too, but its relatives stay the found one's ("Rump steak" tagged grilled keeps the grilled rump)
        let versionWrong: Bool = (!curated && specialVersion(baseRow)) || otherFood
        let wrongVersion: Bool = versionWrong || changedBase
        if wrongVersion { named.subtract(Self.pieceWords) }
        let others = versionWrong ? rows.filter { !Set($0.kind).subtracting(Self.pieceWords).isDisjoint(with: Set(want).subtracting(Self.pieceWords)) && !(strict && strayed($0, from: asked)) && !unsaid($0, all) } : pool
        /// How many of the words saying which one it is the row has, theirs counting double over a kind of it (almond
        /// over nut), and only in a row that's still the food they named, the same kind as the one found and not cooked
        /// another way than they said ("Rice paper roll, chicken" isn't fried rice; "Potato, salted, roasted" isn't
        /// salted crisps or a deep-fried scallop).
        let cookWords: Set<String> = Self.wordSet(["fried", "baked", "roasted", "grilled", "boiled", "steamed", "toasted", "poached", "stewed",
                                                   "braised", "casseroled", "microwaved"])
        let saidCook: Set<String> = all.intersection(cookWords)
        func cover(_ r: Row) -> Int {
            guard want.allSatisfy({ r.words.contains($0) }), r.kind == baseRow.kind else { return 0 }
            let rowCook: Set<String> = r.words.intersection(cookWords)
            if !saidCook.isEmpty && !rowCook.isEmpty && rowCook.isDisjoint(with: saidCook) { return 0 }
            let own: Set<String> = Self.ownWords(r.food.name)
            return which.reduce(0) { n, w in n + (own.contains(w) ? (exact.contains(w) ? 2 : 1) : 0) }
        }
        let fitted = others.filter { !unasked($0) && named.isSubset(of: $0.words) }.max { (a: Row, b: Row) -> Bool in
            let x: (Int, Int, Double) = (cover(a), fit(a), score(a)), y: (Int, Int, Double) = (cover(b), fit(b), score(b))
            return x < y
        }
        // a coated version nobody asked for, with no plain relative, isn't it either: grilled tenders found only breaded
        // ones, and the next table or the AI's own numbers do better than batter
        let coat: Set<String> = ["breaded", "battered", "crumbed", "coated", "breadcrumb"]
        let coatedUnasked = !baseRow.words.filter { coat.contains($0) && !asked.contains($0) }.isEmpty
        // untagged and the found entry is still the food, only a relative that says more of which one it is will do
        // (a better tag fit with no tags is just another word in common: salted crisps for a salted roast potato)
        let gapOnly: Bool = tags.isEmpty && !changedBase && !otherFood
        let better: Bool = fitted.map { f -> Bool in
            gapOnly ? cover(f) > cover(baseRow) : (wrongVersion || fit(f) > fit(baseRow) || cover(f) > cover(baseRow))
        } ?? false
        guard let fitted, better else {
            return otherFood || coatedUnasked || changedBase ? nil : base
        }
        return fitted.food
    }

    /// For the card's Change: the entry a part was matched to first, then the closest others of the same kind by name
    /// and tags (a cream sponge, a cream-filled cake, homemade tiramisu…).
    func alternatives(_ name: String, tags: [String], matched: String, limit: Int = 4) -> [Food] {
        let first = name.split(whereSeparator: { $0 == "," || $0 == "(" }).first.map(String.init) ?? ""
        let want = Self.words(first), all = Set(Self.words(name)), main = Set(want)
        let asked = all.union(tags.compactMap { Self.tagWords[$0]?.yes }.flatMap { $0 })
        let chosen = rows.first { $0.food.name == matched }
        let kinds = Set((chosen?.kind ?? []) + want)   // a "tiramisu cream cake" offers tiramisu as well as cakes
        func score(_ r: Row) -> Double {
            var s = 3 * Double(r.words.intersection(main).count) + Double(r.words.intersection(all).count)
            s -= 2 * Double(r.words.filter { Self.special.contains($0) && !asked.contains($0) }.count)
            return s - 0.3 * Double(r.words.subtracting(all).subtracting(asked).count) + (r.food.main ? 0.5 : 0)
        }
        let others = rows.filter { !Set($0.kind).isDisjoint(with: kinds) && $0.food.name != matched && !$0.words.isDisjoint(with: all) }
            .sorted { score($0) > score($1) }.map(\.food)
        var seen = Set<String>()
        return Array(((chosen.map { [$0.food] } ?? []) + others).filter { seen.insert($0.name).inserted }.prefix(limit))
    }

    /// How it's cooked counts ("pan fried, no oil" is the no-added-fat fried potato, not boiled), and a variety only when
    /// they named it (the table lists potatoes as coliban, desiree, sebago…; a plain potato is the plain one). Each step
    /// only when something's left. Same as narrow in tools/ai-test/jobs.js.
    private static func narrow(_ name: String, _ hits: [Row], want: [String]) -> [Row] {
        var n = name.lowercased()
        for (said, row) in [("fry", "fried"), ("boil", "boiled"), ("bake", "baked"), ("grill", "grilled"), ("steam", "steamed")] {
            n = n.replacingOccurrences(of: "\\b\(said)(ing)?\\b", with: row, options: .regularExpression)   // "will pan fry" is fried
        }
        // cooked in water or stock is boiled (poached stays poached: there's a poached egg) (21 Nov: "Onion, cooked in chicken water" found a fried onion)
        n = n.replacingOccurrences(of: #"\b(simmer(ed|ing)?|(cooked|softened|sweated) in (\w+ )?(water|stock|broth))\b"#,
                                   with: "boiled", options: .regularExpression)
        var h = hits.filter { !fatOnly($0.food.name, n) }
        func keep(_ test: (String) -> Bool) { let k = h.filter { test($0.food.name.lowercased()) }; if !k.isEmpty { h = k } }
        func has(_ s: String, _ p: String) -> Bool { s.range(of: p, options: .regularExpression) != nil }
        keep { words(String($0.split(separator: ",").first ?? "")) == want }   // a potato is a potato, not a sweet potato
        for m in ["boiled", "fried", "baked", "roast", "grilled", "steamed", "microwaved"] where n.contains(m) { keep { $0.contains(m) } }
        if has(n, #"\b(no|without)\s+(added\s+)?(oil|fat|butter)\b"#) { keep { $0.contains("no added fat") } }
        else if has(n, #"\b(with|in)\s+(\w+\s+)?(oil|fat|butter)\b"#) { keep { $0.contains("added fat") && !$0.contains("no added fat") } }
        // boiled, steamed or simmered isn't the added-fat version (a simmered tomato found "Tomato, cooked, added fat")
        else if has(n, #"\b(boiled|steamed)\b"#) { keep { !$0.contains("added fat") || $0.contains("no added fat") } }
        // said fresh, or boiled and not said canned, it isn't the canned one (a simmered fresh tomato found canned tomatoes)
        if has(n, #"\bfresh\b"#) || (has(n, #"\b(boiled|steamed)\b"#) && !has(n, #"\b(canned|tinned)\b"#)) { keep { !$0.contains("canned") } }
        keep { !strayVariety($0, n) }
        return h
    }

    /// An animal's trimmed-off fat, its skin or its crackling isn't the meat, unless they said so (10 Dec: "Cooked lamb
    /// leg" was counted as "Lamb, fat, average, cooked": 704 kcal for 124 g). Same as fatOnly in tools/ai-test/jobs.js.
    static func fatOnly(_ entry: String, _ name: String) -> Bool {
        let e: String = entry.lowercased()
        guard e.range(of: #"\bseparable fat\b|^[a-z]+, fat(,| only)|, fat only\b|\bcrackling\b|^[a-z]+, skin,|\bskin only\b|\bskin (&|and) fat\b"#, options: .regularExpression) != nil else { return false }
        return name.lowercased().range(of: #"\b(fat|crackling|skin|rind|lard|dripping|suet)\b"#, options: .regularExpression) == nil
    }
    /// A name's words without "cooked" (or "slow cooked"): that says how it is, not which food, and the tables say
    /// roasted, grilled or boiled where people say cooked. All of them when there's nothing else.
    static func foodWords(_ w: [String]) -> [String] {
        var k: [String] = []
        for (i, x) in w.enumerated() where x != "cooked" && !(x == "slow" && i + 1 < w.count && w[i + 1] == "cooked") { k.append(x) }
        return k.isEmpty ? w : k
    }
    /// Whether an entry is the food cooked: for a name that led with "cooked", not the dry pasta, smoked salmon or canned tuna.
    static func cookedEntry(_ entry: String) -> Bool {
        entry.lowercased().replacingOccurrences(of: "uncooked", with: "")
            .range(of: "cooked|boil|roast|grill|fried|bake|steam|casserol|brais|stew|poach|microwav|bbq|barbecue|simmer", options: .regularExpression) != nil
    }

    /// Kinds of a food that are another thing from it, chosen only when they're said: a potato's varieties, a spring or
    /// pickled onion (21 Nov: a plain cooked onion found the fried spring one), a sundried, stuffed, cherry or roma
    /// tomato, a paste or puree.
    private static let varieties = #"\b(coliban|desiree|sebago|pontiac|kipfler|nicola|new|pale skin|red skin|spring|pickled|sundried|stuffed|paste|puree|cherry|roma)\b"#

    /// Whether an entry is one of those kinds and the name didn't say it.
    static func strayVariety(_ entry: String, _ name: String) -> Bool {
        let e = entry.lowercased()
        // a coloured or cauliflower rice for plain rice (7 Dec: cooked "Rice" found "Rice, red, cooked")
        if let r = e.range(of: #"^rice, (red|black|brown|wild|glutinous)\b|^(cauliflower|broccoli) rice\b"#, options: .regularExpression) {
            let kind: String = e[r].replacingOccurrences(of: "rice", with: "").trimmingCharacters(in: CharacterSet(charactersIn: ", "))
            if !name.lowercased().contains(kind) { return true }
        }
        guard let r = e.range(of: varieties, options: .regularExpression) else { return false }
        return !name.lowercased().contains(e[r])
    }

    /// A list's words as words reads them ("citrus" is "citru", like every table name).
    private static func wordSet(_ list: [String]) -> Set<String> { Set(list.flatMap { FoodTable.words($0) }) }
    /// Bakery and café foods by their own name: their table entries come as doughs, raw pastry and many fillings.
    /// (not "roll": a California roll or a spring roll isn't bread)
    private static let bakeWords: Set<String> = wordSet(["bread", "bun", "croissant", "cookie", "biscuit", "cake", "cupcake", "muffin", "scone",
        "pastry", "pie", "tart", "danish", "doughnut", "donut", "brownie", "loaf", "scroll", "swirl", "twist", "bagel", "brioche", "focaccia", "friand",
        "lamington", "crumpet", "waffle", "pancake", "pikelet", "eclair", "turnover", "strudel", "cheesecake", "slice", "pizza"])
    /// A flavour or filling: the one they named is the food ("Croissant, almond" isn't "Croissant, chocolate filled").
    private static let flavourWords: Set<String> = wordSet(["chocolate", "almond", "banana", "vanilla", "strawberry", "raspberry", "blueberry", "berry",
        "apple", "apricot", "lemon", "orange", "lime", "citrus", "caramel", "coffee", "mocha", "custard", "jam", "cinnamon", "date", "pumpkin", "carrot",
        "ginger", "coconut", "honey", "mint", "raisin", "sultana", "pistachio", "hazelnut", "macadamia", "peanut", "walnut", "pecan", "nut", "sesame",
        "poppyseed", "poppy", "oatmeal", "cheese", "lamington", "mud", "spinach", "mushroom", "garlic", "matcha", "pandan", "maple", "cherry", "peach",
        "mango", "passionfruit", "rhubarb", "fig", "pear", "plum", "fruit"])
    /// A savoury filling, which only counts as one for a bakery food ("Pie, beef" isn't "Pie, sweet, apple").
    private static let savouryWords: Set<String> = wordSet(["meat", "ham", "beef", "chicken", "pork", "lamb", "bacon", "sausage", "tuna", "salmon"])
    /// A state the food comes in before or after it's the food they ate: a dough, a batter, toasted; and for a bakery
    /// food a mix (a "Taco seasoning" is still the seasoning mix).
    private static let stateWords: Set<String> = wordSet(["dough", "batter", "toasted", "flourless"])
    private static let bakeStateWords: Set<String> = wordSet(["mix", "premix"])
    /// What they said a food is, without notes in brackets or what it's in, with or for ("Dried spaghetti (raw weight)",
    /// "Beef, in the soup").
    static func plainName(_ name: String) -> String {
        name.replacingOccurrences(of: #"\([^)]*\)?"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s(in|with|on|for)\s[^,]*"#, with: "", options: [.regularExpression, .caseInsensitive])
    }
    private static let berryFruit: Set<String> = ["date", "apricot", "sultana", "raisin", "fig", "cherry", "peach", "mango", "plum", "pear", "apple", "currant"]
    private static let nutWords: Set<String> = ["almond", "hazelnut", "macadamia", "walnut", "pecan", "pistachio", "peanut", "cashew"]
    private static let citrusWords: Set<String> = ["orange", "lemon", "lime", "mandarin", "yuzu"]
    private static let redMeatWords: Set<String> = ["beef", "lamb", "pork", "veal", "steak", "mince"]
    /// Coatings: one said is any of them (a "crumbed" schnitzel is the "breadcrumb coating" one).
    private static let coatWords: Set<String> = ["breaded", "battered", "crumbed", "coated", "breadcrumb", "crumb"]

    /// The words of what they said, with what each one is too: a blueberry is a berry, a date a fruit, an almond a nut,
    /// a lemon citrus, beef meat, choc chocolate, toast toasted and sourdough sour dough (as the tables write them).
    static func saidWords(_ name: String) -> Set<String> {
        let plain: [String] = words(name)
        var s = Set<String>(plain)
        for w in plain {
            if w == "choc" { s.insert("chocolate") }
            if w == "toast" { s.insert("toasted") }
            if w == "sourdough" { s.insert("sour"); s.insert("dough") }
            if w.hasSuffix("berry") { s.insert("berry") }
            if berryFruit.contains(w) { s.insert("fruit") }
            if nutWords.contains(w) { s.insert("nut") }
            if citrusWords.contains(w) { s.formUnion(words("citrus")) }
            if redMeatWords.contains(w) { s.insert("meat") }
        }
        return s
    }

    /// What an entry says it isn't: "non-chocolate or coffee flavours", "fruit (other than apple)", "without nuts".
    private static let notPattern = #"\bnon[- ](\w+)( or (\w+))?|\b(?:other than|except|without) ([^,)]*)"#
    /// An entry's words less what it says it isn't.
    static func ownWords(_ entry: String) -> Set<String> {
        Set(words(entry.replacingOccurrences(of: notPattern, with: " ", options: [.regularExpression, .caseInsensitive])))
    }
    private static func notWords(_ entry: String) -> Set<String> {
        guard let re = try? NSRegularExpression(pattern: notPattern, options: [.caseInsensitive]) else { return [] }
        let ns = entry as NSString
        var out = Set<String>()
        for m in re.matches(in: entry, range: NSRange(location: 0, length: ns.length)) {
            for g in [1, 3, 4] where m.range(at: g).location != NSNotFound {
                out.formUnion(words(ns.substring(with: m.range(at: g))))
            }
        }
        return out
    }

    /// Whether an entry has one of the flavours they named: itself, a kind of it (berry for blueberry), every flavour
    /// ("all types"), plain for vanilla, or a flavours entry that only rules out others ("non-chocolate or coffee
    /// flavours" for pistachio gelato, not a cream-filled one for banana cake).
    private static func hasFlavour(_ entry: String, said s: Set<String>, flavours: [String]) -> Bool {
        let own: Set<String> = ownWords(entry)
        if flavours.contains(where: { own.contains($0) }) { return true }
        if s.contains("vanilla") && own.contains("plain") { return true }
        if own.contains("all") && (own.contains("type") || own.contains("flavour")) { return true }
        let not: Set<String> = notWords(entry)
        let addsFilling: Bool = ["filling", "filled"].contains { own.contains($0) && !s.contains($0) }
        return !not.isEmpty && own.contains("flavour") && !addsFilling && !flavours.contains(where: { not.contains($0) })
    }

    /// An entry from any table that's another form of the food than the one they named, or another flavour of it (6 Dec,
    /// a Melbourne bakery's plate: "Croissant, almond" was counted as "Croissant, chocolate filled", "Cookie, banana
    /// chocolate" as "Cookie dough, raw", and "Bread, sesame swirl dough" as "Bread, white, commercially prepared,
    /// toasted"). Not the food when the entry:
    /// - adds a state they didn't say: dough, batter, toasted, flourless, and for a bakery food a mix;
    /// - is raw or uncooked when the part is cooked (said or tagged) and isn't fruit or veg, or is a bakery food whose
    ///   dough they didn't name (a baked cookie isn't raw cookie dough; a raw tomato still does for a simmered one);
    /// - is cooked some way they didn't say when they said raw ("Bacon, streaky, raw" isn't the cooked streaky);
    /// - is a powder for a cooked or mashed food (mashed potato isn't the dried powder);
    /// - has none of the flavours or fillings they named, or names one when they said plain;
    /// - for a bakery food, is another food that only shares its name ("Danish, apricot" isn't "Salami, danish").
    /// Tags as the AI wrote them on the part, when there are any.
    static func changesFood(_ entry: String, said name: String, tags: [String] = []) -> Bool {
        // the raw weight it was cooked from isn't it ("Chicken breast, cooked, from 147 g raw" is cooked), and what it's
        // for isn't the food ("Caster sugar (for apples)" is sugar)
        let food: String = name
            .replacingOccurrences(of: #"\s*[,(]?\s*from\s+\d+(\.\d+)?\s*g\s+(of\s+)?(raw|uncooked)\s*\)?"#, with: " ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\bfor\b[^,)]*"#, with: " ", options: [.regularExpression, .caseInsensitive])
        let e: Set<String> = Set(words(entry)), s: Set<String> = saidWords(food)
        let first: String = food.split(whereSeparator: { $0 == "," || $0 == "(" }).first.map(String.init) ?? ""
        let bakery: Bool = words(first).contains { bakeWords.contains($0) }
        let states: Set<String> = bakery ? stateWords.union(bakeStateWords) : stateWords
        if !e.subtracting(s).isDisjoint(with: states) { return true }
        // a thing made from it that they didn't name: flaked almonds aren't almond oil (1.5.22, the same plate), an orange
        // isn't orange juice. Said inside a word counts ("cornflour" is a flour).
        // (7 Dec, the same for a drink, butter, meal or spread: "Peanuts" found peanut butter, "Oats" oat milk, "Almonds,
        // raw" almond meal. A table's category ("Nut, almond meal") brings in the part after it.)
        let segments: [String] = entry.split(whereSeparator: { $0 == "," || $0 == "(" }).map(String.init)
        let entryFirst: [String] = words(segments.first ?? "")
        let categories: Set<String> = ["nut", "seed", "bean", "legume", "grain", "cereal"]
        let isCategory: Bool = !entryFirst.isEmpty && entryFirst.allSatisfy { categories.contains($0) }
        let look: [String] = isCategory && segments.count > 1 ? entryFirst + words(segments[1]) : entryFirst
        let madeFrom: [String] = ["oil", "flour", "paste", "syrup", "essence", "extract", "juice", "powder", "beverage", "drink", "nectar", "butter", "meal", "spread"]
        let alsoSaid: [String: [String]] = ["beverage": ["milk", "drink", "beverage"], "drink": ["drink", "milk", "beverage"], "nectar": ["nectar", "juice", "drink"]]
        let saidText: String = food.lowercased()
        if look.contains(where: { w in madeFrom.contains(w) && !(alsoSaid[w] ?? [w]).contains(where: { saidText.contains($0) }) }) { return true }
        // a mix of it with others ("Walnuts" found "Mixed nuts, almond, cashew & walnut"): the mix is only what's mixed
        // when they said it (plain words, as "walnut" counts as a nut for flavours)
        if entryFirst.first == "mixed", entryFirst.count > 1, let last = entryFirst.last, !words(food).contains(last) { return true }
        // a dried, preserved or candied fruit, vegetable, herb or pulse for the fresh one ("Lemon" found preserved lemon,
        // ginger the dried ground spice at ten times the calories, shiitake the dried mushroom); not seeds or nuts, which
        // the tables keep dried, and not a pulse cooked from dry ("Bean, soya, dried, boiled, drained")
        let driedEntry: Bool = entry.range(of: #"\b(dried|dry|dehydrated|preserved|candied|crystallised|glace)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
        let cookedFromDry: Bool = entry.range(of: #"\b(boiled|cooked|stewed|soaked|canned|drained)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
        let seedOrNut: Bool = (entry + " " + food).range(of: #"\b(seed|nut)s?\b"#, options: [.regularExpression, .caseInsensitive]) != nil
        let driedSaid: Bool = food.range(of: #"\b(dried|dry|dehydrated|preserved|candied|crystallised|glace|sultana|raisin|prune|date)"#, options: [.regularExpression, .caseInsensitive]) != nil
        if driedEntry && !cookedFromDry && !seedOrNut && !driedSaid {
            let kind: FoodKind = FoodKind.of(first)
            let fresh: Bool = first.range(of: #"\b(ginger|garlic|chilli|chili|lemon|lime|herb|basil|parsley|coriander|mint|apricot|peach|nectarine|plum|cherry|cherries|fig|bean|lentil|chickpea|pea)s?\b"#,
                                          options: [.regularExpression, .caseInsensitive]) != nil
            if kind == .fruit || kind == .veg || fresh { return true }
        }
        let rawSaid: Bool = s.contains("raw") || s.contains("uncooked") || s.contains("rare") || tags.contains("raw")
        let cookedTags: Set<String> = ["cooked", "baked", "fried", "grilled", "boiled", "steamed"]
        let prepared: Bool = tags.contains { cookedTags.contains($0) }
            || food.range(of: #"\b(bake[ds]?|cooked|toast(ed)?|fried|fry|grill(ed)?|roast(ed)?|steamed|boiled|braised|stewed|poached)\b"#,
                          options: [.regularExpression, .caseInsensitive]) != nil
        if !rawSaid && entry.range(of: #"\b(raw|uncooked)\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
            let foodKind: FoodKind = FoodKind.of(first)
            if prepared && foodKind != .veg && foodKind != .fruit { return true }
            if bakery && !s.contains("dough") { return true }
        }
        if (s.contains("raw") || s.contains("uncooked") || tags.contains("raw")) && !s.contains("rare"),
           let r = entry.range(of: #"\b(cooked|fried|baked|grilled|roasted|boiled|steamed|toasted|microwaved|poached|stewed|braised)\b"#,
                               options: [.regularExpression, .caseInsensitive]) {
            let how: String = words(String(entry[r])).first ?? ""
            if !s.contains(how) { return true }
        }
        let mashed: Bool = name.range(of: #"\bmash"#, options: [.regularExpression, .caseInsensitive]) != nil
        if (prepared || mashed) && e.contains("powder") && !s.contains("powder") { return true }
        func isFlavour(_ w: String) -> Bool { flavourWords.contains(w) || (bakery && savouryWords.contains(w)) }
        // the flavours named after the food's own name ("Gelato, pistachio"), or anywhere in a bakery food's ("Almond
        // croissant"), not in a note or what it's in: a food named for one isn't held to it ("Pandan kaya custard" is kaya)
        let plainText: String = plainName(food)
        let rest: String = plainText.firstIndex(of: ",").map { String(plainText[plainText.index(after: $0)...]) } ?? ""
        let named: Set<String> = bakery
            ? saidWords(food.replacingOccurrences(of: #"\([^)]*\)?"#, with: " ", options: .regularExpression))
            : saidWords(rest)
        let flavours: [String] = named.filter { isFlavour($0) }.sorted()
        // ("chocolate or unflavoured" whey is any of them)
        let anyFlavour: Bool = s.contains("unflavoured") || s.contains("unflavored")
        if !flavours.isEmpty && !anyFlavour && !hasFlavour(entry, said: s, flavours: flavours) { return true }
        if s.contains("plain") || s.contains("unfilled") {
            if ownWords(entry).contains(where: { (isFlavour($0) || $0 == "filled" || $0 == "filling") && !s.contains($0) }) { return true }
        }
        let entryKind: [String] = words(entry.split(whereSeparator: { $0 == "," || $0 == "(" }).first.map(String.init) ?? "")
        if bakery && !entryKind.contains(where: { s.contains($0) || bakeWords.contains($0) }) { return true }
        return false
    }

    /// Words that split a message into the foods it names ("2 eggs on toast with butter": eggs | toast | butter).
    private static let breaks: Set<String> = Set("a an the and or with on in of for to my me i m s t had have has having ate eat eating some much many how what can is was it its this that these those last left calories calorie cals kcal grams gram g ml kg tsp tbsp cup cups slice slices piece pieces bowl plate good when cutting bulking remove add instead about just only plus also then dinner lunch breakfast snack today yesterday".split(separator: " ").map(String.init))

    /// The foods a typed message names, each with its data (longest names first, so "sesame oil" beats "oil").
    func named(in text: String) -> [(said: String, food: Food)] {
        var chunks: [[String]] = [[]]
        for w in text.lowercased().split(whereSeparator: { !($0.isASCII && $0.isLetter) }).map(String.init) {
            if Self.breaks.contains(w) { chunks.append([]) } else { chunks[chunks.count - 1].append(w) }
        }
        var out: [(said: String, food: Food)] = []
        for c in chunks where !c.isEmpty {
            var taken = Set<Int>()
            for n in stride(from: min(3, c.count), through: 1, by: -1) {
                for i in 0...(c.count - n) where !(i..<i + n).contains(where: taken.contains) {
                    let said = c[i..<i + n].joined(separator: " ")
                    guard let f = find(said) else { continue }
                    taken.formUnion(i..<i + n)
                    if !out.contains(where: { $0.food.name == f.name }) { out.append((said, f)) }
                }
            }
        }
        return out
    }
}

/// The Australian table by its old name (the tests and the golden file are Australian).
enum AusFoods {
    typealias Food = FoodTable.Food
    static func words(_ s: String) -> [String] { FoodTable.words(s) }
    static func find(_ name: String) -> Food? { FoodTable.au.find(name) }
    static func named(in text: String) -> [(said: String, food: Food)] { FoodTable.au.named(in: text) }
}
