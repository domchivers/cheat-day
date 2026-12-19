import AVFoundation
import SwiftUI

/// Stories people post: a photo or a video for 24 hours, with text and food stickers placed on it, for friends only
/// ("Friends only") or friends and followers ("Your story"). On a ring they play before the day from the log.
@Observable @MainActor
final class Stories {
    static let shared = Stories()
    /// Switching accounts (26 Nov): back to how it starts, so nothing of the last account shows.
    func reset() { ahead?.cancel(); soon?.cancel(); all = Self.kept(); views = []; oldViews = []; votes = []; reacted = [:]; seenTick += 1; error = nil }

    // Live stories I can see, oldest first. The last ones fetched are kept on the phone and shown from the start: they
    // were only in memory and only fetched when the feed came up, so after the app was opened afresh a story was
    // missing from a profile (and its ring) until the feed had been visited, then came back.
    private(set) var all: [JSON] = Stories.kept()
    private static func keptKey(_ who: String) -> String { "stories.kept." + who }
    private static func kept() -> [JSON] {
        guard let who = Supabase.shared.userId, !who.isEmpty, let d = UserDefaults.standard.data(forKey: keptKey(who)),
              let rows = (try? JSONSerialization.jsonObject(with: d)) as? [JSON] else { return [] }
        // not the ones whose 24 hours have run out since
        return rows.filter { r in ISO.date(str(r["expires_at"])).map { $0 > Date() } ?? false }
    }
    private func keep() {
        guard !me.isEmpty, let d = try? JSONSerialization.data(withJSONObject: all) else { return }
        UserDefaults.standard.set(d, forKey: Self.keptKey(me))
    }
    private(set) var views: [JSON] = []    // who's watched mine
    /// Who watched stories of mine that have gone, fetched for a highlight they're in (load() only has the ones up).
    private(set) var oldViews: [JSON] = []
    private(set) var votes: [JSON] = []    // poll votes on the stories I can see
    /// What I've answered each story with (story id: emoji), kept on the phone too, so a heart given is still red
    /// the next time the story's watched and before the list has come down.
    private(set) var reacted: [String: String] = UserDefaults.standard.dictionary(forKey: "stories.reacted") as? [String: String] ?? [:]
    private func keepReacted() { UserDefaults.standard.set(reacted, forKey: "stories.reacted") }
    private(set) var watched: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "stories.watched") ?? [])
    private(set) var posting = false
    /// Goes up each time someone's story has been watched to its end, so the rings are drawn again (what's been
    /// watched is kept in the phone's settings, which nothing on screen hears about by itself).
    var seenTick = 0
    var error: String?
    private var api: Supabase { Supabase.shared }
    var me: String { api.userId ?? "" }

    private func rows(_ path: String, method: String = "GET", body: Any? = nil, prefer: String? = nil) async throws -> [JSON] {
        let d = try await api.rest(path, method: method, body: body, prefer: prefer)
        return (try? JSONSerialization.jsonObject(with: d)) as? [JSON] ?? []
    }

    func load() async {
        guard !me.isEmpty else { return }
        let now = ISO8601DateFormatter().string(from: Date())
        guard let got = try? await rows("/rest/v1/stories?expires_at=gt.\(now)&select=*&order=created_at.asc&limit=300") else { return }
        all = got; keep()
        fetchAhead(got)
        let mine = got.filter { str($0["owner"]) == me }.map { str($0["id"]) }
        views = mine.isEmpty ? [] : ((try? await rows("/rest/v1/story_views?story_id=in.(\(mine.joined(separator: ",")))&select=*&order=created_at.desc")) ?? [])
        let polled = got.filter { list($0["overlays"]).contains { str($0["type"]) == "poll" } }.map { str($0["id"]) }
        votes = polled.isEmpty ? [] : ((try? await rows("/rest/v1/story_poll_votes?story_id=in.(\(polled.joined(separator: ",")))&select=*")) ?? [])
        // my own answers to the stories still up, as the server has them
        if let mineOn = try? await rows("/rest/v1/story_views?viewer=eq.\(me)&reaction=not.is.null&select=story_id,reaction") {
            let live = Set(got.map { str($0["id"]) })
            var now: [String: String] = [:]
            for r in mineOn where live.contains(str(r["story_id"])) && !str(r["reaction"]).isEmpty { now[str(r["story_id"])] = str(r["reaction"]) }
            reacted = now; keepReacted()
        }
        await Profiles.shared.load(got.map { str($0["owner"]) } + views.map { str($0["viewer"]) })
    }

    /// Stories' pictures brought down before they're opened: the ones not watched yet first, one at a time, quietly.
    /// Fetched only when a slide came up, each sat blank for a second or two while its bar ran on.
    private var ahead: Task<Void, Never>?

    /// Every picture a story shows: its own (not a video's) and each photo stuck on it.
    static func pictures(_ st: JSON) -> [String] {
        (str(st["kind"]) == "video" || str(st["media"]).isEmpty ? [] : [str(st["media"])])
            + everyThing(list(st["overlays"])).filter { str($0["type"]) == "photo" }.map { str($0["url"]) }.filter { !$0.isEmpty }
    }
    /// What's on a story, with what's carried live inside someone's reshared story ("on").
    static func everyThing(_ overlays: [JSON]) -> [JSON] {
        var out: [JSON] = []
        for o in overlays { out.append(o); out += everyThing(list(o["on"])) }
        return out
    }
    private func fetchAhead(_ stories: [JSON]) {
        // each story's own picture and the photos stuck on it (they're pictures of their own, fetched apart)
        let order = stories.filter { !watched.contains(str($0["id"])) } + stories.filter { watched.contains(str($0["id"])) }
        let wanted = Array(order.flatMap { Self.pictures($0) }.prefix(60))
        ahead?.cancel()
        ahead = Task(priority: .utility) {
            for src in wanted {
                if Task.isCancelled { return }
                if ImageStore.cached(src) == nil { _ = await ImageStore.load(src) }
            }
        }
    }

    /// These pictures wanted soon (the rest of the story being watched, the next person's): fetched now, a few at a
    /// time and in this order, ahead of the quiet fetch of everything.
    private var soon: Task<Void, Never>?
    func fetchSoon(_ srcs: [String]) {
        let wanted = srcs.filter { !$0.isEmpty && ImageStore.cached($0) == nil }
        guard !wanted.isEmpty else { return }
        soon?.cancel()
        soon = Task(priority: .userInitiated) {
            var left = wanted[...]
            while !left.isEmpty, !Task.isCancelled {
                let batch = left.prefix(3); left = left.dropFirst(3)
                await withTaskGroup(of: Void.self) { g in
                    for src in batch { g.addTask { _ = await ImageStore.load(src) } }
                }
            }
        }
    }

    func owner(_ story: String) -> String { str(all.first { str($0["id"]) == story }?["owner"]) }

    /// A poll's split, and my answer if I've voted.
    func tally(_ story: String, _ poll: String) -> (a: Int, b: Int, mine: Int?) {
        let v = votes.filter { str($0["story_id"]) == story && str($0["poll"]) == poll }
        let mine = v.first { str($0["voter"]) == me }.flatMap { num($0["choice"]).map(Int.init) }
        return (v.filter { num($0["choice"]) == 0 }.count, v.filter { num($0["choice"]) == 1 }.count, mine)
    }

    func vote(_ story: String, poll: String, _ choice: Int) async {
        guard tally(story, poll).mine == nil else { return }
        votes.append(["story_id": story, "poll": poll, "voter": me, "choice": choice])
        do { _ = try await api.rest("/rest/v1/story_poll_votes", method: "POST", body: [["story_id": story, "poll": poll, "voter": me, "choice": choice]]) }
        catch { votes.removeAll { str($0["story_id"]) == story && str($0["poll"]) == poll && str($0["voter"]) == me }; self.error = "Polls need setting up (supabase/story_polls.sql)." }
    }

    func of(_ id: String) -> [JSON] { all.filter { str($0["owner"]) == id } }
    func unwatched(_ id: String) -> Bool { of(id).contains { !watched.contains(str($0["id"])) } }
    func viewers(_ story: JSON) -> [JSON] {
        let id = str(story["id"]), now = views.filter { str($0["story_id"]) == id }
        return now.isEmpty ? oldViews.filter { str($0["story_id"]) == id } : now
    }

    /// Who watched these stories of mine, for a highlight: as the server still has it (18 Nov). Whether it keeps
    /// them once a story's gone isn't known here; if not, there's simply no one to show.
    func loadViews(_ ids: [String]) async {
        let want = ids.filter { !$0.isEmpty }
        guard !me.isEmpty, !want.isEmpty,
              let got = try? await rows("/rest/v1/story_views?story_id=in.(\(want.joined(separator: ",")))&select=*&order=created_at.desc") else { return }
        oldViews.removeAll { want.contains(str($0["story_id"])) }
        oldViews += got
    }

    /// Seen: theirs hear about it in "Seen by", and the ring goes grey once all are watched.
    func watch(_ story: JSON) {
        let id = str(story["id"])
        guard !watched.contains(id) else { return }
        watched.insert(id); UserDefaults.standard.set(Array(watched.suffix(500)), forKey: "stories.watched")
        guard str(story["owner"]) != me else { return }
        Task { _ = try? await api.rest("/rest/v1/story_views", method: "POST", body: [["story_id": id, "viewer": me]], prefer: "resolution=ignore-duplicates") }
    }

    func react(_ story: JSON, _ emoji: String) async {
        let id = str(story["id"])
        reacted[id] = emoji; keepReacted()
        _ = try? await api.rest("/rest/v1/story_views", method: "POST", body: [["story_id": id, "viewer": me, "reaction": emoji]], prefer: "resolution=merge-duplicates")
    }

    /// My answer to a story taken off again (the heart tapped a second time).
    func unreact(_ story: JSON) async {
        let id = str(story["id"])
        reacted[id] = nil; keepReacted()
        _ = try? await api.rest("/rest/v1/story_views?story_id=eq.\(id)&viewer=eq.\(me)", method: "PATCH", body: ["reaction": NSNull()] as JSON)
    }

    /// Someone mentioned on a story already up, as Instagram does it: nothing is put on the story for anyone to see
    /// (a hidden tag, kept so they're not told twice and can add it to theirs), and they're told in their chat with the
    /// story itself.
    /// False if the server didn't take it.
    func mention(_ story: JSON, user: String, name: String) async -> Bool {
        var overlays = list(story["overlays"])
        guard !overlays.contains(where: { str($0["type"]) == "mention" && str($0["user"]) == user }) else { return true }
        let placed = overlays.filter { str($0["type"]) == "mention" }.count
        overlays.append(["type": "mention", "user": user, "name": name, "id": String(UUID().uuidString.prefix(8)).lowercased(),
                         "hidden": true, "x": 0.5, "y": min(0.9, 0.82 + Double(placed) * 0.05), "scale": 0.7, "rotation": 0.0])
        guard (try? await api.rest("/rest/v1/stories?id=eq.\(str(story["id"]))&owner=eq.\(me)", method: "PATCH", body: ["overlays": overlays] as JSON)) != nil else {
            error = "Couldn't add that. Check your connection and try again."; return false
        }
        if let i = all.firstIndex(where: { str($0["id"]) == str(story["id"]) }) { all[i]["overlays"] = overlays; keep() }
        var card = StoryView.card(story)
        card["mention"] = true
        if str(story["audience"]) == "friends" { card["media"] = "" }
        await Messages.shared.send(to: user, text: "Mentioned you in their story", kind: "story", payload: card)
        return true
    }

    /// Take a story down; false if the server didn't (it stays, rather than vanishing here and coming back).
    @discardableResult
    func delete(_ story: JSON) async -> Bool {
        do {
            _ = try await api.rest("/rest/v1/stories?id=eq.\(str(story["id"]))&owner=eq.\(me)", method: "DELETE")
            all.removeAll { str($0["id"]) == str(story["id"]) }; keep()
            return true
        } catch { self.error = error.localizedDescription; return false }
    }

    /// Upload the picture (already framed and filtered) or the video (trimmed, filtered, with or without its sound),
    /// then the story with what's placed on it. People mentioned hear about it in your chat.
    func post(image: UIImage?, video: URL?, overlays: [JSON], audience: String, filter: String = "Normal", range: ClosedRange<Double>? = nil, muted: Bool = false) async -> Bool {
        posting = true; defer { posting = false }
        // carries on for a while if the app's left (see Feed.send)
        let keep = KeepAlive("Story")
        defer { keep.end() }
        // The AI's look first (see Moderation): refused, it isn't shared and says why. A video has no picture to show
        // it here, so only its words are looked at.
        let words = Self.everyThing(overlays).map { str($0["text"]) + str($0["q"]) }.filter { !$0.isEmpty }.joined(separator: "\n")
        var unsure = false
        do { unsure = try await Moderation.shared.gate(kind: "story", text: words, image: image) }
        catch let no as Moderation.Blocked { self.error = no.errorDescription; return false }
        catch {}
        do {
            var row: JSON = ["owner": me, "overlays": overlays, "audience": audience]
            if let video {
                let (data, seconds) = try await Self.compress(video, filter: filter, range: range, muted: muted)
                row["kind"] = "video"; row["seconds"] = seconds
                row["media"] = try await api.upload(data, ext: "mp4", type: "video/mp4")
            } else if let image, let jpeg = Feed.prepare(image) {
                row["kind"] = "photo"; row["media"] = try await api.uploadPhoto(jpeg)
            } else { return false }
            let made = try await rows("/rest/v1/stories", method: "POST", body: [row], prefer: "return=representation")
            if unsure, let st = made.first {
                await Moderation.shared.flag(kind: "story", target: str(st["id"]), text: words, media: video == nil ? str(st["media"]) : "", video: video != nil)
            }
            all += made; self.keep()   // (a local `keep` here is the thing holding the app awake)
            // (your own lights your ring until you've looked at it, as anyone's does: it was marked watched as it
            // went up, so your ring never showed you had something new)
            for m in overlays where str(m["type"]) == "mention" && Friends.shared.people.contains(where: { $0.id == str(m["user"]) }) {
                // the story itself, so they can watch it and add it to their own (it was a line of text)
                var card = made.first.map { StoryView.card($0) } ?? [:]
                card["mention"] = true
                if audience == "friends" { card["media"] = "" }
                await Messages.shared.send(to: str(m["user"]), text: "Mentioned you in their story", kind: "story", payload: card)
            }
            error = nil
            return true
        } catch {
            self.error = "Couldn't post your story: stories need setting up (supabase/stories.sql), or the photos bucket doesn't take videos yet."
            return false
        }
    }

    /// The longest a posted video can be (20 Nov: 90 seconds, up from 30), as long as it fits in a file.
    static let longest = 90.0
    /// The storage takes a file of at most 50 MB (Supabase's free plan, which can't be raised): kept a little under.
    static let mostBytes = 49_000_000

    /// Too big for the storage even at the lower quality: how long it could be.
    struct TooBig: LocalizedError {
        let fits: Int
        var errorDescription: String? { "This video's too big to post. Trim it to about \(fits) seconds and try again." }
    }

    /// Each video made for posting, newest first: how long it was, how big, at which quality (seen on the
    /// Performance page), so the real longest that fits can be read off the owner's own videos.
    static func noteSize(seconds: Double, bytes: Int, quality: String) {
        let line = String(format: "%.0f s · %.1f MB · %@", seconds, Double(bytes) / 1_000_000, quality)
        var all = UserDefaults.standard.stringArray(forKey: "video.sizes") ?? []
        all.insert(line, at: 0)
        UserDefaults.standard.set(Array(all.prefix(20)), forKey: "video.sizes")
    }

    /// A video as a smaller mp4: the trimmed part (at most `longest`), through the filter, with or without sound.
    /// Crop is the part of the picture to keep, as fractions of it from the top left (a post's video, zoomed and moved in the editor).
    static func compress(_ url: URL, filter: String = "Normal", range: ClosedRange<Double>? = nil, muted: Bool = false, crop: CGRect? = nil, overlay: UIImage? = nil, turns: Int = 0, placed: ClipEdit? = nil, mix: SongMix? = nil) async throws -> (Data, Double) {
        let asset = AVURLAsset(url: url)
        let full = (try? await asset.load(.duration).seconds) ?? 15
        let start = range?.lowerBound ?? 0, end = min(range?.upperBound ?? full, start + longest)
        let span = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600), end: CMTime(seconds: end, preferredTimescale: 600))
        // the picture, and the sound unless it's off, cut to the part kept
        let comp = AVMutableComposition()
        if let v = try? await asset.loadTracks(withMediaType: .video).first, let t = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try t.insertTimeRange(span, of: v, at: .zero)
            t.preferredTransform = (try? await v.load(.preferredTransform)) ?? .identity
        }
        var levels: [AVMutableAudioMixInputParameters] = []
        if !muted, let a = try? await asset.loadTracks(withMediaType: .audio).first, let t = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try? t.insertTimeRange(span, of: a, at: .zero)
            if let mix { let l = AVMutableAudioMixInputParameters(track: t); l.setVolume(mix.clip, at: .zero); levels.append(l) }
        }
        // its song (see SongMix): the part chosen, round again as often as the clip's longer than it
        if let mix {
            guard let s = try? await AVURLAsset(url: mix.file).loadTracks(withMediaType: .audio).first,
                  let t = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw MixFailed() }
            let length = end - start
            var at = 0.0
            while at < length - 0.01 {
                let piece = min(mix.span, length - at)
                try t.insertTimeRange(CMTimeRange(start: CMTime(seconds: mix.from, preferredTimescale: 600), duration: CMTime(seconds: piece, preferredTimescale: 600)),
                                      of: s, at: CMTime(seconds: at, preferredTimescale: 600))
                at += piece
            }
            let l = AVMutableAudioMixInputParameters(track: t); l.setVolume(mix.song, at: .zero); levels.append(l)
        }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        // 1080 × 1920 like a posted photo (it was 720 × 1280, softer than the photos). HEVC keeps the file about the
        // size the 720 one was in H.264, well under the storage's 50 MB a file for 30 seconds.
        guard let export = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetHEVC1920x1080)
                ?? AVAssetExportSession(asset: comp, presetName: AVAssetExportPreset1920x1080) else {
            if mix != nil { throw MixFailed() }
            return (try Data(contentsOf: url), end - start)
        }
        export.outputURL = out; export.outputFileType = .mp4; export.shouldOptimizeForNetworkUse = true
        let quarter = ((turns % 4) + 4) % 4   // quarter turns to the right
        let spun = placed.flatMap { $0.loose ? $0 : nil }   // turned freely: laid into its frame, not cut from the picture
        if crop != nil || overlay != nil || quarter != 0 || spun != nil {
            let crop = crop ?? CGRect(x: 0, y: 0, width: 1, height: 1)
            // text, stickers and drawing: one see-through picture, stretched over the part kept
            let top = overlay.flatMap { CIImage(image: $0) }
            // the picture the right way up, and the piece of it kept, in its pixels (Core Image counts up from the bottom)
            var size = CGSize.zero
            if let v = try? await comp.loadTracks(withMediaType: .video).first {
                let n = (try? await v.load(.naturalSize)) ?? .zero, t = (try? await v.load(.preferredTransform)) ?? .identity
                let r = CGRect(origin: .zero, size: n).applying(t)
                size = CGSize(width: abs(r.width), height: abs(r.height))
            }
            if quarter % 2 == 1 { size = CGSize(width: size.height, height: size.width) }
            var area = CGRect(x: crop.minX * size.width, y: (1 - crop.maxY) * size.height, width: crop.width * size.width, height: crop.height * size.height).integral
            var laying: CGAffineTransform?
            if let e = spun, size.width > 0, size.height > 0 {
                // the frame, in the picture's own pixels at its plain size (no more than 1920 on its longer side)
                let own = size.width / size.height, shape = e.shape ?? own
                let fw = shape > own ? size.width : size.height * shape
                let cap = min(1, 1920 / max(fw, fw / shape))
                let w = (fw * cap / 2).rounded(.down) * 2, h = (fw / shape * cap / 2).rounded(.down) * 2
                area = CGRect(x: 0, y: 0, width: w, height: h)
                // from its middle: made its size, turned (to the right is backwards here), carried to its place (down is backwards too)
                laying = CGAffineTransform(translationX: -size.width / 2, y: -size.height / 2)
                    .concatenating(CGAffineTransform(scaleX: cap * e.zoom, y: cap * e.zoom))
                    .concatenating(CGAffineTransform(rotationAngle: -CGFloat(e.spin) * .pi / 180))
                    .concatenating(CGAffineTransform(translationX: w / 2 + e.move.width * w, y: h / 2 - e.move.height * h))
            }
            let cut = area, lay = laying
            if cut.width >= 16, cut.height >= 16 {
                let vc = AVMutableVideoComposition(asset: comp) { req in
                    var img = req.sourceImage
                    if quarter != 0 {
                        // turned (to the right is backwards to Core Image, which counts up), then slid back to the corner
                        img = img.transformed(by: CGAffineTransform(rotationAngle: -CGFloat.pi / 2 * CGFloat(quarter)))
                        img = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
                    }
                    let whole = img.extent
                    if filter != "Normal" { img = StoryArt.filtered(img.clampedToExtent(), filter, frame: whole).cropped(to: whole) }
                    var done = img.cropped(to: cut).transformed(by: CGAffineTransform(translationX: -cut.minX, y: -cut.minY))
                    if let lay {
                        // Behind a clip that doesn't fill its frame: the same frame, filling it, blurred and dimmed (it
                        // sat on black). Made small first, blurred there and drawn back up: a sixty-fourth of the work.
                        let k = max(cut.width / max(whole.width, 1), cut.height / max(whole.height, 1)) / 8
                        let small = img.transformed(by: CGAffineTransform(scaleX: k, y: k))
                        let soft = small.clampedToExtent().applyingGaussianBlur(sigma: 4).cropped(to: small.extent)
                            .transformed(by: CGAffineTransform(scaleX: 8, y: 8))
                        let back = soft.transformed(by: CGAffineTransform(translationX: cut.midX - soft.extent.midX, y: cut.midY - soft.extent.midY)).cropped(to: cut)
                        let dim = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0.28)).cropped(to: cut)
                        done = img.transformed(by: lay).cropped(to: cut).composited(over: dim.composited(over: back.composited(over: CIImage(color: .black).cropped(to: cut))))
                    }
                    if let top, top.extent.width > 0, top.extent.height > 0 {
                        done = top.transformed(by: CGAffineTransform(scaleX: cut.width / top.extent.width, y: cut.height / top.extent.height)).composited(over: done)
                    }
                    req.finish(with: done, context: nil)
                }
                vc.renderSize = CGSize(width: (cut.width / 2).rounded(.down) * 2, height: (cut.height / 2).rounded(.down) * 2)   // even, as the encoder wants
                export.videoComposition = vc
            }
        } else if filter != "Normal" {
            export.videoComposition = AVVideoComposition(asset: comp) { req in
                req.finish(with: StoryArt.filtered(req.sourceImage.clampedToExtent(), filter, frame: req.sourceImage.extent).cropped(to: req.sourceImage.extent), context: nil)
            }
        }
        if !levels.isEmpty { let m = AVMutableAudioMix(); m.inputParameters = levels; export.audioMix = m }
        await export.export()
        defer { try? FileManager.default.removeItem(at: out) }
        // a mix that didn't come out isn't passed off as one: the caller posts it unmixed instead
        if mix != nil, export.status != .completed { throw MixFailed() }
        guard export.status == .completed, let made = try? Data(contentsOf: out) else { return (try Data(contentsOf: url), end - start) }
        if made.count <= mostBytes {
            noteSize(seconds: end - start, bytes: made.count, quality: "1080p")
            return (made, end - start)
        }
        // Too big at 1080p (a long video, or a busy one): again, smaller, with everything the same. Only if that
        // won't fit either is it turned away, saying how long it could be.
        let small = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        defer { try? FileManager.default.removeItem(at: small) }
        if let again = AVAssetExportSession(asset: comp, presetName: AVAssetExportPreset960x540) {
            again.outputURL = small; again.outputFileType = .mp4; again.shouldOptimizeForNetworkUse = true
            again.videoComposition = export.videoComposition; again.audioMix = export.audioMix
            await again.export()
            if again.status == .completed, let less = try? Data(contentsOf: small), less.count <= mostBytes {
                noteSize(seconds: end - start, bytes: less.count, quality: "540p")
                return (less, end - start)
            }
        }
        noteSize(seconds: end - start, bytes: made.count, quality: "too big")
        throw TooBig(fits: max(5, Int((end - start) * Double(mostBytes) / Double(made.count))))
    }
}

/// A video that loops on its own, filling its frame, without controls: in stories and the editor. It can play a
/// trimmed part, silently, and through a filter, so the editor shows what friends will see.
struct LoopingVideo: UIViewRepresentable {
    let url: URL
    var paused = false
    var muted = false
    var filter = "Normal"
    var range: ClosedRange<Double>? = nil
    /// A moment to hold on, in seconds: the clip stops there while a finger looks through it, and plays on from
    /// there once this is nil again.
    var scrub: Double? = nil
    /// The editor's clip: its frames go through the look from the very start, even while the look is "Normal", so
    /// picking the first filter doesn't mean a new player (a black blink and a stutter each time).
    var always = false
    /// The look, kept by whoever shows the clip and changed by them directly: a slider can then change what's
    /// drawn without the screen around the clip being worked out again for every step, which was what stuttered.
    var box: Look? = nil
    /// Told many times a second where the clip has got to and how long it is, in seconds: for a line along the
    /// bottom of the full-screen viewer.
    var tick: ((Double, Double) -> Void)? = nil
    /// How loud its own sound is, from 0 to 1 (a post with a song can have the two set against each other).
    var volume: Float = 1
    /// How fast it plays: 2 while a finger holds the right side of a reel, or it's been locked there (28 Nov).
    var rate: Float = 1

    final class PlayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        var looper: AVPlayerLooper?
        var entry: VideoPool.Entry?   // its player, when it's one of the pool's (VideoPool)
        var key = ""
        var held: Double?
        let look = Look()
        /// The editor's clip drawn through its look on the graphics chip (23 Nov): a slider shows at the next refresh,
        /// paused or playing. (Through the player's own pipeline, frames made ahead showed a change late.)
        var live: LookSurface?
        func liveDraw(_ out: AVPlayerItemVideoOutput, _ look: Look) {
            let s: LookSurface = live ?? LookSurface(still: false)
            if live == nil {
                s.frame = bounds
                s.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                s.fills = true
                addSubview(s)
                live = s
            }
            s.source = nil
            s.pull = { [weak out] () -> CIImage? in
                guard let out else { return nil }
                let t: CMTime = out.itemTime(forHostTime: CACurrentMediaTime())
                guard out.hasNewPixelBuffer(forItemTime: t), let pb = out.copyPixelBuffer(forItemTime: t, itemTimeForDisplay: nil) else { return nil }
                return CIImage(cvPixelBuffer: pb)
            }
            s.filter = { (img: CIImage) -> CIImage in LiveLook.through(look.name)(img) }
            s.runs(true)
        }
        func endLive() {
            live?.removeFromSuperview()
            live = nil
        }
        var ender: NSObjectProtocol?   // a clip with a look goes round by being sent back to its start: this hears its end
        var playing = true
        var tries = 0                // times this clip's player has been built again because it showed nothing
        var wasPlaying = false       // told to play at the last redraw: going from waiting to playing is looked at again (wake)
        var wakes = 0                // which of those looks is the newest; an older one stands down
        var tick: ((Double, Double) -> Void)?
        // Its sound on and off at once, as Instagram's is (a fade was tried on 19 Nov and read as lag beside theirs),
        // set only when it changes: told again on every redraw, it can hitch
        var heard: Bool?
        var level: Float = 1
        var fader: Timer?            // (no longer used: kept so a player built again clears nothing it doesn't have)
        func sound(on: Bool, level: Float) {
            guard let p = playerLayer.player else { return }
            if heard != on { heard = on; p.isMuted = !on }
            if self.level != level || p.volume != level { self.level = level; p.volume = level }
        }
        var watch: Any?              // the player's own clock, watched for `tick`
        weak var watched: AVPlayer?
        func unwatch() { if let watch, let watched { watched.removeTimeObserver(watch) }; watch = nil; watched = nil }
        // 30 Nov, the owner: "lock phone can still hear sound from the app". Only the reels screen stopped on a lock
        // (1.4.82); a video on the feed, a story or a post played on. Every clip now stops where it is when the phone
        // locks or the app goes behind, and carries on when it's back, if it was playing.
        private var away: [NSObjectProtocol] = []
        override init(frame: CGRect) {
            super.init(frame: frame)
            let c = NotificationCenter.default
            away.append(c.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                self?.playerLayer.player?.pause()
            })
            away.append(c.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                guard let self, self.playing, self.held == nil, self.window != nil, let p = self.playerLayer.player, p.rate == 0 else { return }
                p.play()   // at its defaultRate
            })
        }
        required init?(coder: NSCoder) { fatalError("not from a storyboard") }
        deinit {
            if let ender { NotificationCenter.default.removeObserver(ender) }
            away.forEach { NotificationCenter.default.removeObserver($0) }
            unwatch(); fader?.invalidate()
        }
    }

    /// How much smaller than the clip its frames are drawn while it plays with a look (1 for as they are).
    final class Shrink: @unchecked Sendable { var by: CGFloat = 1 }

    /// The look the frames are being drawn through, read by the player for each frame as it comes: a slider can
    /// change it many times a second and the clip just carries on (setting the player up again for each change
    /// started the clip over, which is why Adjust on a video only showed when the finger lifted).
    final class Look: @unchecked Sendable {
        private let lock = NSLock()
        private var value = "Normal"
        var name: String {
            get { lock.lock(); defer { lock.unlock() }; return value }
            set { lock.lock(); value = newValue; lock.unlock() }
        }
    }

    func makeUIView(context: Context) -> PlayerView {
        let v = PlayerView()
        v.playerLayer.videoGravity = .resizeAspectFill
        setUp(v)
        return v
    }

    func updateUIView(_ v: PlayerView, context: Context) {
        if box == nil { v.look.name = filter }
        v.playing = !paused && scrub == nil
        v.tick = tick
        if v.key != key { setUp(v) }
        v.sound(on: !muted, level: volume)
        if let at = scrub {
            v.playerLayer.player?.pause()
            // only when the finger has moved on: a seek for every redraw made it stutter
            if v.held.map({ abs($0 - at) > 0.03 }) ?? true {
                v.held = at
                let near = CMTime(seconds: 0.05, preferredTimescale: 600)
                v.playerLayer.player?.seek(to: CMTime(seconds: at, preferredTimescale: 600), toleranceBefore: near, toleranceAfter: near)
            }
            return
        }
        v.held = nil
        // only told to play when it isn't: told again on every redraw, it hitched
        // (the speed it plays at once told to play: a pooled player kept the last clip's otherwise)
        if let p = v.playerLayer.player, p.defaultRate != rate { p.defaultRate = rate }
        // (not while the phone's locked or the app's behind: a redraw then mustn't start it again)
        if paused || UIApplication.shared.applicationState == .background { v.playerLayer.player?.pause() }
        else if let p = v.playerLayer.player, p.rate == 0 || p.rate != rate { p.rate = rate }
        let going: Bool = !paused && UIApplication.shared.applicationState != .background
        if going && !v.wasPlaying { wake(v) }
        v.wasPlaying = going
    }

    /// A clip that waited paused and is now told to play (the reel either side of the one showing, made ready and then
    /// swiped to): looked at a second on. The check in attach only covers a player that was playing from the moment it
    /// was made, so one that never got going after waiting sat on its picture until a tap paused and played it
    /// (the owner, 1.5.55, 18 Dec: "not loaded unless you click on it"). Still where it was: paused and played again,
    /// as that tap did; no better a second after that, or nothing drawn at all, and its player is built afresh.
    private func wake(_ v: PlayerView, again: Bool = false) {
        guard let player = v.playerLayer.player else { return }
        v.wakes += 1
        let mine: Int = v.wakes, made: String = key, from: Double = player.currentTime().seconds, speed: Float = rate
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak v, weak player] in
            guard let v, let player, v.wakes == mine, v.playerLayer.player === player, v.key == made, v.playing, v.held == nil else { return }
            let at: Double = player.currentTime().seconds
            let moved: Bool = at.isFinite && from.isFinite && abs(at - from) > 0.05
            if moved && v.playerLayer.isReadyForDisplay { v.tries = 0; return }
            let failed: Bool = player.currentItem?.status == .failed
            if !again && !failed && v.playerLayer.isReadyForDisplay {
                print("LoopingVideo: woken, at \(at), waiting \(player.reasonForWaitingToPlay?.rawValue ?? "-")")
                player.pause()
                player.playImmediately(atRate: speed)
                wake(v, again: true)
                return
            }
            guard v.tries < 3 else { return }
            v.tries += 1
            print("LoopingVideo: built again after waiting (\(v.tries)), ready \(v.playerLayer.isReadyForDisplay), at \(at), item \(player.currentItem?.status.rawValue ?? -1)")
            setUp(v, fresh: true)
        }
    }

    // whether there's a look at all, not which: going from none to one is the only change that needs a new player
    private var key: String { "\(url.absoluteString)|\(always || filter != "Normal")|\(range.map { "\($0.lowerBound)-\($0.upperBound)" } ?? "")" }

    /// A plain clip on the feed or in reels (no look, no trim): its player can be kept and used again (VideoPool).
    private var pooled: Bool { !always && filter == "Normal" && range == nil && box == nil }

    private func setUp(_ v: PlayerView, fresh: Bool = false) {
        v.key = key
        v.unwatch()
        v.endLive()
        // one from the pool: given back, paused where it is, for whoever shows the same clip next
        if let e = v.entry {
            v.entry = nil
            v.playerLayer.player = nil; v.looper = nil
            VideoPool.shared.give(e)
        }
        // The player before this one, taken right down first. Left to be let go in its own time, its items still
        // held their decoders while the new item tried to get ready, and a phone (and the simulator more so) only
        // has so many: the new one then failed to build its pipeline and the clip froze.
        if let old = v.playerLayer.player {
            old.pause()
            v.looper?.disableLooping(); v.looper = nil
            (old as? AVQueuePlayer)?.removeAllItems()
            old.replaceCurrentItem(with: nil)
            v.playerLayer.player = nil
        }
        if pooled {
            // the same clip's player if one's waiting (scrolled back to, swiped back to: it carries on where it was),
            // else a new one that goes into the pool when it's done with
            let e = VideoPool.shared.take(key, fresh: fresh) {
                let player = AVQueuePlayer()
                let looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(asset: AVURLAsset(url: MediaCache.source(url))))
                return VideoPool.Entry(key: key, player: player, looper: looper)
            }
            v.entry = e
            attach(v, e.player, looper: e.looper)
            return
        }
        // from the copy on the phone when there is one (see MediaCache); the address stays the key, so a copy arriving
        // mid-play never builds the player again
        let asset = AVURLAsset(url: MediaCache.source(url))
        let item = AVPlayerItem(asset: asset)
        if box == nil { v.look.name = filter }
        if always || filter != "Normal" {
            // Every frame goes through the look as it's shown. A phone's video is 4K, eight million dots a frame,
            // and that many through a filter sixty times a second is what made a slider stutter. For looking at
            // in the editor each frame is made small first (1280 on its longer side), a ninth of the work; the
            // video that's posted is still made from the full frames.
            let look = box ?? v.look
            let live: Bool = box != nil   // (the editor's: the look's put on as it's drawn, below)
            let shrink = Shrink()
            let comp = AVMutableVideoComposition(asset: asset) { req in
                let name = look.name, k = shrink.by
                var img = req.sourceImage
                if k < 1 { img = img.transformed(by: CGAffineTransform(scaleX: k, y: k)) }
                let whole = img.extent
                if !live, name != "Normal" { img = StoryArt.filtered(img.clampedToExtent(), name, frame: whole).cropped(to: whole) }
                req.finish(with: img, context: nil)
            }
            let full = comp.renderSize
            if full.width > 0, full.height > 0 {
                let k = min(1, 1600 / max(full.width, full.height))
                if k < 1 {
                    shrink.by = k
                    comp.renderSize = CGSize(width: max(2, (full.width * k / 2).rounded(.down) * 2), height: max(2, (full.height * k / 2).rounded(.down) * 2))
                }
            }
            item.videoComposition = comp
            if live {
                let out = AVPlayerItemVideoOutput(pixelBufferAttributes: [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                    kCVPixelBufferMetalCompatibilityKey as String: true])
                item.add(out)
                v.liveDraw(out, look)
            }
        }
        if let ender = v.ender { NotificationCenter.default.removeObserver(ender); v.ender = nil }
        // (For a while a clip with a look was one item sent back to its start, a guess at a freeze that turned out
        // to be the simulator's alone; on a phone the looper's copies play it round without a gap.)
        let player = AVQueuePlayer()
        let looper: AVPlayerLooper
        if let r = range {
            looper = AVPlayerLooper(player: player, templateItem: item, timeRange: CMTimeRange(start: CMTime(seconds: r.lowerBound, preferredTimescale: 600), end: CMTime(seconds: r.upperBound, preferredTimescale: 600)))
        } else {
            looper = AVPlayerLooper(player: player, templateItem: item)
        }
        attach(v, player, looper: looper)
    }

    /// A player put on the view, new or from the pool: its sound as this view wants it, the clock watched for `tick`,
    /// playing unless paused, and looked at again a moment on in case it never got going.
    private func attach(_ v: PlayerView, _ player: AVQueuePlayer, looper: AVPlayerLooper?) {
        player.isMuted = muted
        player.volume = volume
        v.fader?.invalidate(); v.fader = nil
        v.heard = !muted; v.level = volume
        v.looper = looper
        v.playerLayer.player = player
        if tick != nil {
            v.tick = tick
            v.watched = player
            v.watch = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.05, preferredTimescale: 600), queue: .main) { [weak v, weak player] t in
                guard let length = player?.currentItem?.duration.seconds, length.isFinite, length > 0 else { return }
                v?.tick?(min(length, max(0, t.seconds)), length)
            }
        }
        if !paused { player.play() }
        v.wasPlaying = !paused   // its own look a moment on is below; wake is for one that waited first
        // A player that never gets going is built again. Coming out of Trim (which means a new player) the clip sat on
        // its first frame and stayed there, on some videos and not others: the owner's recording of 13 Nov shows the
        // picture dead still for as long as the tools were up, and moving again inside Trim. A moment on, a player that
        // has drawn nothing, or was meant to be playing and hasn't left its start, is taken down and made afresh, up to
        // three times; by then whatever the one before was still holding has been let go.
        let made = key, start = range?.lowerBound ?? 0
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak v, weak player] in
            guard let v, let player, v.playerLayer.player === player, v.key == made else { return }
            let at = player.currentTime().seconds
            // only a clip that's meant to be playing: one waiting off screen, or held under a finger, is left alone
            guard v.playing, v.held == nil else { return }
            let stuck = !at.isFinite || abs(at - start) < 0.05
            guard !v.playerLayer.isReadyForDisplay || stuck else { v.tries = 0; return }
            guard v.tries < 3 else { return }
            v.tries += 1
            print("LoopingVideo: built again (\(v.tries)), ready \(v.playerLayer.isReadyForDisplay), at \(at), item \(player.currentItem?.status.rawValue ?? -1) \(player.currentItem?.error?.localizedDescription ?? "-"), looper \(v.looper?.status.rawValue ?? -1) \(v.looper?.error?.localizedDescription ?? "-")")
            setUp(v, fresh: true)   // a new one, not the pool's stuck one back
        }
    }

    static func dismantleUIView(_ v: PlayerView, coordinator: ()) {
        v.unwatch(); v.playerLayer.player?.pause(); v.looper = nil
        // the pool's player goes back to it, paused where it got to
        if let e = v.entry { v.entry = nil; v.playerLayer.player = nil; VideoPool.shared.give(e) }
    }
}

/// Players kept for clips on the feed and in reels (19 Nov), as Instagram and TikTok keep a few and use them again:
/// a clip scrolled or swiped back to carries on from where it was, instead of a new player being built and
/// loading it again, and fewer are built and taken down while scrolling. One in use is never handed to a second view
/// (the two would fight over pausing and sound). Only two wait unused: a phone has only so many video decoders, and
/// players left holding them once made new clips freeze (see LoopingVideo.setUp). Used on the main thread only.
final class VideoPool {
    static let shared = VideoPool()
    final class Entry {
        let key: String
        let player: AVQueuePlayer
        var looper: AVPlayerLooper?
        var users = 0
        var used = Date()
        init(key: String, player: AVQueuePlayer, looper: AVPlayerLooper?) { self.key = key; self.player = player; self.looper = looper }
    }
    private var entries: [Entry] = []
    private let waiting = 2

    /// The clip's player: one waiting for it, or a new one (`fresh`: always new, and any waiting for it let go).
    func take(_ key: String, fresh: Bool, make: () -> Entry) -> Entry {
        if fresh {
            for e in entries where e.key == key && e.users == 0 { tearDown(e) }
            entries.removeAll { $0.key == key && $0.users == 0 }
        } else if let e = entries.first(where: { $0.key == key && $0.users == 0 }) {
            e.users = 1; e.used = Date()
            return e
        }
        let e = make()
        e.users = 1
        entries.append(e)
        trim()
        return e
    }

    /// Done with: paused, kept for the same clip next time, the oldest let go past `waiting`.
    func give(_ e: Entry) {
        e.users = max(0, e.users - 1)
        e.used = Date()
        e.player.pause()
        trim()
    }

    private func trim() {
        let idle = entries.filter { $0.users == 0 }.sorted { $0.used < $1.used }
        guard idle.count > waiting else { return }
        for e in idle.prefix(idle.count - waiting) {
            tearDown(e)
            entries.removeAll { $0 === e }
        }
    }

    private func tearDown(_ e: Entry) {
        e.player.pause()
        e.looper?.disableLooping(); e.looper = nil
        e.player.removeAllItems()
    }
}
