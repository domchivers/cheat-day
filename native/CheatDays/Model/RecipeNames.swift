import Foundation

/// Searching the recipe book in any of its languages (22 Dec). recipe-names.json has every recipe's name in thirteen
/// languages, in the book's own order, made on the PC (tools/ai-test/recipe-names.js). It's all on the phone: no AI, no
/// waiting, and it works offline.
enum RecipeNames {
    struct Key: Sendable {
        /// The name in English, then with the dish's own name beside it, as the search always had them.
        let english: String
        let main: String
        /// The same, accents kept.
        let written: String
        /// Its names in the other languages: as written, and folded for matching.
        let others: [(shown: String, folded: String)]
    }
    struct Hit: Sendable, Equatable {
        let index: Int
        /// The other-language name it was found by, when its own names didn't have the words.
        let by: String?
    }

    /// Small letters, no accents, and Chinese in one way of writing, so 紅燒肉 finds 红烧肉 and the other way round.
    static func fold(_ s: String) -> String {
        let t: String = Fuzzy.fold(s)
        guard hasHan(t) else { return t }
        return t.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? t
    }

    static func hasHan(_ s: String) -> Bool { s.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) } }

    /// Chinese characters, Japanese kana or Korean syllables: one of these is already a word (鸡, 닭), so it's searched
    /// from the first one. Other writing needs two letters.
    static func enough(_ query: String) -> Bool {
        if query.count >= 2 { return true }
        return query.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) || (0x3400...0x9FFF).contains($0.value) || (0xAC00...0xD7A3).contains($0.value) }
    }

    static func keys(_ recipes: [(String, String)]) -> [Key] {
        var names: [[String]] = []
        if let url = Bundle.main.url(forResource: "recipe-names", withExtension: "json"), let data = try? Data(contentsOf: url),
           let top = (try? JSONSerialization.jsonObject(with: data)) as? [String: [String]] {
            // a list that isn't the book's length belongs to another book: left out, never matched to the wrong recipe
            for lang in top.keys.sorted() { if let l = top[lang], l.count == recipes.count { names.append(l) } }
        }
        let english: [String] = foldAll(recipes.map { $0.0 })
        let main: [String] = foldAll(recipes.map { $0.0 + " " + $0.1 })
        let folded: [[String]] = names.map { foldAll($0) }
        return recipes.indices.map { i in
            var others: [(shown: String, folded: String)] = []
            for (l, f) in zip(names, folded) {
                for (n, m) in zip(l[i].split(separator: "|"), f[i].split(separator: "|")) { others.append((shown: String(n), folded: String(m))) }
            }
            return Key(english: english[i], main: main[i], written: asWritten(recipes[i].0 + " " + recipes[i].1), others: others)
        }
    }

    static func asWritten(_ s: String) -> String { s.precomposedStringWithCanonicalMapping.lowercased() }

    /// A whole list folded as one piece of text: a hundred thousand names one at a time held up the first search.
    static func foldAll(_ list: [String]) -> [String] {
        let out: [String] = fold(list.joined(separator: "\n")).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        return out.count == list.count ? out : list.map { fold($0) }
    }

    /// A word in a name. A short one in the Latin alphabet has to start a word there: "gà" is in most of the book
    /// otherwise (gaufre, Gazpacho, yoga…). Longer ones and other writing match anywhere (Kartoffel in Süßkartoffel).
    static func has(_ name: String, _ word: String) -> Bool {
        if word.count > 4 || !latin(word) { return name.contains(word) }
        return name.hasPrefix(word) || name.contains(" " + word) || name.contains("-" + word) || name.contains("'" + word) || name.contains("’" + word)
    }

    static func latin(_ s: String) -> Bool { s.unicodeScalars.allSatisfy { $0.value < 0x250 || (0x1E00...0x1EFF).contains($0.value) } }

    /// Its own names first, then its names in other languages (every word in the one name), then a slip away.
    static func find(_ query: String, in keys: [Key], limit: Int) -> [Hit] {
        let words: [String] = fold(query).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        let whole: String = words.joined(separator: " ")
        let ascii: Bool = query.utf8.allSatisfy { $0 < 0x80 }
        // an English word finds English names, as it always did: "pie" isn't also looked for in Spanish
        let isEnglish: Bool = ascii && keys.lazy.filter({ k in words.allSatisfy { k.english.contains($0) } }).prefix(Fuzzy.few).count >= Fuzzy.few
        // accents typed are meant (phở isn't phô mai): the names with those very letters, when there are any
        let typed: [String] = asWritten(query).split(separator: " ").map(String.init)
        let accents: Bool = latin(query) && !ascii
        var exact: [Hit] = [], own: [Hit] = [], asTyped: [Hit] = [], other: [Hit] = []
        for (i, k) in keys.enumerated() {
            if accents ? typed.allSatisfy({ has(k.written, $0) }) : words.allSatisfy({ k.main.contains($0) }) { own.append(Hit(index: i, by: nil)); continue }
            if isEnglish { continue }
            let near = k.others.filter { o in words.allSatisfy { has(o.folded, $0) } }
            guard let first = near.first else {
                if accents, words.allSatisfy({ has(k.main, $0) }) { other.append(Hit(index: i, by: nil)) }
                continue
            }
            if accents, let n = near.first(where: { o in
                let s: String = asWritten(o.shown)
                return typed.allSatisfy { has(s, $0) }
            }) { asTyped.append(Hit(index: i, by: n.shown)); continue }
            if let n = near.first(where: { $0.folded == whole }) { exact.append(Hit(index: i, by: n.shown)) } else { other.append(Hit(index: i, by: first.shown)) }
        }
        if accents && !(own.isEmpty && asTyped.isEmpty) { exact = []; other = [] }
        var out: [Hit] = Array((exact + own + asTyped + other).prefix(limit))
        // few spelt exactly: the ones a slip away too, after them (15 Dec). Only for the Latin alphabet: one character
        // changed in 红烧肉 is another dish, not a slip.
        if out.count < Fuzzy.few && words.allSatisfy({ $0.utf8.allSatisfy { $0 < 0x80 } }) {
            let have: Set<Int> = Set(out.map { $0.index })
            for (i, k) in keys.enumerated() where !have.contains(i) && Fuzzy.matches(words, in: k.main) {
                out.append(Hit(index: i, by: nil))
                if out.count >= limit { break }
            }
        }
        return out
    }
}
