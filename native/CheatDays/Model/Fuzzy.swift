import Foundation

/// Searching that forgives a slip (15 Dec: a recipe or a food eaten before only showed when spelt exactly). A typed
/// word matches when it's in the text, or within a letter or two of the start of one of the text's words: a letter
/// missed, added, wrong, or two swapped ("chiken", "brocolli", "yogurt" for yoghurt, "zhajangmian"). The exact
/// matches always come first; these are only looked for when there are few of those.
enum Fuzzy {
    /// Fewer exact results than this, and the near ones are looked for too.
    static let few = 6

    static func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased() }

    static func tokens(_ s: String) -> [[UInt8]] {
        fold(s).split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map { Array($0.utf8) }
    }

    /// The edits between two words (a letter added, dropped or changed, or two neighbours swapped), given up on above `limit`.
    static func distance(_ a: [UInt8], _ b: [UInt8], limit: Int) -> Int {
        let n: Int = a.count, m: Int = b.count
        if abs(n - m) > limit { return limit + 1 }
        if n == 0 { return m }
        if m == 0 { return n }
        var before: [Int] = [Int](repeating: 0, count: m + 1)
        var prev: [Int] = Array(0...m)
        var cur: [Int] = [Int](repeating: 0, count: m + 1)
        for i in 1...n {
            cur[0] = i
            var low: Int = i
            for j in 1...m {
                let cost: Int = a[i - 1] == b[j - 1] ? 0 : 1
                var v: Int = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { v = min(v, before[j - 2] + 1) }
                cur[j] = v
                if v < low { low = v }
            }
            if low > limit { return limit + 1 }
            before = prev; prev = cur
        }
        return prev[m]
    }

    /// A typed word of five letters or more that's nearly the start of this word: one slip, two from eight letters.
    /// Shorter words are only ever matched as typed ("beef" isn't beetroot, "rice" isn't dice), and a five-letter one
    /// keeps its first letter.
    static func near(_ typed: [UInt8], _ word: [UInt8]) -> Bool {
        let n: Int = typed.count
        guard n >= 5, !word.isEmpty else { return false }
        let allow: Int = n >= 8 ? 2 : 1
        if n < 6 && typed[0] != word[0] { return false }
        if word.count < n - allow { return false }
        var tried: Set<Int> = []
        for len in [n - 1, n, n + 1] {
            let l: Int = min(len, word.count)
            if l < 1 || tried.contains(l) { continue }
            tried.insert(l)
            if distance(typed, Array(word[0..<l]), limit: allow) <= allow { return true }
        }
        return false
    }

    /// Every typed word is in the text, or nearly one of its words. Also "peanutbutter" for "peanut butter".
    static func matches(_ typed: [String], in text: String) -> Bool {
        let t: String = fold(text)
        var joined: String? = nil
        var hay: [[UInt8]]? = nil
        for w in typed {
            let f: String = fold(w)
            if f.isEmpty || t.contains(f) { continue }
            if f.count >= 6 {
                if joined == nil { joined = t.replacingOccurrences(of: " ", with: "") }
                if joined?.contains(f) == true { continue }
            }
            if hay == nil { hay = tokens(t) }
            let b: [UInt8] = Array(f.utf8)
            guard let words = hay, words.contains(where: { near(b, $0) }) else { return false }
        }
        return true
    }
}
