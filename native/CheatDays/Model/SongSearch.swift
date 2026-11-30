import Foundation

/// The songs as the editor's picker lists them, and the part of one that's chosen.
enum SongSearch {
    static let all = "All"
    /// The tabs before the moods (30 Nov, as Instagram's: design/song-picker-insta-mockup.html).
    static let forYou = "For you", saved = "Saved"

    /// What a tab lists. For you: every song, the ones used before first (latest first). Saved: those marked, in the
    /// order marked. A mood: as find. Words looked for: in every song, whatever the tab.
    static func list(_ songs: [Song], tab: String, words: String, saved: [String], used: [String]) -> [Song] {
        let looking: Bool = !words.trimmingCharacters(in: .whitespaces).isEmpty
        if looking || (tab != forYou && tab != Self.saved) { return find(songs, mood: looking ? all : tab, words: words) }
        if tab == Self.saved { return saved.compactMap { (id: String) -> Song? in songs.first { $0.id == id } } }
        let before: [Song] = used.compactMap { (id: String) -> Song? in songs.first { $0.id == id } }
        let ids: Set<String> = Set(before.map(\.id))
        return before + songs.filter { !ids.contains($0.id) }
    }

    /// Those in a mood with every word looked for. Looked for, they're looked for in every mood.
    static func find(_ songs: [Song], mood: String, words: String) -> [Song] {
        let wanted: [String] = words.lowercased().split(separator: " ").map { (s: Substring) -> String in String(s) }
        return songs.filter { (s: Song) -> Bool in
            if wanted.isEmpty { return mood == all || s.mood == mood }
            let held: String = "\(s.title) \(s.artist ?? "") \(s.mood)".lowercased()
            return wanted.allSatisfy { (w: String) -> Bool in held.contains(w) }
        }
    }

    /// A song's stored wave, a digit a level.
    static func levels(_ wave: String) -> [Float] {
        wave.compactMap { (c: Character) -> Float? in
            c.wholeNumberValue.map { (n: Int) -> Float in max(0.06, Float(n) / 9) }
        }
    }

    /// Where the part can start: all of it inside the song.
    static func start(_ wanted: Double, length: Double) -> Double {
        let last: Double = max(0, length - Song.part)
        return (min(last, max(0, wanted)) * 10).rounded() / 10
    }
}

/// The songs marked to keep, and the ones put on a video before, on this phone (30 Nov): the song chooser's Saved and
/// For you tabs.
enum SongShelf {
    private static let savedKey = "songs.saved", usedKey = "songs.used"

    static var saved: [String] { UserDefaults.standard.stringArray(forKey: savedKey) ?? [] }
    static var used: [String] { UserDefaults.standard.stringArray(forKey: usedKey) ?? [] }

    static func isSaved(_ id: String) -> Bool { saved.contains(id) }

    /// Marked if it wasn't, unmarked if it was. Newest marked first.
    static func toggle(_ id: String) {
        var now: [String] = saved
        if let i = now.firstIndex(of: id) { now.remove(at: i) } else { now.insert(id, at: 0) }
        UserDefaults.standard.set(now, forKey: savedKey)
    }

    /// Put on a video: to the front of the ones used, the last 20 kept.
    static func use(_ id: String) {
        var now: [String] = used.filter { $0 != id }
        now.insert(id, at: 0)
        UserDefaults.standard.set(Array(now.prefix(20)), forKey: usedKey)
    }
}
