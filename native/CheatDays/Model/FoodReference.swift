import Foundation

/// Numbers per 100 g, raw, for the foods the AI and the US database get wrong: species and cuts, by the names used here
/// (kingfish is yellowtail, not the king mackerel USDA calls kingfish). From FSANZ's Australian Food Composition Database
/// Release 3 (each row's "src"; rebuild with tools/ai-test/check-reference.js). Used before any database, and on
/// recipes, which otherwise never see one. Your own labels and scans never come through here.
enum FoodReference {
    struct Entry { let name: String; let all: [String]; let any: [String]; let not: [String]; let ok: [String]; let kcal, p, c, f: Double; let yield: Double; let wholeYield: Double }

    static let entries: [Entry] = {
        guard let url = Bundle.main.url(forResource: "reference", withExtension: "json"), let d = try? Data(contentsOf: url),
              let rows = (try? JSONSerialization.jsonObject(with: d)) as? [JSON] else { return [] }
        return rows.compactMap { r in
            guard let v = r["v"] as? [Double], v.count == 4 else { return nil }
            func words(_ k: String) -> [String] { r[k] as? [String] ?? [] }
            return Entry(name: str(r["n"]), all: words("all"), any: words("any"), not: words("not"), ok: words("ok"), kcal: v[0], p: v[1], c: v[2], f: v[3], yield: num(r["y"]) ?? 1, wholeYield: num(r["whole"]) ?? 1)
        }
    }()

    /// Words that make it a different food from the raw one in the table: cooked, processed, or only flavoured with it.
    // (boiled, seared, stewed… were missing: "Prawns, boiled" got raw prawns' numbers on its cooked weight)
    private static let otherFood = ["cooked", "grilled", "roast", "fried", "baked", "braised", "steamed", "poached", "smoked", "pulled", "shredded", "bbq", "rotisserie",
                                    "boiled", "simmered", "seared", "stewed", "sauteed", "sautéed", "barbecued", "charred", "casseroled", "slow cooked", "slow-cooked",
                                    "canned", "tinned", "crumbed", "battered", "dried", "stock", "broth", "sauce", "gravy ", "paste", "powder", "marinade", "seasoning", "flavour",
                                    "burger", "nugget", "schnitzel", "sausage", " pie", "soup", "salad", "dressing", " oil", "cake", "curry", "dumpling", "wrap", "sandwich",
                                    // only on it: "Tiramisu, cocoa dusted" was counted as 170 g of cocoa powder (20 g protein a 100 g)
                                    "dusted", "dusting", "sprinkled", "tiramisu", "mousse", "dessert", "pudding", "brownie", "muffin", "biscuit", "cookie", "pastry", "croissant", "ice cream"]

    /// The most specific entry for a name, or nil when it isn't a plain raw food in the table.
    static func match(_ name: String) -> Entry? {
        let n = name.lowercased()
        func has(_ w: String) -> Bool { n.contains(w) }
        // the food itself is named before the first comma: what comes after says how it's done or what's on it
        let lead = String(n.split(whereSeparator: { $0 == "," || $0 == "(" }).first ?? "")
        var best: (Entry, Int)?
        for e in entries {
            guard e.all.allSatisfy(has), !e.not.contains(where: has), e.any.isEmpty || e.any.contains(where: has) else { continue }
            guard (e.all + e.any).contains(where: { lead.contains($0) }) else { continue }
            guard !otherFood.contains(where: { has($0) && !e.ok.contains($0) }) else { continue }
            let score = e.all.count + (e.any.isEmpty ? 0 : 1)
            if score > (best?.1 ?? 0) { best = (e, score) }
        }
        return best?.0
    }

    /// How far from the table's calories it can be before the table's numbers replace it.
    static let tolerance = 0.15

    /// An ingredient (kcal, protein_g, carbs_g, fat_g, grams) with the table's numbers if it was out, and whether it changed.
    static func corrected(_ g: JSON) -> (item: JSON, changed: Bool) {
        guard let grams = pos(g["grams"]) else { return (g, false) }
        guard let e = match(str(g["name"])) else { return correctedFromData(g, grams: grams) }
        // weighed with the bones in, only what you eat counts
        let n = str(g["name"]).lowercased(), boneless = n.contains("boneless") || n.contains("fillet")
        let eaten = grams * (boneless ? 1 : n.contains("whole") ? e.wholeYield : e.yield)
        let kcal = e.kcal * eaten / 100, protein = e.p * eaten / 100
        let kcalOff = abs((num(g["kcal"]) ?? 0) - kcal) / kcal > tolerance
        let proteinOff = e.p >= 5 && abs((num(g["protein_g"]) ?? 0) - protein) / protein > 0.2
        // the right calories and protein with carbs or fat that can't be (4 Dec: 234 g raw chicken breast at 229 kcal and
        // 53 g protein, all right, but 53 g carbs: the protein copied into carbs, and the plate's carbs 50 g too high)
        let macroOff = Self.macroOff(said: g, eaten: eaten, c100: e.c, f100: e.f)
        guard kcalOff || proteinOff || macroOff else { return (g, false) }
        var x = g
        x["kcal"] = kcal.rounded(); x["protein_g"] = protein; x["carbs_g"] = e.c * eaten / 100; x["fat_g"] = e.f * eaten / 100
        return (x, true)
    }

    /// Carbs or fat far from the table's for that weight: more than 5 g and more than half again off (or any real amount
    /// where the table has next to none, as on plain meat and fish). Only when its own protein, carbs and fat don't add up
    /// to its own calories: numbers that agree with each other are theirs, even where the table's split is different.
    static func macroOff(said g: JSON, eaten: Double, c100: Double, f100: Double) -> Bool {
        guard !adds(up: g) else { return false }
        func off(_ said: Double?, _ per100: Double) -> Bool {
            guard let said else { return false }
            let want = per100 * eaten / 100, d = abs(said - want)
            return d > 5 && d > want * 0.5
        }
        return off(num(g["carbs_g"]), c100) || off(num(g["fat_g"]), f100)
    }

    /// Protein, carbs and fat within a fifth (or 20 kcal) of the calories they're given with. True when there's nothing to check.
    static func adds(up g: JSON) -> Bool {
        guard let k = num(g["kcal"]), k > 0 else { return true }
        let p = num(g["protein_g"]) ?? 0, c = num(g["carbs_g"]) ?? 0, f = num(g["fat_g"]) ?? 0
        guard p + c + f > 0 else { return true }
        return abs(4 * p + 4 * c + 9 * f - k) <= max(0.2 * k, 20)
    }

    /// Any other ingredient against their country's food table. Far from the AI's number (under 40% or over 2.5 times) probably
    /// means a wrong match rather than a wrong number, so that's left alone.
    private static func correctedFromData(_ g: JSON, grams: Double) -> (item: JSON, changed: Bool) {
        guard let f = FoodTable.current.find(str(g["name"])), f.kcal > 0, !fatClash(str(g["name"]), f.name, fat100: f.f) else { return (g, false) }
        let said = num(g["kcal"]) ?? 0, kcal = f.kcal * grams / 100
        guard said >= kcal * 0.4, said <= kcal * 2.5,
              abs(said - kcal) > max(kcal * tolerance, 15) || macroOff(said: g, eaten: grams, c100: f.c, f100: f.f) else { return (g, false) }
        var x = g
        x["kcal"] = kcal.rounded(); x["protein_g"] = f.p * grams / 100; x["carbs_g"] = f.c * grams / 100; x["fat_g"] = f.f * grams / 100
        return (x, true)
    }

    /// An idea's recipe keeps the numbers its card showed: each ingredient the idea listed, by name, whatever the AI wrote for it when asked to copy them.
    static func keepingCard(_ items: [JSON], from card: [JSON]) -> [JSON] {
        items.map { item in
            guard let c = card.first(where: { str($0["name"]).lowercased() == str(item["name"]).lowercased() }), let kcal = num(c["kcal"]) else { return item }
            var x = item
            x["kcal"] = kcal; x["protein_g"] = num(c["protein"]) ?? 0; x["carbs_g"] = num(c["carbs"]) ?? 0; x["fat_g"] = num(c["fat"]) ?? 0
            if let g = pos(c["grams"]) { x["grams"] = g }
            return x
        }
    }

    /// Whether a healthier version really has fewer calories than the original.
    static func isLighter(_ healthier: JSON, than original: JSON) -> Bool {
        func kcal(_ v: JSON) -> Double { list(v["ingredients"]).reduce(0) { $0 + (num($1["kcal"]) ?? 0) } }
        return kcal(healthier) > 0 && kcal(healthier) < kcal(original)
    }

    /// A recipe whose portion is far too big or too small to be right (its ingredients are for the wrong number of people).
    static func portionLooksOff(_ recipe: JSON) -> Bool {
        let kcal = list(dict(recipe["authentic"])["ingredients"]).reduce(0) { $0 + (num($1["kcal"]) ?? 0) }
        let each = kcal / max(pos(recipe["portions"]) ?? 1, 1)
        return each < 80 || each > 2500
    }

    /// Oil to fry in mostly stays in the pan: only what's absorbed counts (about an eighth).
    static func absorbed(_ g: JSON) -> (item: JSON, changed: Bool) {
        let n = (str(g["name"]) + " " + str(g["amount"])).lowercased()
        guard n.contains("oil"), n.range(of: #"fry|frying"#, options: .regularExpression) != nil, n.range(of: #"stir|pan.?fry"#, options: .regularExpression) == nil,
              let grams = pos(g["grams"]), grams > 60 else { return (g, false) }
        let kept = (grams / 8).rounded()
        var x = g
        for k in ["kcal", "protein_g", "carbs_g", "fat_g"] { if let v = num(g[k]) { x[k] = v * kept / grams } }
        x["grams"] = kept
        x["amount"] = "\(Fmt.int(grams)) g, about \(Fmt.int(kept)) g absorbed"
        return (x, true)
    }

    /// Whether a database row is really the food asked for: raw isn't canned, oats aren't puffed, peanut butter isn't reduced fat.
    static func sameFood(asked: String, got: String) -> Bool {
        let a = asked.lowercased(), g = got.lowercased()
        // and a sweet or filled version, or one made for a toddler or baby, only when it was said (21 Nov: a youtiao was
        // counted as a glazed doughnut, doujiang as toddler soy formula)
        return !["canned", "cooked", "puffed", "reduced fat", "low fat", "fat free", "dried", "frozen", "breaded", "fried",
                 "glazed", "frosted", "sugared", "jelly filling", "creme filling", "toddler", "infant", "baby"].contains { g.contains($0) && !a.contains($0) }
            && !fatClash(asked, got)
    }

    /// A sweet or coated version the part itself never said: checked against the part's own name, not the lookup name
    /// the AI wrote for it. "Youtiao, deep fried" was looked up as a glazed doughnut and kept it, since the lookup name
    /// said glazed (28 Nov: 358 kcal and 19 g fat with sugar glaze, for an unsweetened fried dough stick).
    static func sweetClash(part: String, entry: String) -> Bool {
        let p = part.lowercased(), e = entry.lowercased()
        // (and honey-roasted or candied nuts for plain ones, 7 Dec: "Pecans" found "Pecans, honey roasted")
        return ["glazed", "frosted", "sugared", "iced", "jelly filling", "creme filling", "chocolate-coated", "sweetened", "honey roasted", "candied", "praline"]
            .contains { w in e.range(of: "\\b" + w + "\\b", options: .regularExpression) != nil && p.range(of: "\\b" + w + "\\b", options: .regularExpression) == nil }
            && !p.contains("sweet")
    }

    /// Served in a broth or soup isn't the plain food on its own: "Jellied bean curd in soy broth" (175 g, half of it
    /// broth) was counted as 175 g of soft tofu, 12.5 g protein where the AI's 7 fit (28 Nov).
    static func inLiquid(_ said: String, _ entry: String) -> Bool {
        let s = said.lowercased(), e = entry.lowercased()
        return s.range(of: #"\b(in|with)\b[^,]*\b(broth|soup|syrup)\b"#, options: .regularExpression) != nil
            && e.range(of: #"\b(broth|soup|syrup|stew)\b"#, options: .regularExpression) == nil
    }

    /// A food asked for as lean that the table's entry isn't (19 Nov: "Greek yoghurt, non-fat" took the ~10% fat Greek
    /// yoghurt's numbers, 157 kcal and 12 g fat for 120 g; the table has no non-fat Greek). With no lean entry to be
    /// had, the part keeps its own numbers rather than a full-fat food's. `fat100`, when known, also rules out a "no
    /// fat" food with more than 1.5 g in 100 g.
    static func fatClash(_ asked: String, _ entry: String, fat100: Double? = nil) -> Bool {
        let a = asked.lowercased(), e = entry.lowercased()
        let none = a.range(of: #"non[- ]?fat|fat[- ]free|no fat|zero fat|\b0\s?%|\bskim(med)?\b"#, options: .regularExpression) != nil
        let lean = none || a.range(of: #"\blow[- ]fat|\breduced[- ]fat|\blite\b|\blight(er)?\b"#, options: .regularExpression) != nil
        guard lean else { return false }
        if e.range(of: #"regular fat|high fat|full fat|full cream|whole milk|~\s?\d{2}\s?% fat|>\s?\d+\s?% fat"#, options: .regularExpression) != nil { return true }
        if none, let f = fat100, f > 1.5 { return true }
        return false
    }

    /// An entry that's another dish from the one named, or a leaner cut of it (the owner's receipt, 22 Nov: rib skewers
    /// counted as lean lamb fillet, roasted tofu as ravioli filled with it, tofu skin and bean curd rolls as fried tofu,
    /// a yam starch sheet as rice noodles). The part keeps its own numbers.
    static func differentDish(_ said: String, _ entry: String) -> Bool {
        let s: String = said.lowercased(), e: String = entry.lowercased()
        func has(_ t: String, _ p: String) -> Bool { t.range(of: p, options: .regularExpression) != nil }
        if inLiquid(said, entry) || sweetClash(part: said, entry: entry) { return true }
        // another form or flavour of the food, from any table or the food database: a toasted slice for "Bread, sesame
        // swirl dough", raw cookie dough for a baked cookie, a chocolate croissant for an almond one (6 Dec; see
        // FoodTable.changesFood)
        if FoodTable.changesFood(entry, said: said) { return true }
        let fattyCut: Bool = has(s, #"\b(skewers?|ribs?|belly|brisket|chops?)\b"#)
        let saidLean: Bool = has(s, #"\b(lean|fillet|breast|tenderloin|trimmed)\b"#)
        if fattyCut && !saidLean && has(e, #"\blean\b(?! and fat)|\b(fillet|tenderloin)\b"#) { return true }
        for pasta in ["ravioli", "tortellini", "cannelloni"] where e.contains(pasta) && !s.contains(pasta) { return true }
        let tofuDish: Bool = has(s, #"\b(tofu skins?|yuba|stinky tofu|bean ?curd (skins?|rolls?|sheets?|and))\b"#)
        if tofuDish && !has(e, #"\b(skins?|yuba|stinky)\b"#) { return true }
        let starchSheet: Bool = has(s, #"\byam (pasta|noodles?)\b|\bstarch (noodle )?(sheets?|noodles?)\b|\bsweet potato starch\b"#)
        if starchSheet && !has(e, #"\b(starch|glass|cellophane)\b"#) { return true }
        // a made dish isn't the plain food it's made of: "Chicken, shredded, poached" was counted as "Chicken burger,
        // homemade" (4.9 g protein in 40 g where the AI's 11.5 fit, 26 Nov). Only when they didn't say that dish. A souvlaki,
        // skewer, gyros, shawarma or doner is a kebab ("Lamb souvlaki" stays "Lamb, kebab, marinated…": the receipt test)
        // kaya is coconut, egg and sugar, not a milk custard: "Pandan kaya custard" was counted as plain custard,
        // 156 kcal/100 g where kaya is about 250 (29 Nov). Any other entry is passed over for the app's own Kaya.
        if has(s, #"\b(kaya|srikaya|sangkaya)\b"#) && !has(e, #"\b(kaya|srikaya|sangkaya|coconut jam)\b"#) { return true }
        let skewered: Bool = has(s, #"\b(souvlaki|skewers?|shish|gyros?|doner|döner|shawarma|yakitori|satay)\b"#)
        for dish in ["burger", "sandwich", "wrap", "pie", "nugget", "schnitzel", "patty", "patties", "pizza", "lasagne", "lasagna",
                     "kebab", "taco", "burrito", "dumpling", "pasty", "quiche", "risotto", "sushi", "rissole", "meatball",
                     "croquette", "fritter", "sausage roll", "spring roll"]
        where has(e, "\\b" + dish + "s?\\b") && !has(s, "\\b" + dish + "s?\\b") && !(dish == "kebab" && skewered) { return true }
        return false
    }

    /// A dish that says protein on the name should have some: at least a fifth of its calories.
    static func protein(promisedBy dish: String, in items: [JSON]) -> String? {
        let kcal = items.reduce(0) { $0 + (num($1["kcal"]) ?? 0) }, p = items.reduce(0) { $0 + (num($1["protein_g"]) ?? 0) }
        guard dish.lowercased().contains("protein"), kcal > 0, p * 4 / kcal < 0.2 else { return nil }
        return "This is called \(dish) but only \(Int((p * 4 / kcal * 100).rounded()))% of its calories are protein."
    }

    /// A whole recipe version's ingredients checked: the numbers put right, what's still odd flagged, and a note of how many changed.
    static func checked(_ ingredients: [JSON]) -> (items: [JSON], flags: [String]) {
        var flags: [String] = [], changed = 0
        let items = ingredients.map { g0 -> JSON in
            let fry = absorbed(g0), table = corrected(fry.item)
            var x = table.item
            if fry.changed || table.changed { changed += 1 }
            let p = num(x["protein_g"]).map { Sanity.protein(name: str(x["name"]), grams: num(x["grams"]), p: $0) }
            if let p { x["protein_g"] = p }
            // the table's own numbers don't need the kind-of-food ranges, and a bone-in weight would look wrong against them
            let r = Sanity.check(name: str(x["name"]), grams: match(str(x["name"])) == nil ? num(x["grams"]) : nil, kcal: num(x["kcal"]) ?? 0, p: p, c: num(x["carbs_g"]), f: num(x["fat_g"]))
            x["kcal"] = r.kcal
            flags += r.flags
            return x
        }
        if changed > 0 { flags.insert("\(changed) ingredient\(changed == 1 ? "'s numbers" : "s' numbers") corrected from checked reference values.", at: 0) }
        return (items, flags)
    }
}
