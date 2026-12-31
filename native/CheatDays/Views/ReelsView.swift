import AVFoundation
import Photos
import SwiftUI

/// Which video the viewer opens on.
struct ReelStart: Identifiable { let id: String }

/// Videos full screen, one to a page: swipe up for the next. The clip fills the screen and plays with its sound;
/// who posted it, its song, caption and food are at the bottom left, like, comment and send down the right, and a
/// comment bar along the bottom. A tap pauses it and clears all of that away, leaving play and sound in the middle;
/// a double tap likes it.
struct ReelsView: View {
    let posts: [JSON]
    @Environment(\.dismiss) private var dismiss
    @State private var reportOf: ReportTarget?
    @State private var current: String?
    @State private var paused = false
    /// Off if sound's been turned off anywhere; turning it on or off here is the choice everywhere (18 Nov)
    @State private var muted = SongPlayer.shared.mutedByChoice
    // Two fingers on the video: it zooms while they're on it and goes back when they lift. Pinching it bigger also
    // clears everything off the screen (just the video); pinching smaller, or the button at the bottom right,
    // brings it all back.
    // how far through the video showing is (kept apart so that only the line along the bottom redraws as it moves),
    // and the moment a finger on that line is holding it at
    @State private var head = Playhead()
    @State private var holding: Double?
    @State private var lastTap = Date.distantPast
    @State private var pausedBefore = false
    /// A finger held on the video (23 Nov, "if you hold on a reel it pauses, let go it plays"): paused with
    /// everything cleared off it, no play button, until it lifts. Instagram's and TikTok's way.
    @State private var held = false
    @State private var holdWait: Task<Void, Never>?
    @State private var clean = false
    /// the strip along the bottom holding the comment bar; the clip stops at its top (the progress line)
    static let barHeight: CGFloat = 77
    /// A clip close to the shape of the space above the comment bar fills it, cropped evenly; one further off is shown whole
    static func fills(aspect a: Double, in room: CGSize) -> Bool {
        guard a > 0, room.height > 0 else { return false }
        return abs(Double(room.width / room.height) - a) / a < 0.15
    }
    @State private var talking: PostBox?
    @State private var songShown: SongShown?
    @State private var deleting: PostBox?
    /// where the reel is as a card on the way back out (kept in its own object, so the finger moves only the card)
    @State private var card = CardSlide()
    // true while a finger's on the swipe back; the system puts it back to false when it lets go or when the scrolling
    // takes the touch over, where onEnded never comes (6 Dec: the reel was left stuck part way off)
    @GestureState private var swiping = false
    /// how far two fingers have it zoomed (the same: only the video showing redraws as they move)
    @State private var zoom = Zoom()
    struct SongShown: Identifiable { let song: Song; let key: String; var id: String { key } }
    @State private var sharing: PostBox?
    @State private var recipe: PostBox?
    @State private var rewording: PostBox?   // your own video, being edited
    @State private var note: String?   // "Saved to Photos", for a moment
    @State private var burst: String?
    /// The phone locked or the app left: the video and its song stop where they are, and carry on when it's back
    /// (28 Nov: the song was still heard with the phone locked)
    @Environment(\.scenePhase) private var phase
    @State private var away = false
    /// 2× (28 Nov, design/reel-controls): a finger held on the right third plays it at double speed, everything cleared
    /// off, until it lifts; sliding down while held locks it there (a small "2× 🔒" at the top), and doing it again,
    /// or tapping that, puts it back. The next reel starts at normal speed.
    @State private var fast = false
    @State private var locked = false
    @State private var slid = false   // this hold's slide down has already locked or unlocked it
    private var rate: Float { fast || locked ? 2 : 1 }
    private var feed: Feed { Feed.shared }

    /// The reel that was tapped, and whether the pages have come to rest on it. Until they have, the pages aren't
    /// allowed to name another one as showing: the first layout sometimes came up on a different reel, which then
    /// played as if it had been the one tapped (the owner's recording, 10 Dec: the cake reel tapped, the pizza one opened).
    private let startAt: String
    @State private var settled = false
    /// The page that's really at the top of the screen, read from where the pages lie (not from what the scrolling
    /// says is showing). 1.5.42 held "showing" on the tapped reel but nothing moved the pages there: the cake reel was
    /// tapped, the pizza page stayed on screen, frozen, with the cake's sound playing (the owner, 10 Dec, 1.5.44).
    @State private var top = TopPage()

    init(posts: [JSON], startAt: String) {
        var seen = Set<String>()   // one page to a post: a list with a post in it twice gave two pages the same name
        self.posts = posts.filter { Feed.video($0) != nil && seen.insert(str($0["id"])).inserted }
        self.startAt = startAt
        _current = State(initialValue: startAt)
    }

    /// True when the pages moved off the tapped reel before they'd settled: they're put back on it.
    private func strayed(_ now: String?) -> Bool {
        guard !settled, now != startAt, posts.contains(where: { str($0["id"]) == startAt }) else { return false }
        current = startAt
        return true
    }

    /// Puts the pages on the tapped reel, and keeps putting them there until that's the page seen at the top twice
    /// running (about a sixth of a second when all's well; it gives up after a second and a half). Then whatever page
    /// is really at the top is the one showing, so what plays is always what's on screen.
    private func settle(_ proxy: ScrollViewProxy) async {
        if posts.contains(where: { str($0["id"]) == startAt }) {
            var seen = 0
            for wait in [0, 60, 100, 150, 200, 250, 300, 400] {
                try? await Task.sleep(for: .milliseconds(wait))
                if top.id == startAt { seen += 1; if seen == 2 { break }; continue }
                seen = 0
                var t = Transaction(); t.disablesAnimations = true
                withTransaction(t) { proxy.scrollTo(startAt, anchor: .top) }
                if current != startAt { current = startAt }
            }
        }
        settled = true
        if let shown = top.id, shown != current { current = shown }
    }

    // body in three steps (the pages as a card; the swipe back and what it watches; its sheets), each worked out by the
    // compiler on its own: as one chain it went past the type checker's limit with one modifier more (1.4.88's first
    // push, 29 Nov). Nothing about what it does changed when it was split.
    var body: some View { withSheets }

    /// The pages, one reel to each, as a card that the swipe back moves.
    private var pager: some View {
        let ids = posts.map { str($0["id"]) }
        return ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(ids, id: \.self) { id in
                        if let p = posts.first(where: { str($0["id"]) == id }) {
                            page(p).containerRelativeFrame([.horizontal, .vertical]).modifier(AtTop(id: id))
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .coordinateSpace(name: "reels")
            .onPreferenceChange(TopPageKey.self) { (id: String?) in if let id { top.id = id } }
            .task { await settle(proxy) }
        }
        .scrollTargetBehavior(.paging)
        // a finger holding for 2× slides down to lock it, not to the reel before; and once a swipe right is taken up
        // to go back, the pages stop scrolling under it (29 Nov, side by side with Instagram: the reel rode up and
        // down inside the screen with the finger, black bands and the next page's edge showing)
        // and while two fingers pinch (29 Nov, the owner's recording: a pinch moved the pages and only took now and then)
        .scrollDisabled(fast || card.taken || zoom.active || holding != nil)   // scrubbing the line holds the page still too
        // no blurred band under the status bar: the system puts one at the top of anything that scrolls, and here it
        // lay across the top of the video
        .noScrollEdgeBlur()
        .reportDialog($reportOf)
        .scrollPosition(id: $current)
        .scrollIndicators(.hidden)
        .ignoresSafeArea()
        .background(Color.black.ignoresSafeArea())
        // A swipe to the right goes back, as the X does: the video follows the finger, and past a third of a hand's
        // width (or flicked) it's left. Not from the line along the bottom, where a finger moves through the video.
        // The whole reel goes as one card, straight across with the finger (6 Dec: no shrinking or rounding), with what
        // it was opened from behind it; the video and everything on it stay put inside.
        // A mask laid out on the whole screen, not clipShape: that clipped to the space inside the status bar and home
        // bar, so the reel stopped short of both and, the cover being see-through for this, the Profile's tab bar
        // showed under the comment bar (1.4.87, the owner's screenshot 29 Nov)
        // Its own modifier reading the card's place (CardSlide): set here, every move of the finger redrew the whole
        // viewer, every page and player, and the swipe out stuttered (29 Nov, the owner's recording). Now only this moves.
        .modifier(CardMotion(card: card))
    }

    /// The pages, the swipe right that takes them back out, and what changes the sound.
    private var withLife: some View {
        pager
        // (23 Nov, "not sure if… swiping out of it" feels laggy: it waited for 24 points of movement and then jumped
        // the video those 24 at once, and wanted 90 to go. It takes the finger after 12 now, moves on from where it
        // was taken with no jump, and goes at 70, or a flick.)
        .simultaneousGesture(DragGesture(minimumDistance: 12, coordinateSpace: .global)   // (31 Dec) the 150-point strip below is in screen points; local ones made it about 88
            .updating($swiping) { _, now, _ in now = true }
            .onChanged { v in
                if card.from == nil {
                    guard holding == nil, !fast, !zoom.active, v.startLocation.y < UIScreen.main.bounds.height - 150,
                          v.translation.width > 0, abs(v.translation.width) > abs(v.translation.height) * 1.5 else { return }
                    card.from = v.translation.width
                    card.top = v.translation.height
                    card.taken = true
                    if held { held = false }
                    holdWait?.cancel()
                }
                card.x = max(0, v.translation.width - (card.from ?? 0))
            }
            .onEnded { v in
                guard card.from != nil else { return }
                let flung: Bool = v.predictedEndTranslation.width - v.translation.width > 120
                letGo(flung: flung)
            })
        // the touch taken over before it ended: decided from where the reel is
        .onChange(of: swiping) { _, now in if !now, card.from != nil { letGo(flung: false) } }
        // nothing behind the video but the screen it was opened from, which shows as the video slides away
        .presentationBackground(.clear)
        .preferredColorScheme(.dark)
        .onChange(of: fast) { _, _ in sound() }
        .onChange(of: locked) { _, _ in sound() }
        .onChange(of: current) { _, now in if strayed(now) { return }; paused = false; held = false; fast = false; locked = false; holding = nil; head.at = 0; head.length = 0; sound(); if let now { Feed.warmAhead(now, in: posts, swiped: true) } }
        .onAppear { if let current { Feed.warmAhead(current, in: posts, swiped: true) } }   // the next two reels fetched while this one plays (MediaCache)
        .onChange(of: paused) { _, _ in sound() }
        .onChange(of: phase) { _, p in away = p != .active; sound() }
        .onChange(of: held) { _, _ in sound() }
        .onChange(of: muted) { _, now in SongPlayer.shared.auto = !now; sound() }
        // the volume buttons turned sound on
        .onReceive(NotificationCenter.default.publisher(for: .soundOn)) { _ in if muted { muted = false } }
        .onChange(of: holding) { was, now in
            // let go of the line: the song goes to the moment the video was left on, and both carry on from there
            if now == nil, let at = was { SongPlayer.shared.seek(at) }
            sound()
        }
        .onAppear {
            // a video they opened plays with its sound, the ringer off or not
            Sound.on(.moviePlayback)
            sound()
        }
        .onDisappear {
            SongPlayer.shared.stop()
            Sound.off()
        }
    }

    /// And the sheets and alerts it opens, and the note at the top ("Saved to Photos").
    private var withSheets: some View {
        withLife
        .sheet(item: $songShown) { s in SongCard(song: s.song, muted: $muted) }
        // deleting asks first: it was one tap in a menu, next to Edit, and there's no getting a post back
        .alert("Delete this post?", isPresented: deletingShown, presenting: deleting) { b in
            Button("Delete", role: .destructive) { Task { await feed.delete(b.post) }; dismiss() }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("It will be gone for good, along with its likes and comments.") }
        .sheet(item: $talking) { b in CommentsSheet(post: b.post) }
        .sheet(item: $sharing) { b in SharePostSheet(post: b.post).presentationDetents([.medium, .large]) }
        .sheet(item: $recipe) { b in PostRecipeSheet(post: b.post) }
        .sheet(item: $rewording) { b in EditPostSheet(post: b.post) }
        .overlay(alignment: .top) {
            if let note {
                Text(note).font(.footnote.weight(.bold)).foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 9)
                    .background(.black.opacity(0.7), in: Capsule()).padding(.top, 70).transition(.opacity)
            }
        }
    }

    /// Back out: the video slides off to the right, showing where it was opened from, and only then is the screen
    /// put away (with nothing left on it to see going). Left to the system it dropped off the bottom, and its last
    /// strip hung there for a moment over the tab bar.
    /// The finger off the swipe back: gone past 70 points (or flicked), else back where it was.
    private func letGo(flung: Bool) {
        card.from = nil
        if card.x > 70 || (card.x > 16 && flung) { leave() }
        else {
            withAnimation(.snappy(duration: 0.25)) { card.x = 0; card.y = 0 }
            card.taken = false
        }
    }

    private func leave() {
        paused = true
        card.taken = true
        withAnimation(.easeOut(duration: 0.22)) { card.x = UIScreen.main.bounds.width + 20 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { dismiss() }
        }
    }

    /// The video showing has a song: it plays, by itself, for as long as the video's showing and not paused or
    /// silenced, together with the clip's own sound (the two blended, as Instagram has them). One without a song is
    /// heard with its own sound alone.
    private func sound() {
        // (one with its song mixed in is the video's own sound alone, like one without a song)
        if let id = current, let p = posts.first(where: { str($0["id"]) == id }), let s = Music.of(p), !Music.mixed(p), !muted {
            // paused, or held on the line along the bottom: the song waits where it is (stopped and started again,
            // it began from its beginning while the video carried on from the middle)
            if SongPlayer.shared.playing != "reel:" + id {
                guard !paused && !held && !away else { return }
                SongPlayer.shared.play(s, key: "reel:" + id, loop: true, volume: Music.mix(p).song)
                if head.at > 0.3 { SongPlayer.shared.seek(head.at) }
            }
            SongPlayer.shared.hold(paused || held || away || holding != nil)
            SongPlayer.shared.speed(rate)
        } else {
            SongPlayer.shared.stop()
            // stopping a song hands the sound back to the ringer; here a video is still to be heard
            Sound.on(.moviePlayback)
        }
    }

    /// The video, fetched and put in Photos.
    private func saveVideo(_ p: JSON) async {
        func say(_ text: String) async {
            withAnimation { note = text }
            try? await Task.sleep(for: .seconds(2.2))
            if note == text { withAnimation { note = nil } }
        }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { await say("Allow Photos in Settings to save"); return }
        withAnimation { note = "Saving…" }
        guard let remote = Feed.video(p), let (tmp, _) = try? await URLSession.shared.download(from: remote) else { await say("Couldn't save it"); return }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        guard (try? FileManager.default.moveItem(at: tmp, to: file)) != nil else { await say("Couldn't save it"); return }
        let saved = (try? await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: file) }) != nil
        try? FileManager.default.removeItem(at: file)
        await say(saved ? "Saved to Photos" : "Couldn't save it")
    }

    /// A post's workout stickers where they are on its video, all but see-through, to be tapped (they're drawn into
    /// the video itself). Laid over the video's own frame: a tall one shown whole, a squarer one filling the screen.
    private func liveStickers(_ p: JSON) -> some View {
        let layer = StoryLayer(items: list(dict(p["extra"])["live"]), openWorkout: { o in
            recipe = PostBox(post: StoryItem.workoutPost(o, owner: str(p["owner"])))
        }).opacity(0.02)
        return Group {
            if let a = num(dict(p["extra"])["aspect"]), a > 0.62 { Color.clear.aspectRatio(a, contentMode: .fit).overlay { layer } }
            else { layer }
        }
    }

    /// The page showing, or one either side of it (made ready ahead: see page).
    private func near(_ id: String) -> Bool {
        guard let c = current, let i = posts.firstIndex(where: { str($0["id"]) == c }),
              let j = posts.firstIndex(where: { str($0["id"]) == id }) else { return current == id }
        return abs(i - j) <= 1
    }

    private func page(_ p: JSON) -> some View {
        let id = str(p["id"]), on = current == id
        let rx = feed.reactions.filter { str($0["post_id"]) == id }
        return ZStack {
            Color.black
            Group {
            // The page on screen plays; the ones either side are made ready, paused and silent, so a swipe lands on
            // a video that has its first frame up (19 Nov: each was only built once it was reached, as Instagram and
            // TikTok don't: they keep a few players and get the next one ready). Its picture is under it until then.
            if let v = Feed.video(p), near(id) {
                let tall = num(dict(p["extra"])["aspect"]).map { $0 > 0.62 } ?? false
                let clip = LoopingVideo(url: v, paused: !on || paused || away || (on && held), muted: !on || muted, scrub: on ? holding : nil, tick: { at, length in
                    guard on else { return }
                    // gone round to its start: so does its song
                    if at + 0.5 < head.at, holding == nil { SongPlayer.shared.seek(at) }
                    head.at = at; head.length = length
                }, volume: Music.mixed(p) ? 1 : Music.mix(p).clip, rate: on ? rate : 1).allowsHitTesting(false)
                // a squarer clip is shown whole in the middle; a tall one fills the page only when it's nearly the page's
                // own shape, so just a sliver goes. Otherwise it's shown whole too, as Instagram does: the post 1 reel
                // (iPhone-shaped, on a page that stops above the comment bar) was zoomed in, its Saturday bar under the
                // buttons and its last line cut off (28 Nov)
                if tall, let a = num(dict(p["extra"])["aspect"]) {
                    clip.aspectRatio(a, contentMode: .fit)
                        .background { FeedPhoto(src: str(p["photo"]), fill: true) }
                } else if let a = num(dict(p["extra"])["aspect"]), a > 0 {
                    // measured against the phone's whole screen, not what's laid out: inside the status bar and home
                    // bar the page measured 0.52 and the iPhone-shaped post 1 reel showed at 90%, moved down (1.4.82's
                    // ignoresSafeArea alone didn't reach in here, 28 Nov)
                    // With the comment bar showing, the clip fills the space above its line and is cropped evenly from
                    // the middle, as Instagram does on screens taller than 9:16 (29 Nov, design/reel-controls/
                    // reel-fill-mockup: Instagram's post 1 reel sat ~9% bigger and higher than ours). Pinched clear,
                    // it stays exactly where it was: 1.4.86 re-sized it for the whole screen, which shrank a 9:16 clip
                    // back to the old shown-whole look, and its if/else built a new player that started again from
                    // the beginning (29 Nov, the owner's recording). One view chain, so the player is never rebuilt.
                    let screen = UIScreen.main.bounds.size
                    let room = screen.height - Self.barHeight
                    clip.aspectRatio(a, contentMode: Self.fills(aspect: a, in: CGSize(width: screen.width, height: room)) ? .fill : .fit)
                        .frame(width: screen.width, height: room).clipped()
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .background { FeedPhoto(src: str(p["photo"]), fill: true).frame(maxWidth: .infinity, maxHeight: .infinity).blur(radius: 24).clipped() }
                } else {
                    clip.background { FeedPhoto(src: str(p["photo"]), fill: true).frame(maxWidth: .infinity, maxHeight: .infinity).clipped() }
                }
            } else if let a = num(dict(p["extra"])["aspect"]), a > 0.62 {
                Color.clear.aspectRatio(a, contentMode: .fit).overlay { FeedPhoto(src: str(p["photo"]), fill: true) }.clipped()
            } else {
                FeedPhoto(src: str(p["photo"]), fill: true).frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
            }
            }
            // laid out on the whole screen, not inside the status bar and home bar: inside them the page measured
            // 0.52 wide to tall, so the iPhone-shaped post 1 reel (0.46) wasn't taken as the page's shape and was shown
            // shrunk to 90% in the middle (28 Nov, side by side with Instagram, which fills the screen with it)
            .ignoresSafeArea()
            .modifier(ZoomBy(zoom: zoom, on: on))
            Color.clear.contentShape(Rectangle())
                .onTapGesture { tapped(p, rx: rx) }
                // held: paused and cleared while the finger stays; a quarter of a second first, so a tap is a tap
                // and a swipe up to the next one is a swipe (a finger that moves lets go of it)
                .onLongPressGesture(minimumDuration: 0.25, maximumDistance: 24, perform: {}, onPressingChanged: { down in
                    holdWait?.cancel()
                    if down {
                        holdWait = Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(250))
                            guard !Task.isCancelled else { return }
                            withAnimation(.easeOut(duration: 0.15)) { held = true }
                        }
                    } else if held {
                        withAnimation(.easeOut(duration: 0.15)) { held = false }
                    }
                })
                .accessibilityLabel(paused ? "Play" : "Pause").accessibilityAddTraits(.isButton)
            // the left and right thirds: a tap is a tap as anywhere, but held it plays at 2× instead of pausing
            if on { fastSide(p, rx: rx) }
            // a workout sticker on the video opens its workout, over the taps that pause it (as on the feed)
            if on, !list(dict(p["extra"])["live"]).isEmpty { liveStickers(p) }
            // paused: everything stays where it was, with sound and play in the middle (as Instagram has it; it
            // used to clear the name, caption and buttons away, which read as something having gone wrong)
            // the dark strip under the line, always: the clip stops at the line whatever's showing over it
            bottomStrip
            if on && !held {
                // the top of the strip under the comment bar. Under the buttons since 30 Nov: its finger's place grew
                // upwards and reaches the bring-back button's corner, and a button should win where they meet.
                VStack { Spacer(); ReelBar(head: head, holding: $holding) }
                    .padding(.bottom, 68)
            }
            if !(on && (held || fast)) {
                // pinched clear, the comment bar and the line stay, as Instagram's do (29 Nov); only what's over the clip goes
                chrome(p, rx: rx, full: !clean)
                // (only the page showing: the ones either side, kept ready, each drew one too, and the UI test found three)
                if clean && on { backAgain }
            }
            if on && paused && !held { pausedButtons }
            if on && (fast || locked) { speedPill }
            if burst == id {
                HeartBurst().transition(.identity)
            }
        }
        .clipped()
        // the pinch on the whole page, not on each tap zone: there it was only taken where both fingers landed in
        // the same zone, so it "only sort of works here and there" (29 Nov, the owner's recording)
        .modifier(PinchWatch(on: on, zoom: zoom, ended: pinched))
    }

    /// With everything cleared off: one faint button at the bottom right to bring it back (a pinch does too).
    private var backAgain: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                Button { withAnimation(.easeOut(duration: 0.2)) { clean = false } } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
                        .frame(width: 42, height: 42).background(.black.opacity(0.35), in: Circle())
                }
                .buttonStyle(.plain).accessibilityLabel("Bring everything back")
            }
        }
        .padding(.trailing, 14).padding(.bottom, Self.barHeight + 12)   // just above the line, as Instagram's
        .transition(.opacity)
    }

    /// A tap on the video: pause or play; two quick ones, a like.
    private func tapped(_ p: JSON, rx: [JSON]) {
        let now = Date()
        if now.timeIntervalSince(lastTap) < 0.3 {
            // the second of two quick taps: a like, and the pause the first one made is taken back
            withAnimation(.easeOut(duration: 0.1)) { paused = pausedBefore }
            like(p, rx: rx)
            lastTap = .distantPast
        } else {
            pausedBefore = paused; lastTap = now
            withAnimation(.easeOut(duration: 0.12)) { paused.toggle() }
        }
    }

    /// The left and right thirds of the screen (the left too since 29 Nov, the owner's ask; the middle still holds to
    /// pause). Held a quarter of a second: 2× while the finger stays, everything cleared off. Slid down 60 points
    /// while held: locked at 2× (or, locked already, back to normal), once per hold.
    private func fastSide(_ p: JSON, rx: [JSON]) -> some View {
        HStack(spacing: 0) {
            speedZone(p, rx: rx)
            Spacer(minLength: 0)
            speedZone(p, rx: rx)
        }
    }

    /// Two fingers let go: pinched bigger clears the screen, and pinched bigger again brings it all back (29 Nov, the
    /// owner: "once in full screen should go out of it"); smaller brings it back too. A little less movement than
    /// before counts (1.15 and 0.87 were missed now and then).
    private func pinched(_ m: CGFloat) {
        let now: Bool
        if m > 1.08 { now = !clean } else if m < 0.92 { now = false } else { return }
        guard now != clean else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.easeOut(duration: 0.2)) { clean = now }
    }

    private func speedZone(_ p: JSON, rx: [JSON]) -> some View {
            Color.clear.contentShape(Rectangle())
                .frame(width: UIScreen.main.bounds.width / 3)
                .padding(.vertical, 110)   // not the back button at the top, nor the line and comment bar at the bottom
                .onTapGesture { tapped(p, rx: rx) }
                // alongside the pages' own swipe, not instead of it: as a plain gesture this took every touch that began
                // on the left or right third, so a swipe up or down only moved the reels from the middle or the very top
                // (the owner, 1.5.55, 18 Dec). A finger that moves before the quarter second is the pages' swipe; one
                // that holds still gets 2x, and the pages are then held (scrollDisabled) while it slides down to lock.
                .simultaneousGesture(LongPressGesture(minimumDuration: 0.25, maximumDistance: 24)
                    .sequenced(before: DragGesture(minimumDistance: 0))
                    .onChanged { v in
                        guard case .second(true, let drag) = v else { return }
                        if !fast {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            withAnimation(.easeOut(duration: 0.15)) { fast = true }
                        }
                        if let d = drag, d.translation.height > 60, !slid {
                            slid = true
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            withAnimation(.easeOut(duration: 0.15)) { locked.toggle() }
                        }
                    }
                    .onEnded { _ in
                        slid = false
                        withAnimation(.easeOut(duration: 0.15)) { fast = false }
                    })
                .accessibilityHidden(true)
    }

    /// "2× ▸▸" while held, with how to keep it; "2× 🔒" once locked, a tap to put it back to normal.
    private var speedPill: some View {
        VStack(spacing: 8) {
            Button { withAnimation(.easeOut(duration: 0.15)) { locked = false } } label: {
                HStack(spacing: 5) {
                    Text("2×").font(.subheadline.weight(.heavy))
                    Image(systemName: locked && !fast ? "lock.fill" : "forward.fill").font(.caption.weight(.bold))
                }
                .foregroundStyle(.white).padding(.horizontal, 13).padding(.vertical, 7)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.5))
            }
            .buttonStyle(.plain).allowsHitTesting(locked && !fast)
            .accessibilityLabel(locked ? "Playing at double speed, tap for normal speed" : "Playing at double speed")
            if fast {
                Text(locked ? "Slide down for normal speed" : "Slide down to keep it at 2×")
                    .font(.caption).foregroundStyle(.white.opacity(0.85)).shadow(color: .black.opacity(0.6), radius: 3)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top).padding(.top, 62)
        .transition(.opacity)
    }

    /// Paused: just the clip, with sound and play in the middle, on frosted glass (28 Nov, design/reel-controls).
    private var pausedButtons: some View {
        VStack(spacing: 22) {
            Button { muted.toggle() } label: {
                Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                    .contentTransition(.identity).animation(nil, value: muted)
                    .frame(width: 40, height: 40).modifier(Frosted())
            }
            .buttonStyle(.plain).accessibilityLabel(muted ? "Sound on" : "Sound off")
            Button { withAnimation(.easeOut(duration: 0.15)) { paused = false } } label: {
                Image(systemName: "play.fill").font(.system(size: 28, weight: .semibold)).foregroundStyle(.white).offset(x: 2)
                    .frame(width: 74, height: 74).modifier(Frosted())
            }
            .buttonStyle(.plain).accessibilityLabel("Play")
        }
        .transition(.opacity)
    }

    /// Round frosted glass, the video showing through it.
    private struct Frosted: ViewModifier {
        func body(content: Content) -> some View {
            content.background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.3), radius: 9, y: 4)
        }
    }

    private func like(_ p: JSON, rx: [JSON]) {
        let id = str(p["id"])
        if !rx.contains(where: { str($0["emoji"]) == "❤️" && str($0["user_id"]) == feed.me }) { Task { await feed.toggle(p, "❤️") } }
        // tapped again while it's still up: a fresh one
        burst = nil
        DispatchQueue.main.async { burst = id }
        Task { try? await Task.sleep(for: .milliseconds(1000)); if burst == id { burst = nil } }
    }

    // MARK: what's over the clip

    /// Under the line along the bottom, the comment bar's own dark strip: the clip stops at the line, as Instagram's
    /// does (29 Nov, design/reel-controls/reel-fill-mockup). Its top is the line.
    private var deletingShown: Binding<Bool> { Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }) }

    private var bottomStrip: some View {
        VStack(spacing: 0) {
            Spacer()
            Rectangle().fill(Color(white: 0.05)).frame(height: Self.barHeight)
                .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.1)).frame(height: 0.5) }
        }
        .allowsHitTesting(false)
    }

    /// What's over the clip. Not full (pinched clear): only the comment bar, everything above it gone but kept in its
    /// place, so the bar doesn't move.
    private func chrome(_ p: JSON, rx: [JSON], full: Bool) -> some View {
        let id = str(p["id"]), kind = str(p["kind"])
        let comments = feed.comments.filter { str($0["post_id"]) == id }.count
        let hearted = rx.contains { str($0["emoji"]) == "❤️" && str($0["user_id"]) == feed.me }
        return ZStack {
            // so the words read over a bright clip
            VStack { Spacer(); LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom).frame(height: 320) }
                .allowsHitTesting(false).opacity(full ? 1 : 0)
            VStack(spacing: 0) {
                Group {
                HStack {
                    Button { leave() } label: {
                        Image(systemName: "chevron.left").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white).shadow(radius: 3)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Back")
                    Spacer()
                }
                .padding(.leading, 8).padding(.top, 54)
                Spacer()
                HStack(alignment: .bottom, spacing: 12) {
                    about(p)
                    Spacer(minLength: 0)
                    // (23 Nov, design/repost-round-mockup.html: the app's own icons, a little more room between them)
                    // (23 Nov: 22 between two with no number, as Instagram's; a number sits tight under its icon and
                    // takes only its own height, so one with a number isn't spread further apart, "far apart with numbers?")
                    VStack(spacing: 20) {
                        rail(.heart, rx.isEmpty ? "" : "\(Set(rx.map { str($0["user_id"]) }).count)", tint: hearted ? Color(red: 1, green: 0.3, blue: 0.4) : .white, filled: hearted) { Task { await feed.toggle(p, "❤️") } }
                            .accessibilityLabel(hearted ? "Unlike" : "Like")
                        rail(.comment, comments == 0 ? "" : "\(comments)") { talking = PostBox(post: p) }.accessibilityLabel("Comments")
                        if Feed.canRepost(p) {
                            let again = feed.reposted.contains(id), reposts = feed.repostCounts[id] ?? 0
                            rail(.repost, reposts == 0 ? "" : "\(reposts)", tint: again ? Color.reposted : .white) {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred(); Task { await feed.toggleRepost(p) }
                            }
                            .accessibilityLabel(again ? "Reposted, tap to take back" : "Repost")
                        }
                        rail(.send, "") { sharing = PostBox(post: p) }.accessibilityLabel("Send to a friend")
                        rail(.save, (feed.saveCounts[id] ?? 0) == 0 ? "" : "\(feed.saveCounts[id] ?? 0)", filled: feed.saved.contains(id)) {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred(); Task { await feed.toggleSave(p) }
                        }
                        .accessibilityLabel(feed.saved.contains(id) ? "Saved, tap to take out" : "Save")
                        // the same choices the post has on the feed: yours to edit or delete, someone else's to hide or report
                        Menu {
                            Button { Task { await saveVideo(p) } } label: { Label("Save video", systemImage: "arrow.down.to.line") }
                            if str(p["owner"]) == feed.me {
                                Button { rewording = PostBox(post: p) } label: { Label("Edit", systemImage: "pencil") }
                                Button { Task { await feed.archive(p) }; dismiss() } label: { Label("Archive", systemImage: "archivebox") }
                                Button(role: .destructive) { deleting = PostBox(post: p) } label: { Label("Delete post", systemImage: "trash") }
                            } else {
                                Button { Profiles.shared.toggleMute(str(p["owner"])); dismiss() } label: { Label("Hide posts from \(feed.name(str(p["owner"])))", systemImage: "eye.slash") }
                                Button { reportOf = ReportTarget(user: str(p["owner"]), what: "Post: \(id)", kind: "post", target: id,
                                                                         text: [str(p["name"]), str(p["caption"])].filter { !$0.isEmpty }.joined(separator: "\n"), media: str(p["photo"]), video: Feed.video(p) != nil) } label: { Label("Report post", systemImage: "flag") }
                            }
                        } label: {
                            GlyphIcon(glyph: .more, size: 29).frame(width: 27, height: 27).foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.4), radius: 3).frame(width: 44).contentShape(Rectangle())
                        }
                        .menuOrder(.fixed).accessibilityLabel("More")
                        // no button for just the video: spreading two fingers does that, and its own button brings all this back
                    }
                }
                .padding(.horizontal, 14).padding(.bottom, 26)   // room for the line under it
                }
                .opacity(full ? 1 : 0).allowsHitTesting(full).accessibilityHidden(!full)
                HStack(spacing: 8) {
                    Button { talking = PostBox(post: p) } label: {
                        Text("Add a comment…").font(.subheadline).foregroundStyle(.white.opacity(0.6)).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16).padding(.vertical, 11).background(.white.opacity(0.08), in: Capsule())   // on the glass
                    }
                    .buttonStyle(.plain)
                    if kind != "photo" && kind != "moment" {
                        Button { recipe = PostBox(post: p) } label: {
                            Label(kind == "workout" ? "Do it" : kind == "meal" ? "Recipe" : "Have some", systemImage: kind == "workout" ? "play.fill" : "plus")
                                .font(.subheadline.weight(.bold)).foregroundStyle(Theme.onAccent)
                                .padding(.horizontal, 13).padding(.vertical, 10).background(Theme.accent, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12).padding(.bottom, 30)
            }
        }
        .transition(.opacity)
    }

    /// A symbol for the side of a reel, fitted to the same square whatever its own shape: drawn at one type size, the
    /// heart, the speech bubble, the paper plane and the three dots each came out a different size.
    private static func railIcon(_ symbol: String) -> some View {
        // the three dots are nothing but dots: stretched across the whole square they came out far heavier than the
        // other symbols' lines, so they're drawn narrower, in the middle of the same square
        // (23 Nov, "is the heart bit bigger?": it filled its whole square, where the drawn icons beside it leave a
        // margin, so it stood about a third bigger; 22 across matches their width)
        let w: CGFloat = symbol == "ellipsis" ? 19 : 22
        return Image(systemName: symbol).resizable().scaledToFit().fontWeight(.medium).frame(width: w, height: w).frame(width: 27, height: 27)
    }

    private func rail(_ symbol: String, _ count: String, tint: Color = .white, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            VStack(spacing: 9) {   // (number from icon as Instagram's, measured: about two-thirds of the icon's height to the figures' tops)
                Self.railIcon(symbol).foregroundStyle(tint)
                    .symbolEffect(.bounce, value: symbol)   // the heart, as it fills or empties
                Self.count(count)
            }
            .shadow(color: .black.opacity(0.4), radius: 3).frame(width: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// One of the app's own icons on the side of a reel, the same size as the heart.
    private func rail(_ glyph: Glyph, _ count: String, tint: Color = .white, filled: Bool = false, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            VStack(spacing: 9) {   // (number from icon as Instagram's, measured: about two-thirds of the icon's height to the figures' tops)
                // a filled one (the heart liked) as it is in the feed: the shadow white lines need over a photo turned
                // its red to a muddy pink with a dark rim (6 Dec)
                GlyphIcon(glyph: glyph, size: 29, filled: filled).foregroundStyle(tint)
                    .frame(width: 27, height: 27)
                    .shadow(color: .black.opacity(filled ? 0 : 0.4), radius: 3)
                Self.count(count).shadow(color: .black.opacity(0.4), radius: 3)
            }
            .frame(width: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// The number under an icon; nothing when there's none (23 Nov: its room kept empty spread the icons far apart on a
    /// reel with no likes yet, "by default they shouldn't have this much spacing").
    @ViewBuilder private static func count(_ n: String) -> some View {
        // (the line's own room above and below the figures trimmed: it held the next icon off by a few more points)
        if !n.isEmpty { Text(n).font(.caption.weight(.bold)).foregroundStyle(.white).monospacedDigit().frame(height: 11).padding(.top, -1) }
    }

    /// Who posted it (with Follow for someone you don't), its song, its caption, and the food or workout it's of.
    private func about(_ p: JSON) -> some View {
        let id = str(p["id"]), owner = str(p["owner"]), kind = str(p["kind"]), caption = feed.caption(p)
        let state = Follows.shared.state(owner)
        let stranger = owner != feed.me && !Friends.shared.people.contains { $0.id == owner } && state != .following
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Avatar(id: owner, size: 32).task { await Follows.shared.loadKnown() }
                Text(feed.name(owner)).font(.subheadline.weight(.heavy)).foregroundStyle(.white).lineLimit(1)
                if stranger {
                    Button(state == .requested ? "Requested" : "Follow") {
                        Task { if state == .none { await Follows.shared.follow(owner) } else { await Follows.shared.unfollow(owner) } }
                    }
                    .font(.caption.weight(.heavy)).foregroundStyle(.white).padding(.horizontal, 9).padding(.vertical, 4)
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(.white.opacity(0.8), lineWidth: 1.5)).buttonStyle(.plain)
                }
            }
            if let s = Music.of(p) {
                let playing = SongPlayer.shared.playing == "reel:" + id
                // its name opens the song (cover, name, sound on or off); the video carries on
                Button { songShown = SongShown(song: s, key: "reel:" + id) } label: {
                    Label(s.title + (playing ? "" : " · off"), systemImage: "music.note").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
                }
                .buttonStyle(.plain)
            }
            if !caption.isEmpty { Text(caption).font(.subheadline).foregroundStyle(.white).lineLimit(3).multilineTextAlignment(.leading) }
            // someone you don't follow: who you know that does
            if stranger, let k = Follows.shared.known[owner] {
                HStack(spacing: 6) {
                    Avatar(id: k.via, size: 18)
                    (Text("Followed by ") + Text(feed.name(k.via)).bold() + Text(k.n > 1 ? " and \(k.n - 1) more" : ""))
                        .font(.caption).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                }
            }
            if kind != "photo" && kind != "moment" {
                HStack(spacing: 8) {
                    Text(str(p["name"])).lineLimit(1)
                    Text(kind == "workout" ? "\(Int(num(dict(p["extra"])["minutes"]) ?? 0)) min" : "\(Fmt.int(num(p["kcal"]) ?? 0)) kcal").foregroundStyle(.white.opacity(0.75))
                    if let pr = num(dict(p["macros"])["p"]), pr > 0 { Text("\(Int(pr.rounded())) g protein").foregroundStyle(Theme.walk) }
                }
                .font(.caption.weight(.bold)).foregroundStyle(.white)
                .padding(.horizontal, 11).padding(.vertical, 7).background(.black.opacity(0.45), in: Capsule())
            }
        }
        .shadow(color: .black.opacity(0.35), radius: 3)
    }
}

/// The card shape a reel is cut to, laid out on the whole screen (status bar and home bar included)
private struct CardMask: View {
    let radius: CGFloat
    var body: some View { RoundedRectangle(cornerRadius: radius, style: .continuous).ignoresSafeArea() }
}

/// Where the reels are as a card being swiped back out. Only CardMotion reads x and y, so a finger moving them redraws
/// the card's place and nothing inside it; the viewer reads only taken (the pages stop scrolling), set as the swipe
/// starts and ends.
/// The reel page lying at the top of the pager (ReelsView.top). Not watched: nothing redraws when it changes.
final class TopPage { var id: String? }

struct TopPageKey: PreferenceKey {
    static var defaultValue: String? { nil }
    static func reduce(value: inout String?, nextValue: () -> String?) { value = value ?? nextValue() }
}

/// Says when its page is the one at the top of the pager (within a few points: at rest, not on the way past).
struct AtTop: ViewModifier {
    let id: String
    func body(content: Content) -> some View {
        content.background(GeometryReader { g in
            Color.clear.preference(key: TopPageKey.self, value: abs(g.frame(in: .named("reels")).minY) < 4 ? id : nil)
        })
    }
}

@Observable final class CardSlide {
    var x: CGFloat = 0
    var y: CGFloat = 0
    var taken = false
    @ObservationIgnored var from: CGFloat?   // how far the finger had gone when the swipe was taken up
    @ObservationIgnored var top: CGFloat = 0 // and how far up or down, so the card follows from there with no jump
}

/// The card: slides straight across with the finger, the size it is, square cornered (6 Dec, the owner: "no need to
/// make it small as it swipes off. Just swipes off to the side"; it shrank, rounded and drifted up and down before).
private struct CardMotion: ViewModifier {
    let card: CardSlide
    func body(content: Content) -> some View {
        content
            .mask { CardMask(radius: 0) }
            .offset(x: card.x, y: card.y)
    }
}

/// How far two fingers have the reel showing zoomed. Only ZoomBy reads scale; the viewer reads active (the pages stop
/// scrolling while they're on it), set as they land and lift.
@Observable final class Zoom {
    var scale: CGFloat = 1
    var active = false
}

/// The reel showing, zoomed while two fingers are on it, back with a spring when they lift.
private struct ZoomBy: ViewModifier {
    let zoom: Zoom
    let on: Bool
    func body(content: Content) -> some View {
        let s = on ? min(4, max(1, zoom.scale)) : 1
        return content
            .scaleEffect(s)
            .animation(.snappy(duration: 0.25), value: s == 1)
    }
}

/// Two fingers anywhere on a reel's page. Its own gesture state here (reset by the system if the pinch is cut short),
/// handed to the Zoom as it changes; when the fingers lift, how far they went goes to ended.
private struct PinchWatch: ViewModifier {
    let on: Bool
    let zoom: Zoom
    let ended: (CGFloat) -> Void
    @GestureState private var pinch: CGFloat = 1
    func body(content: Content) -> some View {
        content
            .simultaneousGesture(MagnifyGesture()
                .updating($pinch) { v, s, _ in s = v.magnification }
                .onEnded { v in ended(v.magnification) }, including: on ? .all : .subviews)
            .onChange(of: pinch) { _, now in
                zoom.scale = now
                let active = now != 1
                if zoom.active != active { zoom.active = active }
            }
    }
}

/// Where a playing video has got to. Its own small thing so that the line showing it can redraw twenty times a
/// second without the whole viewer doing so.
@Observable final class Playhead {
    var at: Double = 0
    var length: Double = 0
}

/// The fine line along the bottom of a video, as Instagram has: how far through it is. Put a finger on it and it
/// thickens, the video holds on the moment under the finger, and the time shows; lift, and it plays on from there.
struct ReelBar: View {
    let head: Playhead
    @Binding var holding: Double?

    var body: some View {
        let length = max(head.length, 0.01), now = holding ?? head.at
        VStack(spacing: 6) {
            if let h = holding {
                Text(clock(h) + " / " + clock(length)).font(.caption.weight(.bold)).monospacedDigit().foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 5).background(.black.opacity(0.55), in: Capsule())
            }
            GeometryReader { g in
                let w = g.size.width, tall: CGFloat = holding == nil ? 2 : 6
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.28)).frame(height: tall)
                    Capsule().fill(.white.opacity(holding == nil ? 0.85 : 1)).frame(width: max(tall, w * CGFloat(min(1, now / length))), height: tall)
                }
                .frame(height: 18)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in holding = Double(min(1, max(0, v.location.x / max(1, w)))) * length }
                    .onEnded { _ in holding = nil })
                .animation(.easeOut(duration: 0.15), value: holding == nil)
            }
            // 30 Nov, the owner: "hard to scrub… swiping back… not registering" half the time. The finger's place
            // was 18 points round the line, so one landing a little above it missed, and sideways that's the swipe
            // back. Now 44 tall, all of the extra above the line (which stays where it was), and the swipe back
            // leaves the bottom 150 alone.
            .frame(height: 44)
        }
        .padding(.horizontal, 12)
        .accessibilityLabel("How far through").accessibilityValue(clock(now) + " of " + clock(length))
    }

    private func clock(_ s: Double) -> String { String(format: "%d:%02d", Int(max(0, s)) / 60, Int(max(0, s)) % 60) }
}
