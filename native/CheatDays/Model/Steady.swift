import Foundation

/// Keeping a photo estimate steady over a conversation. Amor Roma's tiramisu went 170 g, 75 g, 120 g and 70 g over four
/// messages about the same two photos, and the 150 g box weight they gave was put aside for a guess from a hand in the
/// photo. Each part keeps the range of grams it could be (the AI writes it in the part's size: "range 60–120 g"); a
/// follow-up can only narrow it, a weight or count they give fixes it, and asking again with nothing new changes nothing.
extension Assistant {
    /// How far either side of a weight they gave the part may later move.
    static let lockedSlack = 0.1

    /// The range written in a part's size ("range 60–120 g; 10 × ~8 g pieces, against the saucer"), or nil.
    static func range(inSize size: String) -> (low: Double, high: Double)? {
        let pattern = #"range\s*(?:of\s*)?(?:about\s*|~\s*)?(\d+(?:\.\d+)?)\s*(?:g\s*)?(?:–|-|—|to)\s*(\d+(?:\.\d+)?)\s*g\b"#
        guard let rx = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let m = rx.firstMatch(in: size, range: NSRange(size.startIndex..., in: size)),
              let a = Range(m.range(at: 1), in: size).flatMap({ Double(size[$0]) }),
              let b = Range(m.range(at: 2), in: size).flatMap({ Double(size[$0]) }), a > 0, b >= a else { return nil }
        return (a, b)
    }

    /// How much of it was theirs, without a figure: "around half", "for myself", "we shared it".
    static func saysShare(_ said: String) -> Bool {
        let shares = #"\b(half|halves|halved|a third|two thirds|a quarter(?! pounder)|three quarters|shared|sharing|split|for myself|to myself)\b"#
        return said.lowercased().range(of: shares, options: .regularExpression) != nil
    }

    /// The share is of the whole order, not one dish.
    static func saysEverything(_ said: String) -> Bool {
        let all = #"\b(everything|the rest|all of (it|them)|each|the lot|whole (thing|order|table))\b"#
        return said.lowercased().range(of: all, options: .regularExpression) != nil
    }

    /// A weight or a count in what they said ("box was around 150 g", "I had 10", "6 pieces"): numbers that outrank
    /// anything judged from a photo. A size ("pieces about 1.5 cm") isn't one: it narrows the range, it doesn't fix it.
    static func givesAmount(_ said: String) -> Bool {
        let t = said.lowercased()
        let patterns = [#"\d+(\.\d+)?\s*(g|gm|gms|grams?|kg|kilos?|ml|millilitres?|milliliters?|oz|ounces?)\b"#,
                        #"\d+\s*(pieces?|pcs|bites?|balls?|squares?|slices?|cubes?|of them|out of)\b"#,
                        #"\b(had|ate|eaten|eat|have|having|only|just)\s+(about\s+|around\s+|like\s+)?\d+\b"#]
        return patterns.contains { t.range(of: $0, options: .regularExpression) != nil }
    }

    /// Asking again with nothing new ("check again", "are you sure?", "recheck"): the estimate stays as it was.
    static func asksAgainOnly(_ said: String) -> Bool {
        let t = said.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard t.count <= 40, t.range(of: #"\d"#, options: .regularExpression) == nil else { return false }
        return t.range(of: #"^(can you |could you |please |pls |hmm |um )?(re-?check|check( it| that| this)? again|double.?check( it| that| this)?|are you sure|look again|try again|again)( please| pls)?$"#,
                       options: .regularExpression) != nil
    }

    /// A food's size in metres ("pieces about 1.5 m"): almost certainly cm. The size they meant, as a question, or nil.
    static func unitQuestion(_ said: String) -> String? {
        let t = said.lowercased()
        guard let r = t.range(of: #"(\d+(\.\d+)?)\s?(m|metres?|meters?)\b"#, options: .regularExpression) else { return nil }
        let figure = String(t[r]).prefix { $0.isNumber || $0 == "." }
        guard let v = Double(figure), v > 0, v < 10 else { return nil }
        return "Did you mean \(figure) cm?"
    }

    /// The foods on a card worth asking the weight or count of ("Know how much?"): judged from the photo, not from a
    /// label, their numbers, a brand or a shop's; not given in their message (locked); not a small extra (oil, a
    /// sauce); 60 kcal or more; the two with the most calories. The same two whatever's been typed since, so the box
    /// never brings in another food; one weighed (not counted) has its number and leaves it. Weighed plates: a real
    /// weight cuts a photo estimate's error by about half, where no wording, model or table did (Nov 2026).
    static func worthWeighing(_ e: JSON) -> [Int] {
        let parts = CheatDays.list(e["parts"])
        // whole words: "boiled" has "oil" in it, and the rice was taken for an extra
        let minor: Set<String> = ["oil", "butter", "sauce", "dressing", "mayo", "mayonnaise", "aioli", "gravy", "dip", "seasoning", "salt", "sugar", "honey", "syrup", "spread", "glaze"]
        let asked = parts.indices.filter { i in
            let p = parts[i], n = Set(FoodTable.words(str(p["name"])))
            return !["label", "them", "web"].contains(str(p["src"])) && !["label", "them", "brand"].contains(str(p["numbers_from"]))
                && (p["locked"] as? Bool != true || p["weighed"] != nil) && (num(p["kcal"]) ?? 0) >= 60 && pos(p["grams"]) != nil
                && n.isDisjoint(with: minor)
                // weighed raw ("Chicken breast, cooked, from 147 g raw"): its numbers are the raw weight's, whatever it
                // weighs cooked, so weighing it again changes nothing (it asked, 18 Nov)
                && Sanity.rawWeight(str(p["name"])) == nil
        }.sorted { (num(parts[$0]["kcal"]) ?? 0) > (num(parts[$1]["kcal"]) ?? 0) }.prefix(2)
        return asked.filter { str(parts[$0]["weighed"]) != "weighed" }.sorted()
    }

    /// A count in a part's size ("8 × ~25 g", "range 150–200 g; 10 × ~17 g pieces"): how many and the weight of one.
    static func pieces(_ size: String) -> (n: Int, each: Double)? {
        guard let rx = try? NSRegularExpression(pattern: #"(\d+)\s*[×x]\s*~?\s*(\d+(?:\.\d+)?)\s*g\b"#),
              let m = rx.firstMatch(in: size, range: NSRange(size.startIndex..., in: size)),
              let a = Range(m.range(at: 1), in: size).flatMap({ Int(size[$0]) }),
              let b = Range(m.range(at: 2), in: size).flatMap({ Double(size[$0]) }), a > 0, b > 0 else { return nil }
        return (a, b)
    }

    /// The calories the plate could really be, from each part's range of grams (a weighed part's is tight), or nil
    /// when no part has a range or it's too narrow to be worth saying.
    static func kcalRange(_ e: JSON) -> (low: Double, high: Double)? {
        var lo = 0.0, hi = 0.0, any = false
        for p in CheatDays.list(e["parts"]) {
            let k = num(p["kcal"]) ?? 0
            // A weight they gave, or one off their scale, is the weight: its 10% slack is only how far a later message
            // may move it, not doubt. Counted in the range, every part given in grams still read "Could be 280–350 kcal"
            // (24 Nov). A part sharing out a scale's total is still a guess at its share, so it keeps its range.
            let theirs: Bool = p["locked"] as? Bool == true && str(p["weighed"]) != "share"
            if !theirs, let g = pos(p["grams"]), let l = pos(p["low"]), let h = pos(p["high"]), h > l {
                lo += min(k, k * l / g); hi += max(k, k * h / g); any = true
            } else { lo += k; hi += k }
        }
        guard any, hi - lo >= 20 else { return nil }
        return ((lo / 10).rounded() * 10, (hi / 10).rounded() * 10)
    }

    /// The whole plate's weight from their scale, sent with the photo ("Dinner · weighed 520 g in total"), or nil.
    static func weighedTotal(_ said: String) -> Double? { firstGrams(#"weighed\s+(\d+(?:\.\d+)?)\s*g\s+in\s+total"#, said) }

    /// A kitchen scale's display read from the photo: the reply says "I read 520 g off your scale", or nil.
    static func scaleRead(_ reply: String) -> Double? { firstGrams(#"read\s+(?:about\s+)?(\d+(?:\.\d+)?)\s*g\s+off\s+(?:your|the)\s+(?:kitchen\s+)?scale"#, reply) }

    private static func firstGrams(_ pattern: String, _ s: String) -> Double? {
        guard let rx = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let m = rx.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              let v = Range(m.range(at: 1), in: s).flatMap({ Double(s[$0]) }), v >= 10, v <= 5000 else { return nil }
        return v
    }

    /// The parts held to the weight on their scale: those judged by eye share it out (the AI's split kept, only
    /// brought to the total), and each is fixed there, give or take a little, through every follow-up. A part from a
    /// label, their numbers or a brand keeps its own weight and comes off the total first (a can beside the plate).
    /// Weighed plates: a real weight cuts a photo estimate's error by about half (Nov 2026).
    static func totalled(_ e: JSON, _ total: Double, from: String) -> JSON {
        var parts = CheatDays.list(e["parts"])
        func fixed(_ p: JSON) -> Bool {
            ["label", "them", "brand"].contains(str(p["numbers_from"])) || ["label", "them", "web"].contains(str(p["src"])) || str(p["weighed"]) == "weighed"
                // a weight they typed for one part ("150 g chicken, rest rice · weighed 520 g") isn't shared out again
                || (p["locked"] as? Bool == true && str(p["weighed"]) != "share")
        }
        let share = parts.indices.filter { !fixed(parts[$0]) && pos(parts[$0]["grams"]) != nil }
        guard !share.isEmpty else { return e }
        let own = parts.indices.filter { !share.contains($0) }.reduce(0.0) { $0 + (num(parts[$1]["grams"]) ?? 0) }
        let target = total - own > total * 0.3 ? total - own : total
        let now = share.reduce(0.0) { $0 + (num(parts[$1]["grams"]) ?? 0) }
        let f = target / now
        for i in share {
            var p = abs(f - 1) < 0.005 ? parts[i] : regrammed(parts[i], to: (num(parts[i]["grams"]) ?? 0) * f)
            let g = num(p["grams"]) ?? 0
            p["low"] = (g * (1 - lockedSlack)).rounded(); p["high"] = (g * (1 + lockedSlack)).rounded()
            p["locked"] = true; p["weighed"] = "share"
            parts[i] = p
        }
        var out = e
        out["parts"] = parts
        func sum(_ k: String) -> Double { parts.reduce(0) { $0 + (num($1[k]) ?? 0) } }
        out["kcal_total"] = sum("kcal").rounded(); out["protein_g"] = sum("protein_g"); out["carbs_g"] = sum("carbs_g"); out["fat_g"] = sum("fat_g")
        out["portion_g"] = sum("grams").rounded()
        out["weighedTotal"] = total.rounded(); out["weighedFrom"] = from
        return out
    }

    /// One shared part weighed by itself: the rest of the scale's total goes to the other shared parts, in the
    /// proportions they had.
    static func reshared(_ e: JSON, weighed i: Int) -> JSON {
        guard let total = pos(e["weighedTotal"]) else { return e }
        var parts = CheatDays.list(e["parts"])
        let share = parts.indices.filter { $0 != i && str(parts[$0]["weighed"]) == "share" }
        let own = parts.indices.filter { !share.contains($0) }.reduce(0.0) { $0 + (num(parts[$1]["grams"]) ?? 0) }
        let now = share.reduce(0.0) { $0 + (num(parts[$1]["grams"]) ?? 0) }
        guard !share.isEmpty, now > 0, total - own > 0 else { return e }
        let f = (total - own) / now
        for j in share {
            var p = regrammed(parts[j], to: (num(parts[j]["grams"]) ?? 0) * f)
            let g = num(p["grams"]) ?? 0
            p["low"] = (g * (1 - lockedSlack)).rounded(); p["high"] = (g * (1 + lockedSlack)).rounded()
            parts[j] = p
        }
        var out = e
        out["parts"] = parts
        return out
    }

    /// A part at other grams, its numbers scaled with it.
    private static func regrammed(_ p: JSON, to g: Double) -> JSON {
        guard let was = pos(p["grams"]), abs(was - g) >= 0.05 else { return p }
        let f = g / was
        var x = p
        x["grams"] = g < 10 ? (g * 10).rounded() / 10 : g.rounded()   // a sauce's 3.8 g stays 3.8, not 4
        x["kcal"] = ((num(p["kcal"]) ?? 0) * f).rounded()
        for k in ["protein_g", "carbs_g", "fat_g"] { if let v = num(p[k]) { x[k] = v * f } }
        return x
    }

    /// Whether a message says how much of the last card was theirs, read by the quick model: no list of words covers the
    /// ways people say it. Only asked when the card is about to be put back to their earlier amounts, so it's rare. Its
    /// own question, not one more for the router: there it turned "I'd like the burger from Gami" from choose into log,
    /// 12 times of 12 (tools/ai-test/share-check.js has the cases for this one).
    @MainActor
    static func theirShare(_ said: String, card: JSON) async -> Bool {
        let schema: JSON = ["type": "object", "required": ["share"], "properties": ["share": ["type": "boolean"] as JSON] as JSON]
        let names: [String] = CheatDays.list(card["parts"]).map { str($0["name"]) }
        let ask: String = shareAsk(said, card: str(card["name"]), parts: names.joined(separator: ", "))
        return await Gemini.askClaude("quick", schema: schema, parts: [["text": ask]])?["share"] as? Bool == true
    }
    static func shareAsk(_ said: String, card: String, parts: String) -> String {
        """
        In a food diary app, the last card worked out this food: \(card) (\(parts)). Their next message: "\(said)"
        share: true when the message says how much of that food was theirs or is to be counted, however they put it ("1 of the servings", "just my portion", "only ate one of the three", "we split it 4 ways", "make it two serves", "I finished the lot after all"), or how many people or meals it was shared between, or how much was left, kept or someone else's. A bare amount of servings is true. false when it does anything else: names a new food, gives one part's weight, says what kind it was or what's in it, says how to size or check it, or asks a question.
        """
    }

    /// Every part smaller (or bigger) by the same amount: a share of the card, worked out, not the AI sizing it afresh,
    /// which never moves them all alike. How much of the old card the new one is, or nil. Parts under 10 g are left out of
    /// the sum (4 g of mint at a third is 1.3 g, or 1); more than half of the rest, two at least, must agree within 3%.
    /// `all`: every one of them did.
    static func inStep(_ pairs: [(was: Double, now: Double)]) -> (share: Double, all: Bool)? {
        let big = pairs.filter { $0.was >= 10 && $0.now > 0 }
        guard big.count >= 2 else { return nil }
        let ratios: [Double] = big.map { $0.now / $0.was }.sorted()
        let f: Double = ratios[ratios.count / 2]
        guard f < 0.9 || f > 1.1 else { return nil }
        let agree = big.filter { abs($0.now - $0.was * f) <= max(0.6, $0.was * f * 0.03) }.count
        return agree >= 2 && agree * 2 > big.count ? (f, agree == big.count) : nil
    }

    /// The estimate held to what came before: each part's range kept (narrowed when the new one fits inside it), a
    /// locked part left where their numbers put it, a part that's moved outside its range with nothing new from them put
    /// back at the nearest end, and nothing moved at all when they only asked again. What was held, in words for the reply.
    /// `share`: their message was read as how much of it was theirs ("1 of the servings"), however they put it (theirShare).
    static func held(_ e: JSON, before: JSON?, said: String, share: Bool = false) -> (estimate: JSON, notes: [String]) {
        let old = CheatDays.list(before?["parts"])
        let saysAmount = givesAmount(said), again = asksAgainOnly(said)
        let saidWords = Set(FoodTable.words(said).filter { $0.count >= 4 })
        var notes: [String] = [], changed = false
        var kept: [(label: String, grams: Double)] = []   // weights they gave, put back
        // a card they'd set to a percentage: how much bigger the full one is
        let fullF: Double? = {
            guard let b = pos(before?["pctBase"]), let n = pos(before?["portion_g"]), abs(b - n) > max(1, b * 0.01) else { return nil }
            return b / n
        }()
        // Each earlier part answers to one new part at most: the one of the same name, else one that sounds like it.
        // A plate's lamb gyros and chicken gyros were both held to the one "gyros meat" of the card before, each put at
        // its 160 g, and the plate came out with 320 g of meat where the look had said 260.
        let news = CheatDays.list(e["parts"])
        // Which parts the weight or count is for: a part named in a clause with a figure in it ("I had 2 dumplings and
        // the rice" is for the dumplings, not the rice, which was locked too). When no part is named ("the box was
        // around 150 g"), it's for the parts that moved.
        let clauses = said.lowercased().components(separatedBy: CharacterSet(charactersIn: ",.;!?\n"))
            .flatMap { $0.components(separatedBy: " and ") }
            .filter { $0.range(of: #"\d"#, options: .regularExpression) != nil }
            .map { FoodTable.words($0).filter { $0.count >= 4 } }
        func given(_ p: JSON) -> Bool {
            let w = FoodTable.words(str(p["name"])).filter { $0.count >= 4 }
            return clauses.contains { c in c.contains { a in w.contains { $0.hasPrefix(a) || a.hasPrefix($0) } } }
        }
        let anyGiven = saysAmount && news.contains(where: given)
        // "everything else around half": their share, so under the range the full order had. It's every part's when they
        // say everything or name none, else the parts they name ("half the noodles").
        let sharing: Bool = (share || saysShare(said)) && !again
        func inWords(_ p: JSON) -> Bool {
            let w: [String] = FoodTable.words(str(p["name"])).filter { (x: String) -> Bool in x.count >= 4 }
            return saidWords.contains { (a: String) -> Bool in w.contains { (x: String) -> Bool in x.hasPrefix(a) || a.hasPrefix(x) } }
        }
        let shareOfAll: Bool = sharing && (saysEverything(said) || !news.contains(where: inWords))
        var taken = Set<Int>(), match: [Int: JSON] = [:]
        for (i, p) in news.enumerated() {
            let n = str(p["name"]).lowercased()
            if let j = old.indices.first(where: { !taken.contains($0) && str(old[$0]["name"]).lowercased() == n }) { taken.insert(j); match[i] = old[j] }
        }
        for (i, p) in news.enumerated() where match[i] == nil {
            let words = Set(FoodTable.words(str(p["name"])))
            let meats = proteins(str(p["name"]))
            if let j = old.indices.first(where: { !taken.contains($0) && soundsLike(str(old[$0]["name"]), words) && proteins(str(old[$0]["name"])) == meats }) { taken.insert(j); match[i] = old[j] }
        }
        // "1 of the servings" (17 Dec): the AI cut all nine parts to a third, and eight went back to the full batch because
        // the message wasn't one of the share words. All in step is a share, whatever they said. Bigger in step only counts
        // when they said so: after a third, the whole batch coming back by itself is a slip.
        let step: (share: Double, all: Bool)? = {
            guard !again else { return nil }
            let pairs: [(was: Double, now: Double)] = news.indices.compactMap { (i: Int) -> (was: Double, now: Double)? in
                guard let w = match[i].flatMap({ pos($0["grams"]) }), let g = pos(news[i]["grams"]) else { return nil }
                return (w, g)
            }
            guard let s = inStep(pairs), s.share < 1 || sharing else { return nil }
            // back to the full card from one they'd set to a percentage: dealt with below
            if !sharing, let k = fullF, abs(s.share - k) <= k * 0.03 { return nil }
            return s
        }()
        let parts = news.enumerated().map { i, p0 -> JSON in
            var p = p0
            let g = pos(p["grams"]) ?? 0
            let fresh = range(inSize: str(p["size"]))
            let was = match[i]
            let wasG = was.flatMap { pos($0["grams"]) }
            let wasRange: (low: Double, high: Double)? = was.flatMap { w in
                guard let lo = pos(w["low"]), let hi = pos(w["high"]) else { return nil }
                return (lo, hi)
            }
            // a weight they set on the card (typed in, a half, a smaller share) sits outside the range the photo gave:
            // it's theirs, and a follow-up mustn't put it back inside ("half", then "it was the dense kind", put the
            // tiramisu back up from 40 g to 60)
            // (or marked as typed in, when it sits inside the range: 598 g on a 605 g pack went back to the label's 605, 9 Dec)
            let setByThem = (wasG.map { w in wasRange.map { w < $0.low - 0.5 || w > $0.high + 0.5 } ?? false } ?? false) || was?["byHand"] as? Bool == true
            let locked = was?["locked"] as? Bool == true || setByThem
            let amount = anyGiven ? given(p) : saysAmount
            func keep(_ r: (low: Double, high: Double), locked l: Bool) { p["low"] = r.low.rounded(); p["high"] = r.high.rounded(); p["locked"] = l ? true : nil }
            let label = str(p["name"]).split(separator: ",").first.map { $0.lowercased() } ?? "it"

            // their weight or count: the part is fixed there, give or take a little, whatever the photo looked like
            if amount, g > 0, wasG.map({ abs($0 - g) >= 1 }) ?? !Set(FoodTable.words(str(p["name"]))).isDisjoint(with: saidWords) {
                keep((g * (1 - lockedSlack), g * (1 + lockedSlack)), locked: true)
                return p
            }
            guard let wasG else {   // new to this chat: the range it came with
                if let fresh { keep(fresh, locked: false) }
                return p
            }
            // the same share as the rest of the card: its range comes down with it, and a weight of theirs is still theirs
            // ("half the noodles" is the noodles', unless the whole card came down: "a third of the noodle salad")
            if let f = step?.share, g > 0, abs(g - wasG * f) <= max(1, wasG * f * 0.05), step?.all == true || !sharing || shareOfAll || inWords(p0) {
                if locked { keep((g * (1 - lockedSlack), g * (1 + lockedSlack)), locked: true) }
                else if let r = wasRange { keep((r.low * f, r.high * f), locked: false) }
                else if let fresh { keep(fresh, locked: false) }
                else { keep((g * (1 - lockedSlack), g * (1 + lockedSlack)), locked: true) }   // or it alone went back to the full batch next time
                if let w = was?["weighed"] { p["weighed"] = w }
                return p
            }
            if sharing && !amount && abs(wasG - g) >= 0.1 && g > 0 && (shareOfAll || inWords(p0)) {
                if locked { keep((g * (1 - lockedSlack), g * (1 + lockedSlack)), locked: true); return p }
                var about: (low: Double, high: Double) = (g * 0.8, g * 1.2)
                if let f = fresh, f.low <= g, f.high >= g { about = f }
                keep(about, locked: false)
                return p
            }
            // nothing new from them: as it was
            if again || (locked && !amount) {
                // asked for in full again ("give me the full original one" after 66%): the full grams are right, not a
                // drift to put back to the percentage they'd set
                if let k = fullF, abs(g - wasG * k) <= max(1, wasG * k * 0.03) {
                    keep((g * (1 - lockedSlack), g * (1 + lockedSlack)), locked: true)
                    return p
                }
                // A sauce's few grams count too: their 7.5 g of soy, 3.8 g of dark soy and 2.5 g of sesame oil came back as
                // 7, 3 and 2 on a follow-up, each under the 1 g this used to need (24 Nov). Put back without a word when
                // it's under a gram.
                let moved: Double = abs(wasG - g)
                if moved >= max(0.1, min(1, wasG * 0.02)) {
                    p = regrammed(p, to: wasG); changed = true
                    if moved >= 1 {
                        if setByThem { notes.append("I've kept the \(label) at the \(Fmt.int(wasG)) g you set.") }
                        else if locked { kept.append((label, wasG)) }
                        else { notes.append("Nothing new came in, so the \(label) stays at \(Fmt.int(wasG)) g.") }
                    }
                }
                if let w = was { for k in ["low", "high", "locked", "size", "weighed"] { p[k] = w[k] } }
                if setByThem { keep((wasG * (1 - lockedSlack), wasG * (1 + lockedSlack)), locked: true) }
                return p
            }
            // a new look: it can narrow the range, never leave it
            if let r = wasRange {
                var now = r
                if let fresh, fresh.low <= r.high, fresh.high >= r.low { now = (max(r.low, fresh.low), min(r.high, fresh.high)) }
                keep(now, locked: false)
                if !amount, g < r.low - 0.5 || g > r.high + 0.5 {
                    let to = min(max(g, r.low), r.high)
                    p = regrammed(p, to: to); changed = true
                    p["low"] = min(now.low, to.rounded()); p["high"] = max(now.high, to.rounded())
                    notes.append("That's outside the \(Fmt.int(r.low))–\(Fmt.int(r.high)) g I gave before, so I've kept the \(label) at \(Fmt.int(to)) g. Tell me its weight or how many pieces and I'll use that.")
                }
            } else if let fresh { keep(fresh, locked: false) }
            return p
        }
        // one line for them all: eight parts were eight sentences saying the same thing
        if kept.count == 1, let k = kept.first {
            notes.append("I've kept the \(k.label) at \(Fmt.int(k.grams)) g, the weight you gave.")
        } else if let last = kept.last {
            let names: [String] = kept.map { "\($0.label) (\(Fmt.int($0.grams)) g)" }
            notes.append("I've kept the weights you gave: \(names.dropLast().joined(separator: ", ")) and \(last.label) (\(Fmt.int(last.grams)) g).")
        }
        var out = e
        out["parts"] = parts
        // a plate off their scale: the total it was weighed at comes down with it
        if let s = step, s.all, let w = pos(before?["weighedTotal"]) {
            out["weighedTotal"] = (w * s.share).rounded(); out["weighedFrom"] = before?["weighedFrom"]
        }
        if changed {
            func sum(_ k: String) -> Double { parts.reduce(0) { $0 + (num($1[k]) ?? 0) } }
            out["kcal_total"] = sum("kcal").rounded(); out["protein_g"] = sum("protein_g"); out["carbs_g"] = sum("carbs_g"); out["fat_g"] = sum("fat_g")
            out["portion_g"] = sum("grams").rounded()
        }
        return (out, notes)
    }
}
