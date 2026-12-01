import AVFoundation
import SwiftUI

/// Choosing a song in the editor's sheet (design/editor-panels-mockup.html, 3), in the way of Instagram's since 30 Nov
/// (design/song-picker-insta-mockup.html, the owner's screenshot): a search pill, pill tabs (For you, Saved, the
/// moods), each song's cover, the app's save mark on each, and a bar along the bottom for the one picked. Heard as it's
/// picked, and the part of it dragged along its wave, as before.
struct SongChooser: View {
    @Binding var picked: Song?
    /// The sheet grown, for more of the list (30 Nov): scrolled along, or the bar dragged up; down again, back.
    @Binding var tall: Bool
    /// How far a finger has the sheet moved, while it's moving (up, more; down, less).
    @Binding var lift: CGFloat
    let hearing: () -> Void
    let left: () -> Void
    /// The bar's arrow: put the picked song on the video (as the sheet's tick does).
    let use: () -> Void
    /// What sits under the grab bar, over the search (1 Dec: Cancel and the title, as a sheet of its own on a post).
    var top: AnyView? = nil
    /// A sheet of its own (a post, the composer, a story): the system sheet grows and shrinks with the finger, as the
    /// list scrolls or the bar's dragged, so none of this one's own moving (1 Dec, the owner: "a delay then it moves").
    var native: Bool = false
    /// A panel of its own (SongPicker): pulled down from rest, it closes (1 Dec).
    var closeDown: (() -> Void)? = nil
    @State private var words = ""
    @State private var tab = SongSearch.forYou
    @State private var saved: [String] = SongShelf.saved
    @State private var used: [String] = SongShelf.used
    @State private var grewAt = Date.distantPast
    /// When a finger last moved the sheet: a song under it isn't picked by that same touch (1 Dec).
    @State private var movedAt = Date.distantPast
    /// Grown: a finger on the list, how far it's pulled down past its top, and the list's height (1 Dec).
    @State private var holding = false
    @State private var over: CGFloat = 0
    @State private var listHigh: CGFloat = 400

    private var player: SongPlayer { SongPlayer.shared }

    var body: some View {
        VStack(spacing: 0) {
            grabBar
            if let top { top }
            search
            tabs
            list
        }
        .onDisappear { leave() }
    }

    /// The bar along the top (30 Nov: the search sat right on the sheet's edge): drag it up for more, down for less.
    private var grabBar: some View {
        Capsule().fill(ProInk.off).frame(width: 36, height: 5)
            .frame(maxWidth: .infinity).frame(height: 20)
            .contentShape(Rectangle())
            // (in the screen's space: in its own, the bar moved with the sheet under the finger and it shook, 1 Dec)
            .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .global)
                .onChanged { (v: DragGesture.Value) in lift = -v.translation.height; movedAt = Date() }
                .onEnded { (v: DragGesture.Value) in settle(-v.predictedEndTranslation.height) }, including: native ? .subviews : .all)
            .onTapGesture { grow(!tall) }
            .accessibilityElement()
            .accessibilityLabel(tall ? "Show less" : "Show more songs")
            .accessibilityAddTraits(.isButton)
    }

    private func grow(_ on: Bool) {
        guard on != tall else { return }
        if on { grewAt = Date() }
        withAnimation(.snappy) { tall = on; lift = 0 }
    }

    /// A finger let go: far enough (or flicked) one way, it goes that way; otherwise back as it was.
    private func settle(_ up: CGFloat) {
        if !tall, up < -120, let closeDown { closeDown(); return }
        let on: Bool = tall ? up > -80 : up > 50
        if on && !tall { grewAt = Date() }
        withAnimation(.snappy) { tall = on; lift = 0 }
    }

    /// Up the list at rest: the sheet comes with the finger from the first move, the list itself still till it's grown.
    private var lifting: some Gesture {
        // (in the screen's space, as the bar's: the list moves with the sheet as it grows)
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { (v: DragGesture.Value) in
                guard !tall, abs(v.translation.height) > abs(v.translation.width) else { return }
                // (a panel of its own moves down with the finger too, to close)
                lift = closeDown == nil ? max(0, -v.translation.height) : -v.translation.height
                movedAt = Date()
            }
            .onEnded { (v: DragGesture.Value) in
                guard !tall else { return }
                settle(-v.predictedEndTranslation.height)
            }
    }

    /// The list moved: scrolled along, the sheet grows; pulled down past its top, it comes back down.
    private func scrolled(_ y: CGFloat) {
        // (iOS 18 on, the sheet comes with the finger instead: pulled)
        if #available(iOS 18.0, *) { return }
        // (only the pull down, and not in the moment it grows: 30 Nov it dropped back just after growing)
        guard !native, tall, y > 60, Date().timeIntervalSince(grewAt) > 0.6 else { return }
        grow(false)
    }

    /// Grown, the list pulled down past its top: the sheet comes down with the finger, the list held still in it.
    /// How far the finger's gone is worked back from the list's stretch (a scroll view's: stretch = (1 - 1 / (finger
    /// * 0.55 / height + 1)) * height).
    private func pulled(_ o: CGFloat) {
        over = o
        guard !native, tall, holding, Date().timeIntervalSince(grewAt) > 0.6 else { return }
        let h: CGFloat = max(100, listHigh)
        let s: CGFloat = min(o, h * 0.95)
        lift = -(s * h / (0.55 * (h - s)))
        movedAt = Date()
    }

    /// A finger on the list or off it: let go pulled down, the sheet goes down if it's far enough, back up if not.
    private func touching(_ on: Bool) {
        holding = on
        guard !on, tall, lift < 0, !native else { return }
        settle(lift)
    }

    private var search: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 14)).foregroundStyle(ProInk.quiet)
            TextField("Search songs", text: $words).font(.system(size: 15)).autocorrectionDisabled()
            if !words.isEmpty {
                Button { words = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(ProInk.quiet).frame(width: 30, height: 36)
                }
                .buttonStyle(.plain).accessibilityLabel("Clear the search")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
        .background(Color(white: 0.17), in: Capsule())
        .padding(.horizontal, 16).padding(.top, 2)
    }

    private var tabs: some View {
        let names: [String] = [SongSearch.forYou, SongSearch.saved] + Music.moods
        let searching: Bool = !words.trimmingCharacters(in: .whitespaces).isEmpty
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(names, id: \.self) { (name: String) in tabPill(name, on: name == tab && !searching) }
            }
            .padding(.horizontal, 16)
        }
        .frame(height: 48)
    }

    private func tabPill(_ name: String, on: Bool) -> some View {
        Button {
            words = ""
            tab = name
        } label: {
            Text(name).font(.system(size: 14, weight: .semibold))
                .foregroundStyle(on ? Color.black : Color.white)
                .padding(.horizontal, 14).frame(height: 32)
                .background(on ? Color.white : Color(white: 0.17), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var list: some View {
        let found: [Song] = SongSearch.list(Music.all, tab: tab, words: words, saved: saved, used: used)
        let empty: String = tab == SongSearch.saved && words.isEmpty ? "Tap the mark on a song to keep it here." : "No songs found."
        return ScrollView {
            LazyVStack(spacing: 0) {
                // where the list's top is, as it scrolls
                Color.clear.frame(height: 0)
                    .onGeometryChange(for: CGFloat.self) { (g: GeometryProxy) -> CGFloat in g.frame(in: .named("songList")).minY } action: { (y: CGFloat) in scrolled(y) }
                if found.isEmpty { ProHint(words: empty).frame(height: 44) }
                ForEach(found, id: \.id) { (song: Song) in row(song) }
            }
            // pulled down past its top while grown, the list stays put in the sheet as the sheet comes down (1 Dec)
            .offset(y: tall && holding && !native ? -over : 0)
            .padding(.horizontal, 16)
        }
        .coordinateSpace(name: "songList")
        .modifier(ScrollPull(pulled: { (o: CGFloat) in pulled(o) }, touching: { (on: Bool) in touching(on) }))
        .onGeometryChange(for: CGFloat.self) { (g: GeometryProxy) -> CGFloat in g.size.height } action: { (h: CGFloat) in listHigh = h }
        // at rest the sheet moves, not the list; grown, the list scrolls
        .scrollDisabled(!tall && !native)
        .simultaneousGesture(lifting, including: native ? .subviews : .all)
        // a gap under the tabs, so the first title never sits against them
        .contentMargins(.top, 8, for: .scrollContent)
        // songs going up stop a little under the tabs, a plain gap (1 Dec, the owner, for the fade of 30 Nov)
        .clipped()
        .padding(.top, 6)
        // the bar for the one picked sits over the foot of the list, and the list scrolls clear of it
        .safeAreaInset(edge: .bottom, spacing: 0) { nowBar }
    }

    @ViewBuilder private func row(_ song: Song) -> some View {
        let chosen: Song? = picked?.id == song.id ? picked : nil
        titleRow(song, chosen: chosen)
        if let chosen { partRow(chosen) }
    }

    private func titleRow(_ song: Song, chosen: Song?) -> some View {
        let on: Bool = chosen != nil
        let sounding: Bool = player.playing == Self.key(song)
        let kept: Bool = saved.contains(song.id)
        return HStack(spacing: 12) {
            Button { tapped(song) } label: {
                HStack(spacing: 12) {
                    SongCover(song: song, size: 46)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            if sounding { Image(systemName: "waveform").font(.system(size: 12, weight: .bold)) }
                            Text(song.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                        }
                        .foregroundStyle(on ? Self.pink : Color.white)
                        Text(song.byline + " · " + MultiClipEditor.clock(Self.length(song)))
                            .font(.system(size: 13)).foregroundStyle(ProInk.quiet).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 60).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(song.title)
            .accessibilityAddTraits(on ? .isSelected : [])
            // the app's own save mark, as on a reel (30 Nov, the owner: "use our save icon")
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                SongShelf.toggle(song.id)
                saved = SongShelf.saved
            } label: {
                GlyphIcon(glyph: .save, size: 22, filled: kept).foregroundStyle(.white)
                    .frame(width: 40, height: 60).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(kept ? "Saved, tap to take out" : "Save \(song.title)")
        }
    }

    /// The one picked, along the bottom: its cover and name, the part that'll play, pause or play, and the arrow that
    /// puts it on the video.
    @ViewBuilder private var nowBar: some View {
        if let song = picked {
            let sounding: Bool = player.playing == Self.key(song)
            let from: Double = Music.long[song.id] == nil ? 0 : song.from
            HStack(spacing: 11) {
                SongCover(song: song, size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    Text(song.byline + " · " + MultiClipEditor.clock(from) + " – " + MultiClipEditor.clock(from + Self.plays(song, from: from)))
                        .font(.system(size: 12.5)).foregroundStyle(ProInk.quiet).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button { tapped(song) } label: {
                    Image(systemName: sounding ? "pause.fill" : "play.fill").font(.system(size: 19)).foregroundStyle(.white)
                        .frame(width: 40, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(sounding ? "Pause" : "Play")
                Button { use() } label: {
                    Image(systemName: "arrow.right").font(.system(size: 18, weight: .bold)).foregroundStyle(.black)
                        .frame(width: 42, height: 42).background(Color.white, in: Circle())
                }
                .buttonStyle(.plain).accessibilityLabel("Use \(song.title)")
            }
            .padding(.horizontal, 9).frame(height: 60)
            .background(Color(white: 0.24), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    @ViewBuilder private func partRow(_ song: Song) -> some View {
        if let long = Music.long[song.id], long.len > Song.part + 2 {
            PartWindow(levels: SongSearch.levels(long.wave), length: long.len, start: song.from,
                       moved: { (at: Double) in movePart(at, length: long.len) },
                       ended: { hearPart() })
                .padding(.leading, 58).padding(.bottom, 8)
        } else {
            ProHint(words: "This one has the one part, \(Int(Self.plays(song, from: 0))) seconds. It goes round to the end of your video.")
                .padding(.leading, 58).frame(height: 42)
        }
    }

    private static let pink = Color(red: 1, green: 0.56, blue: 0.74)

    private static func key(_ song: Song) -> String { "edit:" + song.id }

    /// How long the song is, as the row says: its longer clip, or the part.
    private static func length(_ song: Song) -> Double { Music.long[song.id]?.len ?? Song.part }

    /// How much of it plays.
    private static func plays(_ song: Song, from: Double) -> Double {
        guard let long = Music.long[song.id] else { return Song.part }
        return max(0, min(Song.part, long.len - from))
    }

    private func tapped(_ song: Song) {
        // (the touch that just moved the sheet isn't a tap on the song it started on)
        if Date().timeIntervalSince(movedAt) < 0.35 { return }
        hearing()
        if let chosen = picked, chosen.id == song.id {
            if player.playing == Self.key(chosen) {
                player.stop()
                Sound.on(.moviePlayback)   // (a song stopped switches the phone's sound off: the editor still wants it)
            } else {
                player.play(chosen, key: Self.key(chosen), loop: true)
            }
            return
        }
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(.snappy(duration: 0.25)) { picked = song }
        player.play(song, key: Self.key(song), loop: true)
    }

    private func movePart(_ at: Double, length: Double) {
        guard var song = picked else { return }
        song.start = SongSearch.start(at, length: length)
        picked = song
    }

    private func hearPart() {
        guard let song = picked else { return }
        hearing()
        player.play(song, key: Self.key(song), loop: true)
    }

    private func leave() {
        if player.playing?.hasPrefix("edit:") == true { player.stop() }
        // (a song stopped switches the phone's sound off: the editor says whether it still wants it)
        left()
    }
}

/// The 30 seconds of a song that'll play, dragged along its wave.
private struct PartWindow: View {
    let levels: [Float]
    let length: Double
    let start: Double
    let moved: (Double) -> Void
    let ended: () -> Void
    @State private var from: Double?
    @State private var scrolling = false
    @GestureState private var touching = false

    private static let pink = Color(red: 1, green: 0.56, blue: 0.74)

    var body: some View {
        GeometryReader { g in
            window(g.size)
        }
        .frame(height: 42)
        .accessibilityElement()
        .accessibilityLabel("The part of the song")
        .accessibilityValue("From \(MultiClipEditor.clock(start))")
        .accessibilityAdjustableAction { (direction: AccessibilityAdjustmentDirection) in
            moved(direction == .increment ? start + 5 : start - 5)
            ended()
        }
    }

    private func window(_ size: CGSize) -> some View {
        let w: CGFloat = max(size.width, 1), h: CGFloat = size.height
        let wide: CGFloat = w * CGFloat(min(1, Song.part / max(length, 1)))
        let x: CGFloat = w * CGFloat(start / max(length, 1))
        return ZStack(alignment: .topLeading) {
            ProWave(levels: levels, colour: Color(white: 0.23))
            ProWave(levels: levels, colour: Self.pink)
                .mask(alignment: .leading) { Rectangle().frame(width: wide).offset(x: x) }
            RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color.white, lineWidth: 2)
                .frame(width: wide, height: h).offset(x: x)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 1, coordinateSpace: .local) { (p: CGPoint) in jumped(p.x, width: w, left: x, wide: wide) }
        // (alongside the list's own scroll, and only for a sideways finger)
        .simultaneousGesture(DragGesture(minimumDistance: 8)
            .updating($touching) { _, on, _ in on = true }
            .onChanged { (v: DragGesture.Value) in dragged(v, width: w, x: x, wide: wide) }
            .onEnded { _ in letGo() })
        .onChange(of: touching) { (_: Bool, on: Bool) in
            if !on { letGo() }
        }
    }

    private func dragged(_ v: DragGesture.Value, width: CGFloat, x: CGFloat, wide: CGFloat) {
        if scrolling { return }
        if from == nil {
            if abs(v.translation.height) > abs(v.translation.width) {
                scrolling = true
                return
            }
            let inside: Bool = v.startLocation.x >= x - 8 && v.startLocation.x <= x + wide + 8
            // (outside the window: it comes to the finger)
            from = inside ? start : Double((v.startLocation.x - wide / 2) / width) * length
        }
        moved((from ?? start) + Double(v.translation.width / width) * length)
    }

    private func jumped(_ x: CGFloat, width: CGFloat, left: CGFloat, wide: CGFloat) {
        let inside: Bool = x >= left - 8 && x <= left + wide + 8
        if !inside { moved(Double((x - wide / 2) / width) * length) }
        ended()
    }

    private func letGo() {
        scrolling = false
        guard from != nil else { return }
        from = nil
        ended()
    }
}

/// A list's pull past its top and whether a finger's on it, from the scroll view itself (iOS 18; before, nothing).
private struct ScrollPull: ViewModifier {
    let pulled: (CGFloat) -> Void
    let touching: (Bool) -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
                .onScrollGeometryChange(for: CGFloat.self) { (g: ScrollGeometry) -> CGFloat in
                    max(0, -(g.contentOffset.y + g.contentInsets.top))
                } action: { (_: CGFloat, o: CGFloat) in pulled(o) }
                .onScrollPhaseChange { (_: ScrollPhase, now: ScrollPhase) in touching(now == .interacting) }
        } else {
            content
        }
    }
}
