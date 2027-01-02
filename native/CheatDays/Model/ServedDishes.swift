import Foundation

/// How a dish comes when you order it (2 Jan): one usual serve, part by part, with its oil and sauce, from
/// Resources/served-dishes.json (tools/food-data/served-dishes.js). A bowl of biang biang noodles was sized from nothing
/// but its photo, and typed with no photo from whatever the model remembered. Handed to the assistant for the dishes
/// named in a message or seen in its photos.
enum ServedDishes {
    struct Dish { let name: String; let grams: Int; let kcal: Int; let protein: Int; let parts: String; let left: String; let names: [[String]] }

    /// Small words that don't say which dish it is.
    private static let small: Set<String> = ["with", "and", "in", "on", "of", "the", "a", "style"]

    static let all: [Dish] = {
        guard let url = Bundle.main.url(forResource: "served-dishes", withExtension: "json"), let d = try? Data(contentsOf: url),
              let rows = (try? JSONSerialization.jsonObject(with: d)) as? [JSON] else { return [] }
        return rows.map { (r: JSON) -> Dish in
            let called: [String] = [str(r["n"])] + (r["a"] as? [String] ?? [])
            return Dish(name: str(r["n"]), grams: Int(num(r["g"]) ?? 0), kcal: Int(num(r["k"]) ?? 0), protein: Int(num(r["p"]) ?? 0),
                        parts: str(r["parts"]), left: str(r["left"]), names: called.map { (c: String) -> [String] in words(c) })
        }
    }()

    /// Plain lowercase words, accents off ("phở bò" is "pho bo"), plurals as one.
    static func words(_ s: String) -> [String] {
        let folded: String = s.lowercased().replacingOccurrences(of: "đ", with: "d").folding(options: .diacriticInsensitive, locale: Locale(identifier: "en"))
        return folded.split { (c: Character) -> Bool in !(c.isASCII && (c.isLetter || c.isNumber)) }.map { (w: Substring) -> String in
            w.count > 3 && w.hasSuffix("s") && !w.hasSuffix("ss") ? String(w.dropLast()) : String(w)
        }
    }

    /// The dishes a message names, the fullest name first. A name of one or two words has to be said as it is ("chicken
    /// and rice" is not chicken rice); a longer one can be in another order ("spicy beef biang biang noodles").
    static func named(in text: String, limit: Int = 6) -> [Dish] {
        var out: [Dish] = []
        for chunk in text.components(separatedBy: CharacterSet(charactersIn: ",;.\n+&")) {
            let said: [String] = words(chunk)
            guard !said.isEmpty else { continue }
            var hits: [(dish: Dish, at: Set<Int>)] = []
            for d in all {
                var best: Set<Int> = []
                for n in d.names { if let at = place(n, in: said), at.count > best.count { best = at } }
                if !best.isEmpty { hits.append((d, best)) }
            }
            var taken: Set<Int> = []
            // (the same number of words: the list's own order, so a test reads the same every time)
            for h in hits.enumerated().sorted(by: { $0.element.at.count != $1.element.at.count ? $0.element.at.count > $1.element.at.count : $0.offset < $1.offset }).map({ $0.element }) where h.at.isDisjoint(with: taken) {
                taken.formUnion(h.at)
                if !out.contains(where: { (d: Dish) -> Bool in d.name == h.dish.name }) { out.append(h.dish) }
            }
        }
        return Array(out.prefix(limit))
    }

    /// Where a name's words are in what was said; nil when they aren't all there, close together.
    private static func place(_ name: [String], in said: [String]) -> Set<Int>? {
        guard !name.isEmpty, name.count <= said.count || name.count > 2 else { return nil }
        if name.count <= 2 {
            guard said.count >= name.count else { return nil }
            for i in 0...(said.count - name.count) where Array(said[i..<i + name.count]) == name { return Set(i..<i + name.count) }
            return nil
        }
        var at: Set<Int> = []
        for w in name where !small.contains(w) {
            guard let i = said.indices.first(where: { said[$0] == w && !at.contains($0) }) else { return nil }
            at.insert(i)
        }
        guard let low = at.min(), let high = at.max(), high - low + 1 <= at.count + 2 else { return nil }
        return at
    }

    /// Word for word as tools/ai-test/served-check.js sends it.
    static func prompt(_ text: String) -> String {
        let found: [Dish] = named(in: text)
        guard !found.isEmpty else { return "" }
        let lines: String = found.map { (d: Dish) -> String in
            "- \(d.name): about \(d.grams) g: \(d.parts). \(d.kcal) kcal and \(d.protein) g protein with all of it eaten.\(d.left.isEmpty ? "" : " Usually left: \(d.left).")"
        }.joined(separator: "\n")
        return "\n" + lead + "\n" + lines + "\n"
    }

    static let lead = "How these dishes usually come, one restaurant or takeaway serve, cooked weights (typical, not this kitchen's own). When it's a dish they had, break it into these parts, named this plainly and with its oil and sauce, so nothing in it is missed. Typed with no photo and no size, these are its amounts, less what is usually left unless they say they finished it; with a photo the sizes are what the photo shows, and this only says what is likely in it. What they say about it always comes first (half, extra, no egg, homemade). Matched by words, so leave out any they didn't mean:"
}
