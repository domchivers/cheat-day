import Foundation

/// A pack scanned into the chat (16 Dec, design/chat-barcode-2-mockup.png): it joins the message being typed, the way a
/// photo does, instead of being logged on its own. The assistant gets the pack's numbers with the words, and whatever it
/// answers, the pack's own part is worked out again here from those numbers, so it's never a guess or a food table's.
/// A scan is the food OpenFoodFacts.item makes: name, brand, kcalPer100, p100, servingSize…
enum ChatScan {
    /// "Chobani Greek Yogurt Plain": the brand first, once, when the name doesn't say it.
    static func name(_ b: JSON) -> String {
        let brand = (str(b["brand"]).components(separatedBy: ",").first ?? "").trimmingCharacters(in: .whitespaces)
        let own = str(b["name"]).trimmingCharacters(in: .whitespaces)
        if own.isEmpty { return brand.isEmpty ? "Scanned food" : brand }
        return brand.isEmpty || own.lowercased().contains(brand.lowercased()) ? own : "\(brand) \(own)"
    }

    private static func unit(_ b: JSON) -> String { str(b["unit"]) == "ml" ? "ml" : "g" }

    /// Under its name, over the box: "per 100 g · 56 kcal · P 10 · C 3.9 · F 0.2".
    static func line(_ b: JSON) -> String {
        guard let k = FoodMath.kcalPer100(b) else { return "a serving · \(Fmt.int(pos(b["kcalPerServing"]) ?? 0)) kcal" }
        var out = "per 100 \(unit(b)) · \(Fmt.int(k)) kcal"
        if let p = num(b["p100"]) { out += " · P \(Fmt.one(p)) · C \(Fmt.one(num(b["c100"]) ?? 0)) · F \(Fmt.one(num(b["f100"]) ?? 0))" }
        return out
    }

    private static func facts(_ b: JSON) -> String {
        var out = "\(name(b)): "
        if let k = FoodMath.kcalPer100(b) {
            out += "per 100 \(unit(b)) \(Fmt.int(k)) kcal"
            if let p = num(b["p100"]) { out += ", \(Fmt.one(p)) g protein, \(Fmt.one(num(b["c100"]) ?? 0)) g carbs, \(Fmt.one(num(b["f100"]) ?? 0)) g fat" }
        } else {
            out += "\(Fmt.int(pos(b["kcalPerServing"]) ?? 0)) kcal a serving"
        }
        if let s = pos(b["servingSize"]) {
            let one = str(b["unitLabel"])
            out += "; one \(one.isEmpty ? "serving" : one) is \(Fmt.one(s)) \(unit(b))"
        }
        if let w = pos(b["packSize"]) { out += "; the whole pack is \(Fmt.int(w)) \(unit(b))" }
        return out
    }

    /// With the message it was scanned into: what was scanned and how to count it. Sent only when something was.
    static func prompt(_ scans: [JSON]) -> String {
        guard !scans.isEmpty else { return "" }
        let it: String = scans.count == 1 ? "a pack" : "\(scans.count) packs"
        return """
        They scanned \(it) into this message, so "this", "it", "these" or an amount with no food named ("170 g of", "2 slices") is the pack:
        \(scans.map { "- " + facts($0) }.joined(separator: "\n"))
        Count a scanned pack from those numbers exactly, for the amount they had, as one part with its name written just as it is here and numbers_from label: never split into ingredients, guessed, looked up, or given a food table's numbers. If it's eaten at another weight than the pack's (pasta or rice weighed cooked), work from the dry or raw amount and say so. Anything else they mention is counted as usual and goes on the same card. No amount said for the pack: use one serving (100 g when none is given) and say that's what you used. A question about it (does it fit, how much can I have, what goes with it) is answered from those numbers too.

        """
    }

    /// The message as the assistant reads it back later in the chat.
    static func said(_ t: Assistant.Turn) -> String {
        t.scans.isEmpty ? t.text : "\(t.text) [they scanned: \(t.scans.map { facts($0) }.joined(separator: " | ")). Numbers they give for it themselves beat these]"
    }

    static func all(_ turns: [Assistant.Turn]) -> [JSON] { turns.reversed().flatMap { (t: Assistant.Turn) -> [JSON] in t.scans } }

    // MARK: its part, from its own numbers

    private static func words(_ s: String) -> Set<String> {
        Set(FoodTable.words(s.lowercased().replacingOccurrences(of: "yoghurt", with: "yogurt")))
    }
    private static func same(_ a: String, _ b: String) -> Bool {
        a.trimmingCharacters(in: .whitespaces).lowercased() == b.trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// How far a part's calories per gram are from a pack's, as a share of the pack's.
    private static func gap(_ p: JSON, _ b: JSON) -> Double {
        guard let g = pos(p["grams"]), let k = num(p["kcal"]), let per = FoodMath.kcalPer100(b), per > 0 else { return 9 }
        return abs(k / g * 100 - per) / per
    }

    /// The scanned pack a part is: named as it, or, of a part the assistant says is from a label, sharing its words.
    static func pack(for p: JSON, in scans: [JSON]) -> JSON? {
        let said = str(p["name"])
        if let b = scans.first(where: { same(name($0), said) }) { return b }
        let w = words(said)
        guard !w.isEmpty else { return nil }
        if let b = scans.first(where: { words(name($0)) == w }) { return b }
        // the pack's whole name and a little more ("Chobani Greek Yogurt Plain, 1 pot")
        let longer = scans.filter { (b: JSON) -> Bool in let n = words(name(b)); return n.count >= 2 && n.isSubset(of: w) }
        if let b = longer.max(by: { words(name($0)).count < words(name($1)).count }) { return b }
        guard str(p["numbers_from"]) == "label" else { return nil }
        // a shorter name for it ("Greek yogurt"), the one its numbers are nearest when two packs fit
        let near = scans.filter { (b: JSON) -> Bool in
            let n = words(name(b))
            return (w.count >= 2 && w.isSubset(of: n)) || (!n.isDisjoint(with: w) && gap(p, b) <= 0.04)
        }
        return near.min { gap(p, $0) < gap(p, $1) }
    }

    /// The part with the pack's numbers for its grams. Cooked from the pack (100 g of dry pasta, now 240 g), the
    /// assistant's working stands: the pack's numbers are for what's in it.
    static func counted(_ p: JSON, _ scans: [JSON], stated: [Double] = []) -> JSON {
        guard let b = pack(for: p, in: scans) else { return p }
        // "the pack really says 60 kcal": theirs, since barcode entries are typed in by volunteers
        // (the careful model marks those "label" too, so a figure they typed that the part now runs at counts as theirs)
        if gap(p, b) > 0.03 {
            if str(p["numbers_from"]) == "them" { return p }
            if let g = pos(p["grams"]), let k = pos(p["kcal"]), stated.contains(where: { abs(k / g * 100 - $0) <= 0.02 * $0 }) {
                var x = p
                x["numbers_from"] = "them"; x["scanned"] = true
                return x
            }
        }
        var x = p
        x["numbers_from"] = "label"; x["scanned"] = true; x["match"] = name(b)
        guard let g = pos(p["grams"]), let per = FoodMath.kcalPer100(b) else { return x }
        if Assistant.cooking(p) == true, gap(p, b) > 0.1 { return x }
        x["kcal"] = (g * per / 100).rounded()
        if let pr = num(b["p100"]) {
            x["protein_g"] = g * pr / 100; x["carbs_g"] = g * (num(b["c100"]) ?? 0) / 100; x["fat_g"] = g * (num(b["f100"]) ?? 0) / 100
        }
        return x
    }

    /// An answer's card and changes, every scanned pack in them at its own numbers.
    static func counted(answer a: JSON, _ scans: [JSON], said: [String] = []) -> JSON {
        guard !scans.isEmpty else { return a }
        let stated: [Double] = said.flatMap { Assistant.statedKcal($0) }
        var out = a
        if var e = a["estimate"] as? JSON {
            e["parts"] = list(e["parts"]).map { (p: JSON) -> JSON in counted(p, scans, stated: stated) }
            out["estimate"] = e
        }
        if var ed = a["edit"] as? JSON {
            ed["actions"] = list(ed["actions"]).map { (x: JSON) -> JSON in ["add", "update"].contains(str(x["action"])) ? counted(x, scans, stated: stated) : x }
            out["edit"] = ed
        }
        return out
    }

    /// A recipe's ingredients the same way, the numbers only.
    static func recipe(_ ingredients: [JSON], _ scans: [JSON]) -> [JSON] {
        guard !scans.isEmpty else { return ingredients }
        return ingredients.map { (i: JSON) -> JSON in
            let c = counted(i, scans)
            guard c["scanned"] != nil else { return i }
            var x = i
            for k in ["kcal", "protein_g", "carbs_g", "fat_g"] { x[k] = c[k] }
            return x
        }
    }

    // MARK: sent with no words

    /// Packs sent on their own: a serving of each, worked out here with no waiting. Nil when one has no weight to count by
    /// (only "a serving is 120 kcal"), which the assistant answers.
    static func card(_ scans: [JSON]) -> JSON? {
        guard !scans.isEmpty, scans.allSatisfy({ FoodMath.kcalPer100($0) != nil }) else { return nil }
        let parts = scans.map { (b: JSON) -> JSON in
            let blank: JSON = ["name": name(b), "grams": pos(b["servingSize"]) ?? 100, "kcal": 0, "protein_g": 0, "carbs_g": 0, "fat_g": 0]
            var p = counted(blank, [b])
            p["src"] = "label"
            return p
        }
        func sum(_ k: String) -> Double { parts.reduce(0) { $0 + (num($1[k]) ?? 0) } }
        let grams = sum("grams").rounded()
        let drink: Bool = scans.allSatisfy { unit($0) == "ml" }
        let e: JSON = ["name": scans.map { name($0) }.joined(separator: " + "), "portion_g": grams, "pctBase": grams, "unit": drink ? "ml" : "g", "notes": "", "parts": parts,
                       "kcal_total": sum("kcal").rounded(), "protein_g": sum("protein_g"), "carbs_g": sum("carbs_g"), "fat_g": sum("fat_g")]
        let reply: String
        if scans.count > 1 { reply = "Here's a serving of each, from their labels. Change any amount on the card, or tell me how much you had." }
        else if let s = pos(scans[0]["servingSize"]) {
            let one = str(scans[0]["unitLabel"])
            reply = "That's one \(one.isEmpty ? "serving" : one) (\(Fmt.one(s)) \(unit(scans[0]))), from its label. Change the amount on the card, or tell me how much you had."
        } else { reply = "Its label doesn't give a serving, so that's 100 \(unit(scans[0])). Change the amount on the card, or tell me how much you had." }
        return ["kind": "estimate", "estimate": e, "reply": reply, "scaled": true]   // its numbers are the label's: nothing to check
    }
}
