import Foundation

/// Checks on numbers before they're logged, so an AI slip or a mismatched database row doesn't land in the diary:
/// calories that don't fit the protein, carbs and fat ("2 kcal with 5 g carbs"), values outside what that kind of
/// food can be ("shredded chicken at 35 g protein per 100 g"), and a database match far off the AI's figure.
enum Sanity {
    /// What a kind of food runs to per 100 g: its usual calories and the most protein it can have.
    struct Range { let label: String; let lo: Double; let hi: Double; let proteinMax: Double }

    /// The range for a food by its name, most specific first; nil when there's nothing to go on.
    /// `cookedTag` is how the AI tagged the part (true cooked, false raw); without one it's read from the name's words,
    /// which got "Chicken breast, cooked, from 189 g raw" held to raw chicken.
    static func range(_ name: String, cookedTag: Bool? = nil) -> Range? {
        // The kind of food is what the name's first part says it is, not what it's in, on, with or for (weighed plates,
        // Nov 2026: "Butter, melted in the eggs" was held to eggs and swapped for fruit butter, "Steak, sliced, grilled
        // with herbs" to a vegetable and swapped for canned steak and veg, "Mayonnaise, in the tuna salad" to fish).
        // What rules a kind out, and how it's cooked, are read from the whole name.
        let full = name.lowercased(), n = head(full)
        func has(_ w: [String]) -> Bool { w.contains { n.contains($0) } }
        func mentions(_ w: [String]) -> Bool { w.contains { full.contains($0) } }
        let raw = cookedTag.map { !$0 } ?? mentions(["raw", "uncooked"])
        let cooked = cookedTag ?? mentions(["cooked", "grilled", "roast", "bbq", "shredded", "fried", "baked", "braised", "rotisserie", "pulled", "simmered", "stewed", "poached", "casseroled",
                               "boiled", "steamed", "seared", "sauteed", "sautéed", "scrambled", "toasted", "wilted", "mashed", "canned", "tinned", "smoked", "flaked"])
        if has(["protein powder", "whey", "protein shake powder", "daily shake", "isolate"]) { return Range(label: "protein powder", lo: 340, hi: 420, proteinMax: 92) }
        if has(["water", "black coffee", "diet ", "zero sugar", "sweetener", "stevia", "monk fruit"]) { return nil }
        // a clear soup's broth on its own (pho's, ramen's), not a stock cube or a whole bowl
        if has(["broth", "stock", "consomm"]) && !mentions(["cube", "powder", "dry", "noodle", "rice", "pasta", "bone broth", "collagen"]) {
            return Range(label: "broth", lo: 2, hi: 40, proteinMax: 5)
        }
        // sweet things, by the most protein they can have: tiramisu at 20 g a 100 g was cocoa powder's numbers on a dessert
        let savoury = mentions(["fish", "crab", "salmon", "tuna", "potato", "corn", "zucchini", "veg", "rice cake", "protein", "chicken", "beef", "pork", "prawn"])
        if has(["tiramisu", "mousse", "cheesecake", "cake", "brownie", "eclair", "éclair", "profiterole", "cream puff", "panna cotta", "pannacotta", "trifle", "gateau", "torte"])
            && !savoury && !mentions(["custard", "pudding"]) {
            return Range(label: "a cake or dessert", lo: 120, hi: 520, proteinMax: 10)
        }
        if has(["croissant", "danish", "pain au chocolat", "puff pastry", "pastry"])
            && !savoury && !mentions(["ham", "cheese", "egg", "bacon", "kabana", "sausage", "pie", "filled", "spinach", "feta"]) {
            return Range(label: "a pastry", lo: 280, hi: 540, proteinMax: 12)
        }
        if has(["ice cream", "gelato"]) && !mentions(["protein", "halo", "high protein", "cake", "sandwich"]) {
            return Range(label: "ice cream", lo: 80, hi: 330, proteinMax: 6)
        }
        if has(["sauce", "dressing", "ketchup", "sriracha", "hoisin", "gravy", "vinaigrette"])
            && !mentions(["soy", "tamari", "miso", "fish sauce", "satay", "peanut", "cheese", "bolognese", "ragu", "meat", "alfredo", "carbonara", "pesto", "xo", "with", "pasta", "noodle", "rice", "chicken", "beef", "pork"]) {
            // one that is oil ("Olive oil dressing", a drizzle of chilli oil) can be all oil: 888 kcal a 100 g was called off
            let oil = mentions(["olive oil", "chilli oil", "chili oil", "sesame oil", "garlic oil", "oil dressing", "oil drizzle"])
            return Range(label: "a sauce or dressing", lo: 5, hi: oil ? 900 : 760, proteinMax: 5)
        }
        // a whole pho or ramen isn't plain noodles
        // (nor rice vinegar, rice paper or rice flour: "Rice vinegar" was called off for cooked rice, 21 Nov)
        if has(["rice", "pasta", "spaghetti", "noodle", "penne", "couscous"]) && !mentions(["soup", "broth", "pho", "ramen", "laksa"])
            && !mentions(["vinegar", "wine", "mirin", "paper", "flour", "cracker", "cake", "milk", "bran", "puffed", "syrup"])
            && (cooked || !raw && !mentions(["dry", "uncooked"])) {
            return Range(label: "cooked rice or pasta", lo: 95, hi: 190, proteinMax: 7)
        }
        if has(["cabbage", "lettuce", "spinach", "cucumber", "celery", "kale", "broccoli", "zucchini", "courgette", "tomato",
                "capsicum", "bell pepper", "red pepper", "green pepper", "mushroom", "bok choy", "cauliflower", "salad leaves", "rocket", "asparagus", "green beans",
                "sprout", "herbs"])
            && !mentions(["chips", "crisps", "soup", "sauce", "dressing", "cheese", "pesto", "dried", "pickled",
                     // a dish named after its vegetable ("Spinach and ricotta cannelloni" was swapped for plain spinach,
                     // 450 kcal down to 70): its meat, cheese, starch or oil
                     "ricotta", "mozzarella", "feta", "paneer", "cannelloni", "lasagne", "lasagna", "risotto", "pasta", "noodle", "rice",
                     "pie", "quiche", "frittata", "omelette", "tart", "pizza", "bake", "gratin", "stuffed", "dumpling", "roll", "pakora",
                     "bhaji", "tempura", "fried", "stir fry", "stir-fry", "stirfry", "roast", "curry", "chicken", "beef", "pork", "lamb",
                     "prawn", "tofu", "egg", "bacon", "ham", "tuna", "salmon", "avocado", "nut"]) {
            return Range(label: "leafy or non-starchy veg", lo: 10, hi: 60, proteinMax: 4.5)
        }
        if has(["chicken", "turkey"]) && !mentions(["nugget", "schnitzel", "kiev", "burger", "wrap", "sandwich", "curry", "soup", "broth", "stock", "pie", "skin",
                                               "stir fry", "stir-fry", "stirfry", "salad", "risotto", "pasta", "noodle", "rice", "broccoli", "veg"]) {
            if raw { return Range(label: "raw chicken", lo: 90, hi: 225, proteinMax: 24.5) }
            // (33: the Australian table's own breast fried with no fat is 34.5 g, inside the 5% leeway, and was warned about)
            return Range(label: "cooked chicken", lo: 140, hi: 270, proteinMax: 33)
        }
        // pho's and hotpot's thin raw slices are lean cuts (round, topside: 100 to 140), never mince's 170
        if has(["beef"]) && full.range(of: #"\brare\b"#, options: .regularExpression) != nil && !mentions(["mince", "burger", "steak"]) {
            return Range(label: "rare lean beef", lo: 90, hi: 145, proteinMax: 24)
        }
        if has(["mince", "ground beef"]) {
            return raw || !cooked ? Range(label: "raw beef mince", lo: 120, hi: 270, proteinMax: 24)
                                  : Range(label: "cooked beef mince", lo: 170, hi: 320, proteinMax: 30)
        }
        if has(["chuck", "brisket", "blade", "beef shin", "gravy beef"]) {
            return raw || !cooked ? Range(label: "raw beef chuck", lo: 110, hi: 240, proteinMax: 24)
                                  : Range(label: "cooked beef chuck", lo: 190, hi: 320, proteinMax: 33)
        }
        func fishWord(_ p: String) -> Bool { n.range(of: p, options: .regularExpression) != nil }
        if fishWord(#"\b(\w*fish|salmon|tuna|cod|snapper|barramundi|trout|basa|yellowtail|mackerel|hiramasa)\b"#)
            && !mentions(["sauce", "oil", "cake", "finger", "battered", "crumbed", "stock", "pie", "curry", "burger"]) {
            return raw || !cooked ? Range(label: "raw fish", lo: 70, hi: 300, proteinMax: 27)
                                  : Range(label: "cooked fish", lo: 90, hi: 300, proteinMax: 33)
        }
        if has(["cocoa powder", "cacao powder"]) { return Range(label: "cocoa powder", lo: 200, hi: 450, proteinMax: 30) }
        // mayo before eggs: "whole-egg mayonnaise" is mayo
        if has(["mayo", "aioli"]) { return mentions(["light", "lite", "low fat", "reduced"]) ? Range(label: "light mayonnaise", lo: 200, hi: 420, proteinMax: 2)
                                                                                       : Range(label: "mayonnaise", lo: 560, hi: 740, proteinMax: 2) }
        func word(_ p: String) -> Bool { n.range(of: p, options: .regularExpression) != nil }
        // an egg made of chocolate isn't a hen's: a Kinder Surprise (545 kcal a 100 g, right) was called off for eggs, 24 Dec
        if word(#"\beggs?\b"#) && !mentions(["custard", "cake", "tart", "pudding"])
            && mentions(["kinder", "chocolate", "choc", "cadbury", "creme egg", "easter", "mini egg", "surprise egg", "candy"]) {
            return Range(label: "a chocolate egg", lo: 380, hi: 620, proteinMax: 13)
        }
        if word(#"\beggs?\b"#) && !mentions(["noodle", "nog", "egg white", "pasta", "fried rice", "scotch"]) {
            return Range(label: "eggs", lo: 125, hi: 210, proteinMax: 14)
        }
        if word(#"\b(bread|toast|buns?|rolls?|bagels?|baguette|sourdough|pitta|pita|crumpets?)\b"#)
            && !mentions(["protein", "breadcrumb", "garlic bread", "pudding", "rolled", "spring roll", "sausage roll", "sushi", "cinnamon", "french toast",
                          "bean curd", "beancurd", "tofu", "yuba", "enoki"])
            && (!mentions(["sandwich"]) || mentions(["sandwich bread", "sandwich loaf"]))   // a whole sandwich isn't just bread; sandwich bread is
            // meat, chicken or fish named with it isn't bread: hotpot's "beef and lamb rolls" are rolled slices of meat
            && ![FoodKind.meat, .poultry, .fish].contains(FoodKind.of(n)) && !mentions(["hotpot", "hot pot", "shabu"]) {
            return Range(label: "bread", lo: 200, hi: 300, proteinMax: 13)
        }
        return nil
    }

    /// The name's first part, before what it's in, on, with or for ("butter, melted in the eggs": "butter").
    static func head(_ n: String) -> String {
        let first = n.components(separatedBy: CharacterSet(charactersIn: ",(")).first ?? n
        return first.replacingOccurrences(of: #"\s(with|in|on|for|from|over)\s.*$"#, with: "", options: .regularExpression)
    }

    /// Protein no more than that kind of food can have (an AI reaching for a protein aim wrote 45 g into an egg
    /// sandwich); unchanged when there's no range or no weight to go on.
    static func protein(name: String, grams: Double?, p: Double) -> Double {
        guard let g = grams, g > 0, let r = range(name), p / g * 100 > r.proteinMax * 1.05 else { return p }
        return (r.proteinMax * g / 100 * 10).rounded() / 10
    }

    static func energy(p: Double, c: Double, f: Double) -> Double { 4 * p + 4 * c + 9 * f }

    /// An alcoholic drink by its name: its energy isn't in the macros, so more calories than they make is right. Wines
    /// are often named by grape or region alone ("Lindeman's Bin 65 Chardonnay" was told to check its right number, 24 Dec).
    static func isAlcohol(_ name: String) -> Bool {
        name.lowercased().range(of: #"\b(wines?|beers?|lager|ale|stout|ipa|pilsn?er|spirits?|vodka|gin|rum|whisky|whiskey|bourbon|scotch|tequila|mezcal|brandy|cognac|sake|soju|shochu|makgeolli|baijiu|mirin|ciders?|liqueur|cocktails?|seltzer|champagne|prosecco|cava|sparkling|spritz|aperol|mimosa|bellini|sangria|martini|negroni|mojito|daiquiri|margarita(?!\s+pizza)|port|sherry|vermouth|mead|alcohol|chardonnay|sauvignon|sav blanc|pinot|riesling|semillon|sémillon|moscato|gew[uü]rztraminer|viognier|verdejo|albari[nñ]o|gr[uü]ner|chablis|sancerre|shiraz|syrah|merlot|cabernet|cab sav|malbec|grenache|tempranillo|rioja|sangiovese|chianti|nebbiolo|barolo|montepulciano|primitivo|zinfandel|pinotage|beaujolais|bordeaux|lambrusco|rosé(?!\s+(sauce|pasta|tteokbokki)))\b"#, options: .regularExpression) != nil
    }

    /// A scanned food whose numbers don't add up (volunteers type these in): what to say about it, or nil when they fit.
    /// Only ever a warning: the numbers stay as they are until the person checks the pack.
    static func barcodeWarning(_ item: JSON) -> String? {
        guard let kcal = pos(item["kcalPer100"]), let p = num(item["p100"]), let c = num(item["c100"]), let f = num(item["f100"]) else { return nil }
        let per = "\(Fmt.int(kcal)) kcal per 100 \(str(item["unit"]) == "ml" ? "ml" : "g")", e = energy(p: p, c: c, f: f)
        let n = str(item["name"]).lowercased()
        func says(_ pattern: String) -> Bool { n.range(of: pattern, options: .regularExpression) != nil }
        if p + c + f > 105 { return "It has more protein, carbs and fat than its weight. Barcode entries are added by volunteers, so this one may be wrong." }
        // alcohol has energy the macros don't show; fibre and sugar alcohols count as carbs but give less
        let alcohol = isAlcohol(n) && p < 4   // a drink has next to no protein: a beef and shiraz pie is still checked
        let lowCarbEnergy = says(#"\b(cocoa|cacao|bran|chia|flax|linseed|psyllium|fibre|fiber|sugar.?free|no added sugar|diet|zero|protein bar)\b"#)
        guard abs(kcal - e) > max(kcal * 0.2, 15), !(kcal > e && alcohol), !(kcal < e && lowCarbEnergy) else { return nil }
        return "It says \(per), but its protein, carbs and fat \(kcal > e ? "only " : "")make about \(Fmt.int(e)). Barcode entries are added by volunteers, so this one may be wrong."
    }

    struct Result { var kcal: Double; var flags: [String] }

    /// One food's numbers checked. Calories well under what its macros make are replaced by the macros' energy
    /// (protein and carbs 4 kcal a gram, fat 9); everything else that looks wrong is flagged, not changed.
    /// The raw weight a cooked part was named from, when that's the only weight in its name ("Chicken breast, cooked,
    /// from 189 g raw" is 189). Its numbers are the raw lot's, so that's the weight they're checked against; one that
    /// names a share too ("100 g of it, from 189 g raw") has nil, its numbers being only part of the lot.
    static func rawWeight(_ name: String) -> Double? {
        let n = name.lowercased(), all = NSRange(n.startIndex..., in: n)
        guard let weights = try? NSRegularExpression(pattern: #"\d+(\.\d+)?\s*g\b"#), weights.numberOfMatches(in: n, range: all) == 1,
              let from = try? NSRegularExpression(pattern: #"\bfrom\s+(\d+(?:\.\d+)?)\s*g\s+(?:of\s+)?(?:raw|uncooked)\b"#),
              let m = from.firstMatch(in: n, range: all), let r = Swift.Range(m.range(at: 1), in: n) else { return nil }
        return Double(n[r]).flatMap { $0 > 0 ? $0 : nil }
    }

    /// That part named as the raw food it was weighed as ("Chicken breast, cooked, from 189 g raw" is "Chicken breast, raw").
    static func rawName(_ name: String) -> String {
        var n = name.replacingOccurrences(of: #"\s*[,(]?\s*from\s+\d+(\.\d+)?\s*g\s+(of\s+)?(raw|uncooked)\s*\)?"#, with: "", options: [.regularExpression, .caseInsensitive])
        n = n.replacingOccurrences(of: #"\b(cooked|boiled|grilled|baked|roasted|roast|steamed|poached|braised|simmered|stewed|seared|air[ -]?fried)\b"#, with: "",
                                   options: [.regularExpression, .caseInsensitive])
        n = n.replacingOccurrences(of: #"\s*,(\s*,)+"#, with: ",", options: .regularExpression).replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        n = n.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ",")))
        return n + ", raw"
    }

    static func check(name: String, grams: Double?, kcal: Double, p: Double?, c: Double?, f: Double?, cookedTag: Bool? = nil) -> Result {
        // cooked from a raw weight: the raw lot's numbers, checked against that weight and the raw food's range (the
        // cooked chicken was held to raw chicken's at its cooked weight, called wrong, and swapped, 17 Nov)
        let fromRaw = rawWeight(name)
        let grams = fromRaw ?? grams, cookedTag = fromRaw != nil ? false : cookedTag
        var out = Result(kcal: kcal, flags: [])
        if p != nil || c != nil || f != nil {
            let pp = p ?? 0, cc = c ?? 0, ff = f ?? 0, e = energy(p: pp, c: cc, f: ff)
            let n = name.lowercased()
            // alcohol has energy the macros don't show; fibre-heavy foods have carbs that give little
            // a drink has next to no protein: food cooked with wine or beer ("Beef and shiraz pie") is still checked
            let alcohol = isAlcohol(n) && (grams.map { $0 > 0 ? pp / $0 * 100 < 4 : true } ?? true)
            let fibre = n.range(of: #"\b(cocoa|cacao|bran|chia|flax|linseed|psyllium|fibre)\b"#, options: .regularExpression) != nil
            // (not from macros that weigh more than the food itself: they're wrong too, and the "fix" made it worse)
            let heavy = grams.map { pp + cc + ff > $0 * 1.05 } ?? false
            if e > 8 && kcal < e * 0.8 - 5 && !fibre && !heavy {
                out.kcal = e.rounded()
                out.flags.append("\(name): \(Fmt.int(kcal)) kcal didn't fit its \(Fmt.int(pp)) g protein, \(Fmt.int(cc)) g carbs and \(Fmt.int(ff)) g fat, so it's \(Fmt.int(e)) kcal from those.")
            } else if e > 0 && kcal > e * 1.2 + 15 && pp + cc + ff > 2 && !alcohol {
                out.flags.append("\(name): \(Fmt.int(kcal)) kcal is a lot more than its protein, carbs and fat make (\(Fmt.int(e))). Check it.")
            }
        }
        if let g = grams, g > 0 {
            let k100 = out.kcal / g * 100, p100 = (p ?? 0) / g * 100
            if (p ?? 0) + (c ?? 0) + (f ?? 0) > g * 1.05 { out.flags.append("\(name): more protein, carbs and fat than its \(Fmt.int(g)) g weighs. Check the numbers.") }
            if let r = range(name, cookedTag: cookedTag) {
                if k100 < r.lo * 0.85 || k100 > r.hi * 1.15 {
                    out.flags.append("\(name): \(Fmt.int(k100)) kcal per 100 g looks off for \(r.label) (usually \(Fmt.int(r.lo))–\(Fmt.int(r.hi))).")
                }
                if p100 > r.proteinMax * 1.05 {
                    out.flags.append("\(name): \(Fmt.int(p100)) g protein per 100 g is more than \(r.label) has (at most about \(Fmt.int(r.proteinMax)) g).")
                }
            }
        }
        return out
    }

    /// A database number in place of the AI's: kept when the two are in the same ballpark; when they're far apart (a
    /// per-gram value read as per 100 g, a wrong match), the one that fits the kind of food wins, and a near-zero
    /// database value never replaces a real food.
    static func prefersDatabase(_ db: Double?, aiKcal: Double, grams: Double, name: String, cookedTag: Bool? = nil) -> Bool {
        guard let db, db > 0 else { return false }
        let ai = grams > 0 ? aiKcal / grams * 100 : 0
        let r = range(name, cookedTag: cookedTag)
        func fits(_ v: Double) -> Bool { r.map { v >= $0.lo * 0.85 && v <= $0.hi * 1.15 } ?? true }
        if db < 5 && r != nil { return false }   // "2 kcal per 100 g" for cabbage: a unit mix-up, not a better number
        if ai > 0 && db >= ai * 0.55 && db <= ai * 1.8 { return fits(db) || !fits(ai) }
        if ai < 10 { return db >= 5 && fits(db) }   // the AI said next to nothing: a sensible database value wins
        // a spoonful, far from the table: the table's. 10 g of olive oil at 45 kcal and 5 g of oyster sauce at 25 were
        // kept as "another food"; for a sauce or a food with no range, both numbers "fit", and nothing chose (8 Dec)
        if grams > 0 && grams <= 20 { return fits(db) }
        return fits(db) && !fits(ai)
    }

    /// Everyday amounts in grams, for the AI to use ("half the juice of a lemon" is 20 g, not 1 g).
    static let amounts = "Everyday amounts in grams: juice of 1 lemon 40 g, juice of half a lemon 20 g, juice of 1 lime 30 g, a squeeze 5 g, a splash of sauce or liquid 5 to 10 g, a pinch 0.5 g, 1 tbsp of liquid 15 g, 1 tsp 5 g."
}

/// Roughly what kind of food something is, so a swap offers like for like (beef for beef, not mayonnaise).
enum FoodKind: String {
    case meat, poultry, fish, dairy, grain, veg, fruit, sauce, sweet, other

    static func of(_ name: String) -> FoodKind {
        let n = name.lowercased()
        func has(_ w: [String]) -> Bool { w.contains { n.contains($0) } }
        if has(["sauce", "mayo", "ketchup", "dressing", "paste", "roux", "curry mix", "stock", "gravy", "oil", "butter", "vinegar", "soy"]) { return .sauce }
        if has(["chicken", "turkey", "duck"]) { return .poultry }
        if has(["beef", "steak", "chuck", "mince", "lamb", "pork", "bacon", "ham", "sausage", "brisket", "venison", "chorizo", "salami", "pepperoni"]) { return .meat }
        if has(["salmon", "tuna", "cod", "fish", "prawn", "shrimp", "haddock", "barramundi", "basa", "snapper", "trout", "flathead", "yellowtail", "squid", "calamari"]) { return .fish }
        if has(["milk", "yoghurt", "yogurt", "cheese", "cream", "skyr", "quark", "feta", "mozzarella"]) { return .dairy }
        if has(["rice", "pasta", "noodle", "bread", "oats", "wrap", "tortilla", "couscous", "quinoa", "potato", "flour", "spaghetti", "penne"]) { return .grain }
        if has(["chocolate", "biscuit", "cookie", "cake", "ice cream", "lolly", "candy", "sugar", "honey", "syrup"]) { return .sweet }
        if has(["apple", "banana", "berry", "berries", "orange", "mango", "grape", "pear", "melon", "kiwi", "pineapple"]) { return .fruit }
        if has(["carrot", "onion", "pepper", "capsicum", "broccoli", "spinach", "cabbage", "lettuce", "tomato", "corn", "pea", "bean",
                "mushroom", "zucchini", "courgette", "celery", "cucumber", "kale", "cauliflower", "pumpkin", "squash"]) { return .veg }
        return .other
    }

    /// Whether b is a sensible swap for a (anything goes when either is unknown; meat and poultry swap with each other).
    static func swaps(_ a: String, _ b: String) -> Bool {
        let x = of(a), y = of(b)
        if x == .other || y == .other || x == y { return true }
        let protein: Set<FoodKind> = [.meat, .poultry, .fish]
        return protein.contains(x) && protein.contains(y)
    }
}
