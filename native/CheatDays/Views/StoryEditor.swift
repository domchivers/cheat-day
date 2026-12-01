import AVFoundation
import Photos
import PhotosUI
import SwiftUI

/// The story editor, Instagram's way: text with fonts, colours, a highlight, alignment and glow; the app's own stickers
/// (your food, macros, streak, calories left, a workout, a poll, the time, your suburb, a mention) and emoji; drawing
/// with pen, marker, neon and eraser; filters you swipe through; and for videos, trimming and sound on or off.
/// Anything placed can be dragged, pinched, twisted, snapped to the middle and dragged to the bin.
struct StoryEditor: View {
    let image: UIImage?
    let video: URL?
    /// 9:16 for a story; 4:5 for a feed post, which gets everything baked into its photo.
    var aspect: CGFloat = StoryArt.aspect
    /// An Aa story (words on a colour): open on writing, with the keyboard up.
    var startWriting = false
    var close: () -> Void
    var posted: () -> Void = {}
    /// A feed post: the finished photo, with everything on it, instead of sharing to a story.
    var finish: ((UIImage) -> Void)? = nil
    /// A feed post's video: the filter, the part kept and whether its sound is off, for the post to be made with.
    /// Then the part of the picture kept (fractions from the top left; nil for all of it) and the shape that makes.
    var finishVideo: ((ClipEdit) -> Void)? = nil
    /// The shape picked the last time this clip was in the editor, to open on.
    var startShape: CGFloat? = nil
    /// One of several photos in a post, after the first: it keeps the first one's shape.
    var lockShape = false
    /// Open on one of the tools ("text", "stickers", "draw", "filters", "adjust"): New post's own row of tools
    /// leads straight into it.
    var startTool: String? = nil
    /// A clip's first frame, when whoever opens the editor already has it: shown at once, under the player.
    var startPoster: UIImage? = nil
    /// What was done to this clip the last time it was in the editor: opened again as it was left.
    var startEdit: ClipEdit? = nil
    /// Things already placed when it opens (someone's story being added to yours: their picture and their name).
    var startItems: [JSON] = []
    /// A story you're tagged in (StoryReshare): its picture, and what stays live over that (its GIFs, 22 Nov). A card
    /// to start; tapped past its last look it's the whole of yours, and a tap on that makes it the card again, all in
    /// the one editor (22 Nov: an editor for each way dimmed the screen and lost the song, undo and what was added).
    var theirStory: (whole: UIImage, on: [JSON])? = nil
    /// The picture behind is only a soft copy of what's on it (a story or post put on yours): a tap on it does nothing.
    /// It went through the picture's looks, so a quick tap that missed the card framed and shrank the blur (18 Nov).
    var softBackground = false
    /// A post's photo: the editor as it's left (what's on it, its look, where it sits, its turns), handed over just
    /// before the finished picture, for opening it again the same.
    var photoKept: ((ClipEdit) -> Void)? = nil
    /// A post's video: its song, and how loud the song and the video's own sound are, chosen here with the video
    /// playing (Audio), as Instagram has it. They're the post's own, kept by whoever opened the editor.
    var postSong: Binding<Song?>? = nil
    var postSongVol: Binding<Double>? = nil
    var postClipVol: Binding<Double>? = nil
    private var forPost: Bool { finish != nil || finishVideo != nil }
    /// A post's clip: its own frame to zoom and move in, and everything on it made part of the video.
    private var clipOnly: Bool { finishVideo != nil }
    /// A post's photo: the shape picked for it (portrait 4:5 to start, as Instagram's is), else the editor's own.
    @State private var shape: CGFloat?
    /// A post's clip goes in a tall 9:16 frame, the shape videos are watched in, whatever shape it was filmed
    /// (it's placed in the frame; the frame doesn't take its shape); a photo starts at the editor's own shape.
    private var ratio: CGFloat { shape ?? (clipOnly ? 9.0 / 16.0 : aspect) }
    private static let shapes: [(name: String, ratio: CGFloat)] = [("Portrait 4:5", 4.0 / 5.0), ("Tall 3:4", 3.0 / 4.0), ("Square 1:1", 1), ("Landscape 16:9", 16.0 / 9.0)]
    /// The photo's own shape, within what the feed shows (no taller than 4:5, no wider than 1.91:1).
    private var ownShape: CGFloat? { image.map { min(1.91, max(0.75, $0.size.width / max($0.size.height, 1))) } }
    /// The clip's own shape, from its first frame.
    private var clipShape: CGFloat? { poster.map { $0.size.width / max($0.size.height, 1) } }
    /// Where the clip was dragged to, as fractions of the frame (the frame's size on screen isn't known when sharing).
    @State private var clipMove: CGSize = .zero
    private func nextShape() {
        var all = Self.shapes
        if clipOnly {
            all.insert(("Tall 9:16", 9.0 / 16.0), at: 0)
            if let o = clipShape, !all.contains(where: { abs($0.ratio - o) < 0.02 }) { all.insert(("Original", o), at: 0) }
        } else if let o = ownShape, !all.contains(where: { abs($0.ratio - o) < 0.02 }) { all.append(("Original", o)) }
        let i = all.firstIndex { abs($0.ratio - ratio) < 0.02 } ?? 0, next = all[(i + 1) % all.count]
        withAnimation(.snappy) { shape = next.ratio; bgScale = 1; bgOffset = .zero; bgSpin = 0; clipMove = .zero; clipCovers = true }
        flash(next.name)
    }

    /// The clip's size when it just fills a frame cw by ch.
    private func clipFill(_ cw: CGFloat, _ ch: CGFloat) -> CGSize {
        let v = clipShape ?? (cw / ch)
        return v > cw / ch ? CGSize(width: ch * v, height: ch) : CGSize(width: cw, height: cw / v)
    }
    /// A pinch, a turn or a drag on the clip: it's where the fingers put it (the clip itself keeps it in reach and
    /// catches it at the frame's middle and edges). Whether it still covers the whole frame is noted, for the video
    /// to be made by cutting a piece from the picture when it does, and by laying the picture on black when not.
    private func moveClip(_ sc: CGFloat, _ off: CGSize, _ deg: Double, cw: CGFloat, ch: CGFloat) {
        let f = clipFill(cw, ch), s = min(10, max(0.25, sc))
        bgSpin = deg
        bgScale = s; bgOffset = off   // no animation: the clip is already there, under the fingers
        clipMove = CGSize(width: off.width / cw, height: off.height / ch)
        let mx = (f.width * s - cw) / 2, my = (f.height * s - ch) / 2
        clipCovers = deg == 0 && mx >= -0.5 && my >= -0.5 && abs(off.width) <= mx + 0.5 && abs(off.height) <= my + 0.5
    }
    @State private var clipCovers = true
    /// The part of the clip's picture showing in the frame, as fractions from its top left; nil when that's all of it.
    private var clipCrop: CGRect? {
        let r = ratio, f = clipFill(r, 1), s = bgScale
        let w = f.width * s, h = f.height * s
        let x = ((w - r) / 2 - clipMove.width * r) / w, y = ((h - 1) / 2 - clipMove.height) / h
        let cut = CGRect(x: max(0, x), y: max(0, y), width: min(1, r / w), height: min(1, 1 / h))
        return cut.width > 0.995 && cut.height > 0.995 ? nil : cut
    }

    enum Mode { case none, text, draw, filters, trim, adjust }
    @State private var mode: Mode = .none
    @State private var items: [JSON] = []
    @State private var strokes: [JSON] = []
    @State private var current: [CGPoint] = []
    @State private var filter = "Normal"
    // Adjust: each slider that's off its rest, by its letter; the one being slid; and, for a clip, the sliders as
    // they were when a finger last lifted (the player is rebuilt for a new look, too much to do for every step)
    @State private var tune: [String: Double] = [:]
    @State private var tool: String?
    @State private var settled: [String: Double] = [:]
    @State private var turns = 0   // a post's clip, turned by quarters to the right (a photo is itself turned)
    // a smaller copy of the photo, drawn through the look while a slider is moving (the full one each step lagged
    // behind the finger); the full one is drawn when the finger lifts
    @State private var lite: UIImage?
    @State private var sliding = false
    /// The look without Straighten: on a photo that's a turn of the picture on screen, done as the slider moves,
    /// not a new picture made for every degree.
    private var flatLook: String { StoryArt.look(filter, tune.filter { $0.key != "t" }) }
    @State private var comparing = false   // a finger held on the photo in Adjust: the photo as it came
    private var look: String { StoryArt.look(filter, tune) }
    private var clipLook: String { StoryArt.look(filter, settled) }
    @State private var preview: UIImage?
    @State private var work: UIImage?   // the photo at screen size: filtering and drawing a 4000-pixel one lagged
    @State private var bgStyle = 0      // the photo behind's look (bgStyles): tap it for the next
    @State private var photoTurns = 0     // quarter turns given to the photo
    @State private var owedTurns = 0      // turns it had when last left, to give it again once it's ready
    @State private var thumbs: [String: UIImage] = [:]
    // the photo itself, pinched and moved
    @State private var bgScale: CGFloat = 1
    @State private var bgOffset: CGSize = .zero
    @State private var bgSpin: Double = 0   // turned by two fingers, in degrees to the right
    // the look the clip's frames are drawn through: a slider writes to it directly, without this whole screen being
    // worked out again for each step (see LoopingVideo.box)
    @State private var lookBox = LoopingVideo.Look()
    // the same for a photo: the look its sliders are giving it, read by the picture on screen (see LivePhoto)
    @State private var photoBox = PhotoLook()
    // where the clip had got to when last heard from, to tell when it's gone round to its start again
    @State private var clipClock = ClipClock()
    // The clip's length and the part of it kept are known, so its player can be made. Made the moment the editor
    // opened, it was made again a millisecond later when the length arrived (the part to play is part of how it's
    // set up), and again if a kept part was put back: two or three players taken down and built in a row, each
    // wanting the phone's video decoders while the one before still held them.
    @State private var clipReady = false
    // a story's song (a post's is chosen where the post is written up): it plays while the story's being made, and
    // goes with the story as one of the things on it, to be played when the story's watched
    @State private var storySong: Song?
    @State private var choosingSong = false
    @State private var mixing = false   // a post's video: the song's name and the two volumes, over the playing video
    @State private var justPicked = false
    @State private var restored = false
    /// The song on it: a post's video's (kept by the post), or a story's.
    private var song: Song? { postSong.map { $0.wrappedValue } ?? storySong }
    private func setSong(_ s: Song?) { if let postSong { postSong.wrappedValue = s } else { storySong = s } }
    private var songLevel: Float { Float(postSongVol?.wrappedValue ?? 1) }
    private var clipLevel: Float { Float(postClipVol?.wrappedValue ?? 1) }   // with a song on it or not
    @State private var songSeed = Int.random(in: 0..<10_000)
    /// A song put forward for a story that has none: by what's on it (a workout sticker, something lively from Gym;
    /// food or its numbers, something easy from Chill), else by the hour (bright in the morning and through the
    /// day, easy at night). Which one of that kind changes each time the editor's opened.
    private var suggested: Song? {
        guard !forPost, storySong == nil, image != nil || video != nil else { return nil }
        let kinds = Set(items.map { str($0["type"]) }), hour = Calendar.current.component(.hour, from: Date())
        let mood = kinds.contains("workout") ? "Gym" : (kinds.contains("food") || kinds.contains("macros")) ? "Chill" : hour >= 20 || hour < 6 ? "Chill" : "Upbeat"
        let pool = Music.all.filter { $0.mood == mood }
        return pool.isEmpty ? nil : pool[songSeed % pool.count]
    }
    @State private var grab = Grab()   // what fingers have hold of on the story, and what they've done to it
    // something placed, being moved
    @State private var active: Int?
    @State private var snapX = false
    @State private var snapY = false
    @State private var overBin = false
    // text being written
    @State private var editing: Int?
    @State private var draft = ""
    @State private var font = "classic"
    @State private var color = "FFFFFF"
    @State private var highlight = false
    @State private var align = "center"
    @State private var glow = false
    /// The text with no soft shadow behind it (18 Nov): the "A" button goes shadow, highlight, plain.
    @State private var plain = false
    @State private var size: Double = 30
    @FocusState private var typing: Bool
    // drawing
    @State private var pen = "pen"
    @State private var penColor = "FFFFFF"
    @State private var penWidth: Double = 0.014
    // video
    @State private var muted = false
    @State private var length: Double = 0
    @State private var range: ClosedRange<Double> = 0...30
    @State private var scrub: Double?   // the moment under a finger on the trim strip
    @State private var grabbed: Double?   // where an end of the trim was when a finger caught it
    @State private var frames: [UIImage] = []
    @State private var poster: UIImage?   // the video's first frame, shown while the player gets going
    // sheets
    @State private var stickers = false
    @State private var choosingPhoto = false   // a picture of your own, as a sticker
    @State private var photoPick: PhotosPickerItem?
    @State private var addingPhotos = false       // more photos onto this one
    @State private var photoPicks: [PhotosPickerItem] = []
    @State private var picked: String?   // a tile from the tray, added once the tray has closed
    @State private var food = false
    @State private var choosingRecipe = false   // a saved meal being picked for a recipe sticker
    @State private var choosingWorkout = false   // a recent workout being picked for a workout sticker
    @State private var lastLook = Date.distantPast   // when their story last changed look, so taps can't outrun it
    @State private var polling = false
    @State private var mentioning = false
    @State private var moreTools = false   // the tools' column opened to all of them
    @State private var typingSticker: String?   // a question or a hashtag being typed in
    @State private var stickerText = ""
    @State private var note: String?
    @State private var canvasWidth: CGFloat = 360
    @State private var history: [(items: [JSON], strokes: [JSON], whole: Bool)] = []   // for Undo, newest last
    @State private var wholeUp = false   // their story is the whole of yours, not a card
    @State private var theirCard: JSON?  // the card as it was, while it isn't
    @State private var leaving = false   // ✕ with changes: ask first
    private var stories: Stories { Stories.shared }

    var body: some View {
        GeometryReader { screen in
            // as big as the screen allows: the button under it takes 58, and the two of them go down into the strip
            // kept clear for the home bar, stopping 12 short of the bottom (96 was held back before, and none of
            // that strip used, which left a tall clip small with black all round it)
            let low = max(0, screen.safeAreaInsets.bottom - 22)   // 22 clear of the bottom: at 12 the home bar lay across the button
            // The picture has a space of its own that never changes size, and sits in the middle of it whatever its
            // shape. The tools and the button are under that space, the X at its top: before, all of them were hung
            // on the picture, so a wide clip pulled them up the screen and a narrow one squeezed the button.
            // Only the button is under the picture's space now: the row of tools lies over the bottom of it, as
            // Instagram's tools lie over its picture. That gives a tall 9:16 picture the screen's whole width, which
            // is the size Instagram shows it at; with the tools taking a row of their own it came out narrower.
            let stageH = max(120, screen.size.height + low - 70)
            let cw = min(screen.size.width, stageH * ratio)   // 66 more for the row of tools
            let ch = cw / ratio
            VStack(spacing: 10) {
                canvas(cw, ch)
                    .frame(width: cw, height: ch)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(alignment: .bottom) { if mode != .text { tray(cw).padding(.bottom, 12) } }
                    .overlay(alignment: .leading) { if mode == .text || mode == .draw { sizeSlider.padding(.leading, 8) } }
                    .overlay {
                        if stories.posting {
                            ZStack {
                                Color.black.opacity(0.55)
                                VStack(spacing: 12) {
                                    ProgressView().controlSize(.large).tint(.white)
                                    Text(video != nil ? "Sharing your video…" : "Sharing your story…").font(.headline).foregroundStyle(.white)
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .transition(.opacity)
                        }
                    }
                    .animation(.easeOut(duration: 0.2), value: stories.posting)
                    .frame(width: screen.size.width, height: stageH)
                    // Writing: the fonts and colours at the top of the screen, under Done. They hung 64 points down
                    // the picture, which for a short one (a post's 4:5, lower on the screen) put them across its
                    // middle, over the words being typed.
                    .overlay(alignment: .top) { if mode == .text { tray(min(cw, screen.size.width)).padding(.top, 64) } }
                    // X and Done sit inside the picture when it reaches the top of its space (they straddled its
                    // rounded corner), and across the screen when it's a short one with black above it
                    .overlay(alignment: .top) { topBar.padding(.horizontal, 14).padding(.top, 12).frame(width: ch >= stageH - 1 && cw >= 250 ? cw : screen.size.width) }
                    // the tools over the bottom of that space; out of the way while one is in use or something's being dragged to the bin
                    .overlay { if mixing { Color.black.opacity(0.001).onTapGesture { withAnimation(.snappy(duration: 0.22)) { mixing = false } } } }
                    .overlay(alignment: .bottom) {
                        if mixing {
                            mixPanel.frame(width: min(screen.size.width - 20, 430)).padding(.bottom, 10)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    // the tools down the right, under the top bar, as Instagram's (21 Nov, design/story-tools-mockup.html,
                    // 1): along the bottom they covered whatever was put there, so the bottom of the story is all clear
                    .overlay(alignment: .topTrailing) {
                        toolbar.padding(.top, 66).padding(.trailing, 10)
                            .opacity(mode == .none && active == nil && !mixing ? 1 : 0).allowsHitTesting(mode == .none && active == nil && !mixing)
                    }
                bottomBar.frame(width: screen.size.width - 28)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .offset(y: low / 2)   // what's taller than the safe part hangs below it, not half above
            .task(id: cw) { canvasWidth = cw }
        }
        // the keyboard slides over the story rather than squashing it
        .ignoresSafeArea(.keyboard)
        .background(Color.black.ignoresSafeArea())
        .onAppear { KeyboardDone.quiet = true }
        .onDisappear { KeyboardDone.quiet = false }
        // a box in the middle, as New post's (18 Nov): a confirmation dialog popped out of the ✕ on iOS 26
        .alert("Discard your edits?", isPresented: $leaving) {
            Button("Discard", role: .destructive) { close() }
            Button("Keep editing", role: .cancel) {}
        } message: { Text("Your text, stickers and drawing will be lost.") }
        .statusBarHidden()
        // Before it's first drawn: the shape it was left in, the clip's first picture and how it sits in the frame,
        // and the tool it was opened for. Each of these used to arrive a moment after the editor had come up (the
        // frame changing shape, the picture popping in and resizing, the tool's tray opening late), which is what
        // flickered.
        .onAppear {
            if items.isEmpty, !startItems.isEmpty { items = startItems }
            if shape == nil, let startShape { shape = startShape }
            if !restored, let e = startEdit {
                // as it was left: the filter and Adjust, the sound, the turn, where the clip sits, and what's on it
                restored = true
                muted = e.muted; turns = e.turns; bgSpin = e.spin; bgScale = e.zoom; clipMove = e.move; clipCovers = !e.loose
                if video == nil { turns = 0; owedTurns = e.turns % 4 }
                if let k = e.kept {
                    filter = k.filter; tune = k.tune; settled = k.tune; items = k.items; strokes = k.strokes
                    bgScale = k.scale; bgOffset = k.offset; clipCovers = k.covers; bgStyle = k.style
                } else {
                    // from a draft: only the look's name and sliders are known ("Warm;b=20.4;t=-3.7")
                    let parts = e.look.split(separator: ";").map(String.init)
                    filter = parts.first ?? "Normal"
                    var t: [String: Double] = [:]
                    for p in parts.dropFirst() { let kv = p.split(separator: "=").map(String.init); if kv.count == 2, let v = Double(kv[1]) { t[kv[0]] = v } }
                    tune = t; settled = t
                }
            }
            if poster == nil, let startPoster { poster = startPoster; seat(startPoster.size) }
            switch startTool {
            case "draw": mode = .draw
            case "filters": mode = .filters
            case "adjust": mode = .adjust
            default: break
            }
        }
        .task { await prepare() }
        // The song starts once the list of songs has really gone. Started half a second after the pick, as it was,
        // the list could still be on its way out, and its going stops whatever is playing: the new song with it.
        .fullScreenCover(isPresented: $choosingSong, onDismiss: {
            let fresh = justPicked; justPicked = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                guard let s = song else { return }
                SongPlayer.shared.play(s, key: "story-edit", loop: true, volume: songLevel)
                if fresh { withAnimation(.snappy(duration: 0.22)) { mixing = true } }   // a post's video: straight on to how loud each is
            }
        }) {
            SongPicker { picked in setSong(picked); justPicked = true }
        }
        .onAppear { if video != nil { SongPlayer.shared.heard(true) } }
        // a finger on the trim strip holds the clip on one moment: the song waits, and carries on from that moment
        .onChange(of: scrub == nil) { _, free in
            guard video != nil, SongPlayer.shared.playing == "story-edit" else { return }
            if free { syncSong(clipClock.at) } else { SongPlayer.shared.hold(true) }
        }
        .task {
            // back in the editor with a song already on the post: heard again with the video
            if let s = postSong?.wrappedValue { SongPlayer.shared.play(s, key: "story-edit", loop: true, volume: songLevel) }
        }
        .onDisappear { SongPlayer.shared.heard(false); SongPlayer.shared.stop() }
        .onChange(of: look, initial: true) { _, l in lookBox.name = l }
        .onChange(of: flatLook, initial: true) { _, l in photoBox.look = l }
        .task { if startWriting { try? await Task.sleep(for: .milliseconds(350)); newText(); size = 40 } }
        .task {
            guard let startTool else { return }
            try? await Task.sleep(for: .milliseconds(450))
            switch startTool {
            case "text": newText()
            case "stickers": stickers = true
            default: break   // the others are set as it appears
            }
        }
        .task(id: flatLook + (sliding ? " " : "")) { await refilter(flatLook) }
        .sheet(isPresented: $stickers, onDismiss: { if let p = picked { picked = nil; add(p) } }) {
            StickerSheet(forPost: forPost, pick: { id in picked = id; stickers = false }, place: { o in stickers = false; place(o) })
                .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $food) { FoodStickerPicker { it in addFood(it) }.presentationDetents([.medium, .large]) }
        .sheet(isPresented: $choosingRecipe) { RecipeStickerPicker { m in place(RecipeStickerPicker.sticker(m)) }.presentationDetents([.medium, .large]) }
        .sheet(isPresented: $choosingWorkout) { WorkoutStickerPicker { o in place(o) }.presentationDetents([.medium, .large]) }
        .photosPicker(isPresented: $choosingPhoto, selection: $photoPick, matching: .images)
        .onChange(of: photoPick) { _, item in
            guard let item else { return }
            photoPick = nil
            Task {
                guard let d = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: d) else { flash("Couldn't open that photo"); return }
                let id = PhotoStickers.keep(img)
                place(["type": "photo", "local": id, "w": Double(img.size.width), "h": Double(img.size.height)])
            }
        }
        .sheet(isPresented: $polling) { PollMaker { q, a, b in place(["type": "poll", "q": q, "a": a, "b": b]) }.presentationDetents([.medium]) }
        .alert(typingSticker == "question" ? "Ask a question" : "Hashtag", isPresented: Binding(get: { typingSticker != nil }, set: { if !$0 { typingSticker = nil } })) {
            TextField(typingSticker == "question" ? "Ask me anything" : "mealprep", text: $stickerText)
            Button("Add") {
                let t = stickerText.trimmingCharacters(in: .whitespacesAndNewlines)
                if typingSticker == "question" { place(["type": "question", "q": String(t.isEmpty ? "Ask me anything" : t).prefix(80).description]) }
                else if !t.isEmpty { place(["type": "hashtag", "text": String(t.replacingOccurrences(of: "#", with: "").replacingOccurrences(of: " ", with: "").prefix(30))]) }
                typingSticker = nil
            }
            Button("Cancel", role: .cancel) { typingSticker = nil }
        }
        .sheet(isPresented: $mentioning) { MentionPicker { id, name in place(["type": "mention", "user": id, "name": name]) }.presentationDetents([.medium, .large]) }
        .overlay(alignment: .top) {
            if let note { Text(note).font(.subheadline.weight(.semibold)).padding(.horizontal, 14).padding(.vertical, 9).background(.ultraThinMaterial, in: Capsule()).padding(.top, 60) }
        }
    }

    // MARK: the story itself

    @ViewBuilder private func canvas(_ cw: CGFloat, _ ch: CGFloat) -> some View {
        ZStack {
            Color(white: 0.08)
            if let video {
                if clipOnly {
                    // a post's clip: its whole picture behind the frame, to pinch and drag like a photo
                    let f = clipFill(cw, ch)
                    // behind it, for when it's smaller than the frame: its first frame filling the frame, blurred and
                    // dimmed (the posted video does this with every frame; it sat on black)
                    if let poster {
                        Image(uiImage: poster).resizable().scaledToFill().frame(width: cw, height: ch).clipped()
                            .blur(radius: 36, opaque: true).overlay(Color.black.opacity(0.28)).frame(width: cw, height: ch).clipped()
                    }
                    MovableClip(cw: cw, ch: ch, fill: f, scale: bgScale, offset: bgOffset, spin: bgSpin, movable: mode == .none, free: true, grab: grab) {
                        ZStack {
                            if let poster { Image(uiImage: poster).resizable().scaledToFill().frame(width: f.width, height: f.height).clipped() }
                            // turned on its side, the player is laid out sideways and then turned to stand in the frame
                            if clipReady { LoopingVideo(url: video, paused: false, muted: muted, filter: look, range: length > 0 && mode != .trim ? range : nil, scrub: mode == .trim ? scrub : nil, always: true, box: lookBox, tick: songTick, volume: clipLevel)
                                .frame(width: turns % 2 == 1 ? f.height : f.width, height: turns % 2 == 1 ? f.width : f.height)
                                .rotationEffect(.degrees(Double(turns) * 90)) }
                        }
                        .frame(width: f.width, height: f.height)
                    }
                } else {
                if let poster { Image(uiImage: poster).resizable().scaledToFill().frame(width: cw, height: ch).clipped() }
                if clipReady { LoopingVideo(url: video, paused: mode == .text, muted: muted, filter: look, range: length > 0 && mode != .trim ? range : nil, scrub: mode == .trim ? scrub : nil, always: true, box: lookBox, tick: songTick, volume: clipLevel) }
                }
            } else if let shown = (comparing ? nil : preview) ?? work ?? image {
                // the photo moves on its own too, and tells the editor only when the finger lifts; the posted picture
                // is this same view drawn bigger (StoryBackdrop.picture), so it can't come out different
                // in Adjust the photo draws itself as the slider moves (see LivePhoto), over the settled one
                let live: AnyView? = mode == .adjust && !comparing ? (lite ?? work ?? image).map { AnyView(LivePhoto(base: $0, box: photoBox)) } : nil
                StoryBackdrop(photo: shown, cw: cw, ch: ch, scale: bgScale, offset: bgOffset, spin: bgSpin,
                              tilt: comparing ? 0 : (tune["t"] ?? 0), style: bgStyle,
                              movable: mode == .none || mode == .filters, grab: grab, live: live, over: liveOver)
            }
            if mode == .adjust && video == nil {
                // a finger held on the photo shows it as it came, to compare
                Color.clear.contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { _ in comparing = true }.onEnded { _ in comparing = false })
            }
            StoryDrawing(strokes: strokes + (current.isEmpty ? [] : [stroke(current, cw, ch)]))
            ForEach(items.indices, id: \.self) { i in placed(i, cw, ch) }
            if snapX { Rectangle().fill(Color.yellow.opacity(0.9)).frame(width: 1.5).allowsHitTesting(false) }
            if snapY { Rectangle().fill(Color.yellow.opacity(0.9)).frame(height: 1.5).allowsHitTesting(false) }
            if active != nil {
                // the bin: dark glass with a fine edge while something's being carried; as the thing comes over it, it
                // swells and turns red, its lid shuts, and the thing itself draws in
                ZStack {
                    Circle().fill(overBin
                        ? AnyShapeStyle(LinearGradient(colors: [Color(red: 1, green: 0.36, blue: 0.32), Color(red: 0.82, green: 0.1, blue: 0.16)], startPoint: .top, endPoint: .bottom))
                        : AnyShapeStyle(.ultraThinMaterial))
                    Circle().strokeBorder(.white.opacity(overBin ? 0.9 : 0.35), lineWidth: 1.5)
                    Image(systemName: overBin ? "trash.fill" : "trash").font(.system(size: 21, weight: .semibold)).foregroundStyle(.white)
                        .contentTransition(.symbolEffect(.replace))
                }
                .frame(width: 58, height: 58)
                .scaleEffect(overBin ? 1.3 : 1)
                .shadow(color: overBin ? Color.red.opacity(0.55) : Color.black.opacity(0.35), radius: overBin ? 18 : 8, y: 3)
                .environment(\.colorScheme, .dark)
                .position(x: cw / 2, y: ch - 70).allowsHitTesting(false)
                .animation(.spring(response: 0.28, dampingFraction: 0.62), value: overBin)
                .transition(.scale(scale: 0.5).combined(with: .opacity))
            }
            // every touch on the story while nothing else is open: which thing it's on is worked out from where it
            // landed, and the fingers are followed from there (a swipe across a picture that can't move changes the filter)
            if mode == .none || mode == .filters {
                EditorTouch(began: { grabBegan($0, cw, ch) },
                            changed: { move, size, turn, fingers in grabChanged(move, size, turn, fingers, cw, ch) },
                            ended: { moved, _ in grabEnded(moved, cw, ch) })
            }
            if mode == .draw { drawCatcher(cw, ch) }
            if mode == .text { textEditor(cw) }
        }
    }

    /// Something placed: drawn where it is, or where the fingers holding it have taken it.
    private func placed(_ i: Int, _ cw: CGFloat, _ ch: CGFloat) -> some View {
        PlacedItem(o: items[i], index: i, cw: cw, ch: ch, hidden: editing == i, dim: active == i && overBin, grab: grab, lookKey: PlacedItem.lookKey(items[i], cw), tap: { tapped(i) })
    }

    // MARK: fingers on the story

    /// The thing placed that a finger at this point is on (the topmost, if they overlap): the point is turned and
    /// sized back into the item's own space, where it's a plain rectangle, with 30 points to spare all round so
    /// small text is easy to catch.
    private func itemAt(_ p: CGPoint, _ cw: CGFloat, _ ch: CGFloat) -> Int? {
        let k = Double(cw / StoryArt.design)
        for i in items.indices.reversed() where i != editing {
            guard let size = grab.sizes[i] else { continue }
            let o = items[i]
            let dx = Double(p.x) - (num(o["x"]) ?? 0.5) * Double(cw), dy = Double(p.y) - (num(o["y"]) ?? 0.5) * Double(ch)
            let a = -(num(o["rotation"]) ?? 0) * Double.pi / 180, eff = (num(o["scale"]) ?? 1) * k
            let lx = dx * cos(a) - dy * sin(a), ly = dx * sin(a) + dy * cos(a)
            if abs(lx) <= Double(size.width) * eff / 2 + 30, abs(ly) <= Double(size.height) * eff / 2 + 30 { return i }
        }
        return nil
    }

    /// The size the picture behind is when it just fills the frame; nil when it can't be moved (a story's video, or no picture).
    private func bgFill(_ cw: CGFloat, _ ch: CGFloat) -> CGSize? {
        if video != nil { return clipOnly && mode == .none ? clipFill(cw, ch) : nil }
        guard let shown = work ?? image else { return nil }
        let k = max(cw / max(1, shown.size.width), ch / max(1, shown.size.height))
        return CGSize(width: shown.size.width * k, height: shown.size.height * k)
    }

    /// What a finger has landed on, and (the answer) where its middle is, for it to be sized and turned about the
    /// fingers: a thing placed, or the picture behind when that can be moved.
    private func grabBegan(_ p: CGPoint, _ cw: CGFloat, _ ch: CGFloat) -> CGPoint? {
        grab.landed = p
        grab.letGo()
        let t = mode == .none ? (itemAt(p, cw, ch) ?? -1) : -1
        grab.target = t
        if t >= 0, items.indices.contains(t) {
            // a text reading "touchlog": the fingers' readings are written down for measuring (see TouchLog)
            if str(items[t]["text"]).lowercased().trimmingCharacters(in: .whitespacesAndNewlines) == "touchlog" {
                TouchLog.on = true
                TouchLog.head = "touchlog v1 cw=\(cw) ch=\(ch) x=\(num(items[t]["x"]) ?? 0.5) y=\(num(items[t]["y"]) ?? 0.5) scale=\(num(items[t]["scale"]) ?? 1) rot=\(num(items[t]["rotation"]) ?? 0) size=\(grab.sizes[t] ?? .zero)"
            }
            return CGPoint(x: (num(items[t]["x"]) ?? 0.5) * Double(cw), y: (num(items[t]["y"]) ?? 0.5) * Double(ch))
        }
        guard bgFill(cw, ch) != nil else { return nil }
        return CGPoint(x: cw / 2 + bgOffset.width, y: ch / 2 + bgOffset.height)
    }

    private func grabChanged(_ move: CGSize, _ size: CGFloat, _ turn: CGFloat, _ fingers: Int, _ cw: CGFloat, _ ch: CGFloat) {
        guard let t = grab.target else { return }
        if t >= 0, items.indices.contains(t) {
            if active != t { remember(); active = t }
            grab.move = move; grab.size = size; grab.turn = Double(turn) * 180 / Double.pi; grab.fingers = fingers
            // the lines down and across the middle, and the bin, as it comes to them
            let r = PlacedItem.resting(items[t], move: move, size: size, turn: grab.turn, fingers: fingers, cw: cw, ch: ch)
            // over the bin when the finger is (it went by the thing's middle, so a big sticker held by its edge had
            // to be dragged well past the bin, and one held by its far side went in early)
            let finger = CGPoint(x: grab.landed.x + move.width, y: grab.landed.y + move.height)
            let bin = hypot(Double(finger.x) - Double(cw) / 2, Double(finger.y) - Double(ch - 70)) < 48
            if r.sx != snapX || r.sy != snapY { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
            if bin != overBin { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
            if r.straight != straight { straight = r.straight; if r.straight, turn != 0 { UIImpactFeedbackGenerator(style: .light).impactOccurred() } }
            if r.sx != snapX { snapX = r.sx }
            if r.sy != snapY { snapY = r.sy }
            if bin != overBin { overBin = bin }
        } else {
            grab.move = move; grab.size = size; grab.turn = Double(turn) * 180 / Double.pi; grab.fingers = fingers
        }
    }

    private func grabEnded(_ moved: Bool, _ cw: CGFloat, _ ch: CGFloat) {
        defer { grab.letGo(); straight = false }
        guard let t = grab.target else { return }
        if t >= 0 {
            guard items.indices.contains(t) else { return }
            guard moved else { grab.letGo(); tapped(t); return }
            // written down from the same sum that was showing it, in the same breath as the fingers' hold is let go
            let r = PlacedItem.resting(items[t], move: grab.move, size: grab.size, turn: grab.turn, fingers: grab.fingers, cw: cw, ch: ch)
            items[t]["x"] = r.x; items[t]["y"] = r.y; items[t]["scale"] = r.scale; items[t]["rotation"] = r.rotation
            grab.letGo()
            dropped(t)
            return
        }
        guard moved else {
            if wholeUp { backToCard() } else if !softBackground { nextBgStyle() }
            return
        }
        let across = abs(grab.move.width) > 50 && abs(grab.move.width) > abs(grab.move.height) && grab.size == 1
        guard let fill = bgFill(cw, ch) else {
            if across { nextFilter(grab.move.width < 0 ? 1 : -1) }   // a picture that can't move: a swipe changes the filter
            return
        }
        let photo = video == nil
        let deg = clipSettled(bgSpin + grab.turn), sc = bgScale * grab.size
        guard MovableClip<EmptyView>.pans(photo: photo, scale: sc, deg: deg, fingers: grab.fingers) else {
            if across { nextFilter(grab.move.width < 0 ? 1 : -1) }
            return
        }
        let end = clipClamped(sc, CGSize(width: bgOffset.width + grab.move.width, height: bgOffset.height + grab.move.height), deg, fill: fill, cw: cw, ch: ch, free: MovableClip<EmptyView>.loose(photo: photo, scale: sc))
        if !photo { moveClip(end.scale, end.offset, deg, cw: cw, ch: ch) }
        else if abs(end.scale - 1) <= 0.01 && deg == 0 { withAnimation(.snappy) { bgScale = 1; bgOffset = .zero; bgSpin = 0 } }
        else { bgScale = end.scale; bgOffset = end.offset; bgSpin = deg }
    }
    @State private var straight = false   // the thing held is caught at straight: for the tick felt as it gets there

    private func dropped(_ i: Int) {
        if overBin, items.indices.contains(i) { UINotificationFeedbackGenerator().notificationOccurred(.warning); withAnimation(.snappy(duration: 0.25)) { _ = items.remove(at: i) } }
        active = nil; overBin = false; snapX = false; snapY = false
    }

    /// The photo behind's looks, the same as a photo sticker's, starting from the photo as it is.
    static let bgStyles = ["Original", "Frame", "Plain", "Polaroid", "Round"]

    /// A tap on the photo behind: its next look. A look other than the photo as it is needs a border of the story
    /// round it to show, so a photo filling the frame is made a little smaller first.
    private func nextBgStyle() {
        guard video == nil, (work ?? image) != nil, mode == .none else { return }
        remember(); UISelectionFeedbackGenerator().selectionChanged()
        let next = (bgStyle + 1) % Self.bgStyles.count
        withAnimation(.snappy(duration: 0.22)) {
            bgStyle = next
            if next != 0, bgScale > 0.9 { bgScale = 0.8 }
        }
        flash(Self.bgStyles[next])
    }

    private func tapped(_ i: Int) {
        let o = items[i]
        switch str(o["type"]) {
        case "text":
            editing = i; draft = str(o["text"]); font = str(o["font"]).isEmpty ? "classic" : str(o["font"])
            color = str(o["color"]).isEmpty ? "FFFFFF" : str(o["color"]); highlight = o["bg"] as? Bool ?? false; plain = o["plain"] as? Bool ?? false
            align = str(o["align"]).isEmpty ? "center" : str(o["align"]); glow = o["glow"] as? Bool ?? false; size = num(o["size"]) ?? 30
            mode = .text; typing = true
        case "food":
            remember(); UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(.snappy(duration: 0.2)) { items[i]["style"] = (Int(num(o["style"]) ?? 0) + 1) % 3 }
        case "photo":
            // its next look; only a tap does this: a finger that moves more than a few points is moving it
            let theirs = str(o["id"]) == "theirs" && theirStory != nil
            // Their story's taps come no faster than its looks can change (18 Nov): a burst of quick taps broke it.
            if theirs, Date().timeIntervalSince(lastLook) < 0.35 { return }
            lastLook = Date()
            remember(); UISelectionFeedbackGenerator().selectionChanged()
            let now = Int(num(o["style"]) ?? 0)
            let next: Int
            if theirs {
                // Frame, Plain, Original, then full screen: no polaroid or round for someone's story (18 Nov)
                let looks = [0, 1, 4], at = looks.firstIndex(of: now) ?? 0
                if at + 1 >= looks.count { toWhole(i); return }
                next = looks[at + 1]
            } else { next = (now + 1) % StoryItem.photoStyles.count }
            // (their story changes at once: faded from one look to the next it dipped towards black)
            if theirs { items[i]["style"] = next } else { withAnimation(.snappy(duration: 0.2)) { items[i]["style"] = next } }
            flash(StoryItem.photoStyles[next])
        case "workout":
            // a workout sticker's next look (19 Nov)
            remember(); UISelectionFeedbackGenerator().selectionChanged()
            let next = (Int(num(o["style"]) ?? 0) + 1) % StoryItem.workoutStyles.count
            withAnimation(.snappy(duration: 0.2)) { items[i]["style"] = next }
            flash(StoryItem.workoutStyles[next])
        case "mention":
            // a tag's next look (18 Nov), as a photo's
            remember(); UISelectionFeedbackGenerator().selectionChanged()
            let next = (Int(num(o["style"]) ?? 0) + 1) % StoryItem.mentionStyles.count
            withAnimation(.snappy(duration: 0.2)) { items[i]["style"] = next }
            flash(StoryItem.mentionStyles[next])
        default: break
        }
    }

    /// Their card past its last look: their story the whole of yours. Everything else stays as it is.
    private func toWhole(_ i: Int) {
        theirCard = items[i]
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) {
            items.remove(at: i)
            showWhole(true)
        }
    }

    /// A tap on their story as the whole of yours: the card again, where it was, in its first look.
    private func backToCard() {
        guard Date().timeIntervalSince(lastLook) >= 0.35 else { return }
        guard var card = theirCard ?? startItems.first(where: { (o: JSON) -> Bool in str(o["id"]) == "theirs" }) else { return }
        lastLook = Date()
        remember(); UISelectionFeedbackGenerator().selectionChanged()
        card["style"] = 0
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) {
            items.insert(card, at: 0)
            showWhole(false)
        }
    }

    /// The picture behind swapped, their story or the soft copy of it, in this same editor.
    private func showWhole(_ on: Bool) {
        guard let theirStory, let next = on ? theirStory.whole : image else { return }
        wholeUp = on
        work = next; preview = nil; lite = nil; photoTurns = 0; note = nil
        bgScale = 1; bgOffset = .zero; bgSpin = 0; bgStyle = 0
        let l = flatLook
        Task {
            await refilter(l)
            let t = await Task.detached(priority: .userInitiated) { () -> [String: UIImage] in
                let small = next.preparingThumbnail(of: CGSize(width: 140, height: 140 / next.size.width * next.size.height)) ?? next
                var out: [String: UIImage] = [:]
                for f in StoryArt.filters { out[f] = StoryArt.filtered(small, f) }
                return out
            }.value
            if wholeUp == on { thumbs = t }
        }
    }

    /// What's live over their story while it's the whole of yours.
    private var liveOver: [JSON] { wholeUp ? (theirStory?.on ?? []) : [] }

    /// The same as one of the story's own things, placed as the picture is: zoomed, moved, turned and straightened.
    private var wholeLayer: [JSON] {
        let on = liveOver
        guard !on.isEmpty, canvasWidth > 0 else { return [] }
        let tilt: Double = tune["t"] ?? 0
        let lean: Double = abs(tilt) * Double.pi / 180
        let tall: Double = Double(max(ratio, 1 / ratio))
        let grow: Double = cos(lean) + tall * sin(lean)   // (as StoryBackdrop grows a straightened picture)
        let x: Double = 0.5 + Double(bgOffset.width / canvasWidth)
        let y: Double = 0.5 + Double(bgOffset.height / (canvasWidth / ratio))
        let layer: JSON = ["id": "theirs-live", "type": "layer", "on": on, "x": x, "y": y, "scale": Double(bgScale) * grow, "rotation": bgSpin + tilt]
        return [layer]
    }

    private func nextFilter(_ step: Int) {
        let i = StoryArt.filters.firstIndex(of: filter) ?? 0
        let next = StoryArt.filters[(i + step + StoryArt.filters.count) % StoryArt.filters.count]
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(.easeOut(duration: 0.2)) { filter = next }
        flash(next)
    }

    // MARK: tools along the top

    /// Over the picture, only what leaves or undoes: the tools are in a row of their own under it.
    private var topBar: some View { topRow }

    /// A post's video's sound: which song, and the song and the video's own sound each as loud as wanted, set by ear
    /// with the video playing behind.
    /// The song keeps step with the clip, as if it were cut into it: it starts where the kept part of the clip starts
    /// and is always as far in as the clip is. Whenever the clip jumps (round to its start again, a new place after
    /// the trim strip's been dragged, into or out of Trim) the song is put where it belongs. Left to itself it went
    /// round every 30 seconds whatever the clip was doing, and played on through trimming.
    private var songTick: (Double, Double) -> Void {
        { [clipClock] at, _ in
            let was = clipClock.at
            clipClock.at = at
            guard scrub == nil else { return }   // under a finger the song waits; it's placed when the finger lifts
            let jumped = at + 0.3 < was || at > was + 0.6
            let reached = clipClock.waiting && at >= range.lowerBound
            if jumped || reached { syncSong(at) }
        }
    }

    /// The song put where it belongs for the clip being at this moment. In Trim the whole clip plays, so before the
    /// kept part starts there's no song yet: it waits at its beginning.
    private func syncSong(_ at: Double) {
        guard SongPlayer.shared.playing == "story-edit" else { return }
        let early = mode == .trim && at < range.lowerBound - 0.05
        clipClock.waiting = early
        SongPlayer.shared.seek(max(0, at - range.lowerBound))
        SongPlayer.shared.hold(early || scrub != nil)
    }

    private var mixPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 11) {
                Image(systemName: song == nil ? "speaker.wave.2.fill" : "music.note").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.onAccent)
                    .frame(width: 38, height: 38).background(Theme.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(song?.title ?? "Sound").font(.subheadline.weight(.bold)).lineLimit(1)
                    Text(song == nil ? "No song on this video" : video == nil ? "Song on this story" : "Song on this video").font(.caption2.weight(.semibold)).opacity(0.6)
                }
                Spacer(minLength: 8)
                Button { withAnimation(.snappy(duration: 0.22)) { mixing = false } } label: {
                    Text("Done").font(.subheadline.weight(.bold)).foregroundStyle(.black).padding(.horizontal, 16).frame(height: 34).background(.white, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            // which part of the song plays
            if let s = song {
                SongScrub(song: Binding(get: { song ?? s }, set: { setSong($0) })) { SongPlayer.shared.play($0, key: "story-edit", loop: true, volume: songLevel) }
            }
            if let postSongVol, let postClipVol {
                if song != nil { LevelBar(symbol: "music.note", name: "Song", value: postSongVol) }
                if !muted { LevelBar(symbol: "video.fill", name: "Video", value: postClipVol) }
                else { Text("The video's own sound is off (Sound, in the tools).").font(.caption).opacity(0.6) }
            }
            HStack(spacing: 8) {
                Button { withAnimation(.snappy(duration: 0.22)) { mixing = false }; SongPicker.open($choosingSong) } label: {
                    Label(song == nil ? "Add a song" : "Change song", systemImage: song == nil ? "plus" : "arrow.triangle.2.circlepath").font(.footnote.weight(.bold))
                        .padding(.horizontal, 13).frame(height: 34).background(.white.opacity(0.16), in: Capsule())
                }
                .buttonStyle(.plain)
                if song != nil { Button { SongPlayer.shared.stop(); withAnimation(.snappy(duration: 0.22)) { setSong(nil) } } label: {
                    Label("Remove", systemImage: "trash").font(.footnote.weight(.bold))
                        .padding(.horizontal, 13).frame(height: 34).background(.white.opacity(0.16), in: Capsule())
                }
                .buttonStyle(.plain) }
                Spacer(minLength: 0)
            }
        }
        .foregroundStyle(.white)
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 1))
        .environment(\.colorScheme, .dark)
        .onChange(of: postSongVol?.wrappedValue ?? 1) { _, v in SongPlayer.shared.volume(Float(v)) }
        .accessibilityIdentifier("mix-panel")
    }

    /// The tools in a slim column down the right (21 Nov): the five most used as round icons, and an arrow that opens
    /// the rest, each named beside it while it's open (as Instagram's), so the column takes a strip 40 points wide.
    private var toolbar: some View {
        VStack(alignment: .trailing, spacing: 9) {
            Group {
                if !forPost || postSong != nil { tool("music.note", "Audio", "Audio") { if postSong != nil || song != nil { withAnimation(.snappy(duration: 0.22)) { mixing = true } } else { SongPicker.open($choosingSong) } } }
                tool("textformat", "Text", "Text") { newText() }
                // more photos onto this one, to move, size and turn like any sticker: several in one picture
                tool("photo.badge.plus", "Add", "Add photos") { addingPhotos = true }
                tool("face.smiling", "Stickers", "Stickers") { stickers = true }
                tool("scribble.variable", "Draw", "Draw") { mode = .draw }
            }
            if moreTools {
                tool("camera.filters", "Filter", "Filters") { mode = .filters }
                tool("slider.horizontal.3", "Adjust", "Adjust") { mode = .adjust }
                if forPost && !lockShape { tool("aspectratio", "Shape", "Shape") { nextShape() } }
                if !wholeUp, video == nil ? image != nil : clipOnly { tool("rotate.right", "Rotate", "Rotate") { turn() } }
                if video != nil {
                    tool(muted ? "speaker.slash.fill" : "speaker.wave.2.fill", "Sound", muted ? "Sound off" : "Sound on") { muted.toggle(); flash(muted ? "Sound off" : "Sound on") }
                    tool("scissors", "Trim", "Trim") { mode = .trim }
                }
                if !forPost && (image != nil || video != nil) { tool("arrow.down.to.line", "Save", "Save to Photos") { Task { await save() } } }
            }
            Button { UISelectionFeedbackGenerator().selectionChanged(); withAnimation(.snappy(duration: 0.22)) { moreTools.toggle() } } label: {
                Image(systemName: moreTools ? "chevron.up" : "chevron.down").font(.system(size: 13, weight: .heavy)).foregroundStyle(.white)
                    .frame(width: 40, height: 28).background(.black.opacity(0.4), in: Capsule())
            }
            .buttonStyle(.plain).accessibilityLabel(moreTools ? "Fewer tools" : "More tools")
        }
        .photosPicker(isPresented: $addingPhotos, selection: $photoPicks, maxSelectionCount: 6, selectionBehavior: .ordered, matching: .images)
        .onChange(of: photoPicks) { _, items in
            guard !items.isEmpty else { return }
            photoPicks = []
            Task {
                var out: [UIImage] = []
                for item in items { if let d = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: d) { out.append(img) } }
                if out.isEmpty { flash("Couldn't open those photos") } else { placePhotos(out) }
            }
        }
    }

    private func tool(_ symbol: String, _ title: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button {
            if moreTools { withAnimation(.snappy(duration: 0.22)) { moreTools = false } }
            action()
        } label: {
            HStack(spacing: 8) {
                // named while the column's open, the name over the picture with a shadow
                if moreTools { Text(title).font(.footnote.weight(.bold)).foregroundStyle(.white).shadow(color: .black.opacity(0.7), radius: 3) }
                Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 40, height: 40).background(.black.opacity(0.45), in: Circle())
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }

    /// A quarter turn to the right. A photo is turned itself; a post's clip is shown turned and made that way when
    /// it's posted. The zoom and place start again: they were for the picture as it lay.
    private func turn() {
        UISelectionFeedbackGenerator().selectionChanged()
        if video != nil {
            turns = (turns + 1) % 4
            poster = poster?.quarterTurned()
            frames = frames.map { $0.quarterTurned() }
        } else {
            guard let now = work ?? image else { return }
            photoTurns = (photoTurns + 1) % 4
            work = now.quarterTurned(); lite = lite?.quarterTurned(); preview = nil
            let l = flatLook
            Task { await refilter(l) }
        }
        thumbs = thumbs.mapValues { $0.quarterTurned() }
        withAnimation(.snappy) { bgScale = 1; bgOffset = .zero; bgSpin = 0; clipMove = .zero; clipCovers = true }
    }

    /// The song at the top, in the middle of the screen: it sat between the buttons either side, so with two on the left
    /// and one on the right it was off to one side.
    @ViewBuilder private var songPill: some View {
                if let song {
                    // the song, named at the top: tap its name for another (a post's video: for its volumes too), the x to take it off
                    HStack(spacing: 6) {
                        Button { if postSong != nil || song != nil { withAnimation(.snappy(duration: 0.22)) { mixing = true } } else { SongPicker.open($choosingSong) } } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "music.note").font(.system(size: 11, weight: .bold))
                                Text(song.title).font(.footnote.weight(.bold)).lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                        Button { SongPlayer.shared.stop(); withAnimation(.snappy) { setSong(nil) } } label: {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 15)).foregroundStyle(.white.opacity(0.8))
                        }
                        .buttonStyle(.plain).accessibilityLabel("Take the song off")
                    }
                    .foregroundStyle(.white).padding(.leading, 11).padding(.trailing, 8).frame(height: 34)
                    .background(.black.opacity(0.45), in: Capsule()).frame(maxWidth: 180)
                } else if let idea = suggested {
                    // a song put forward for this story: one tap takes it
                    Button {
                        storySong = idea
                        SongPlayer.shared.play(idea, key: "story-edit", loop: true)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "music.note").font(.system(size: 11, weight: .bold))
                            VStack(alignment: .leading, spacing: 0) {
                                Text(idea.title).font(.caption.weight(.bold)).lineLimit(1)
                                Text("Suggested song").font(.system(size: 9, weight: .semibold)).opacity(0.75)
                            }
                            Image(systemName: "plus").font(.system(size: 11, weight: .heavy))
                        }
                        .foregroundStyle(.white).padding(.horizontal, 11).frame(height: 34).background(.black.opacity(0.45), in: Capsule()).frame(maxWidth: 180)
                    }
                    .buttonStyle(.plain).accessibilityLabel("Add the suggested song, " + idea.title)
                }
    }

    @ViewBuilder private var topRow: some View {
        HStack(spacing: 5) {
            switch mode {
            case .none:
                round("xmark") { if edited { leaving = true } else { close() } }.accessibilityLabel("Back")
                if !history.isEmpty { round("arrow.uturn.backward") { undo() }.accessibilityLabel("Undo") }
                Spacer(minLength: 6)
                Spacer(minLength: 6)
                if image != nil || video != nil || abs(bgScale - 1) > 0.01 || bgOffset != .zero || bgSpin != 0 || !items.isEmpty || !strokes.isEmpty {
                Menu {
                    if image != nil || video != nil { Button { Task { await save() } } label: { Label("Save to Photos", systemImage: "square.and.arrow.down") } }
                    if abs(bgScale - 1) > 0.01 || bgOffset != .zero || bgSpin != 0 { Button { withAnimation { bgScale = 1; bgOffset = .zero; bgSpin = 0; clipMove = .zero; clipCovers = true; bgStyle = 0 } } label: { Label(video == nil ? "Reset the photo" : "Reset the video", systemImage: "arrow.counterclockwise") } }
                    if !items.isEmpty || !strokes.isEmpty { Button(role: .destructive) { remember(); withAnimation { items = []; strokes = [] } } label: { Label("Clear everything", systemImage: "trash") } }
                } label: { roundLabel("ellipsis") }
                }
            case .text:
                Spacer()
                // three looks: a soft shadow, on a highlight, plain with no shadow
                round(highlight ? "character.textbox" : plain ? "textformat" : "a.square") {
                    if highlight { highlight = false; plain = true; flash("No shadow") }
                    else if plain { plain = false; flash("Shadow") }
                    else { highlight = true; flash("Highlight") }
                }.accessibilityLabel(highlight ? "Highlight" : plain ? "No shadow" : "Shadow")
                round(align == "left" ? "text.alignleft" : align == "right" ? "text.alignright" : "text.aligncenter") {
                    align = align == "center" ? "left" : align == "left" ? "right" : "center"
                }.accessibilityLabel("Alignment")
                round(glow ? "sparkles" : "sparkle") { glow.toggle() }.accessibilityLabel("Glow")
                Button("Done") { finishText() }.font(.headline).foregroundStyle(.white).padding(.leading, 6)
            case .draw:
                round("arrow.uturn.backward") { undo() }.disabled(history.isEmpty).opacity(history.isEmpty ? 0.4 : 1).accessibilityLabel("Undo")
                Spacer()
                Button("Done") { mode = .none }.font(.headline).foregroundStyle(.white)
            case .filters, .trim:
                Spacer()
                Button("Done") { mode = .none }.font(.headline).foregroundStyle(.white)
            case .adjust:
                if !tune.isEmpty { Button("Reset") { withAnimation { tune = [:]; settled = [:] } }.font(.headline).foregroundStyle(.white.opacity(0.8)) }
                Spacer()
                Button("Done") { settled = tune; comparing = false; mode = .none }.font(.headline).foregroundStyle(.white)
            }
        }
        .overlay { if mode == .none { songPill } }
    }

    /// Before a change: what it was, for Undo (thirty steps back).
    private func remember() {
        history.append((items, strokes, wholeUp))
        if history.count > 30 { history.removeFirst() }
    }
    private func undo() {
        guard let last = history.popLast() else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if last.whole != wholeUp {
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { items = last.items; strokes = last.strokes; showWhole(last.whole) }
        } else {
            withAnimation(.snappy(duration: 0.22)) { items = last.items; strokes = last.strokes }
        }
    }
    private var edited: Bool { !items.isEmpty || !strokes.isEmpty || filter != "Normal" || !tune.isEmpty || abs(bgScale - 1) > 0.01 || bgSpin != 0 || turns != 0 || storySong != nil }

    private func round(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { roundLabel(symbol) }.buttonStyle(.plain)
    }
    private func roundLabel(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
            .frame(width: 34, height: 34).background(.black.opacity(0.45), in: Circle())
    }

    // MARK: what sits along the bottom of the story for each tool

    @ViewBuilder private func tray(_ cw: CGFloat) -> some View {
        switch mode {
        case .text:
            VStack(spacing: 10) {
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        ForEach(StoryArt.fonts, id: \.self) { f in
                            Button { font = f } label: {
                                Text(StoryArt.fontNames[f] ?? f).font(StoryArt.font(f, 15)).foregroundStyle(font == f ? .black : .white)
                                    .padding(.horizontal, 15).frame(height: 36).background(font == f ? Color.white : Color.white.opacity(0.18), in: Capsule())
                                    .padding(.vertical, 5).padding(.horizontal, 2).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                }
                .scrollIndicators(.hidden)
                swatches($color)
            }
            // The whole band the styles and colours sit in takes touches, and does nothing with the ones that miss.
            // Behind it the picture is one big "tap to finish": a finger landing just beside a colour closed the
            // text instead of changing it.
            .padding(.vertical, 8).frame(maxWidth: .infinity)
            .contentShape(Rectangle()).onTapGesture {}
        case .draw:
            VStack(spacing: 12) {
                HStack(spacing: 14) {
                    ForEach([("pen", "pencil.tip"), ("marker", "highlighter"), ("neon", "wand.and.rays"), ("eraser", "eraser")], id: \.0) { p in
                        Button { pen = p.0 } label: {
                            Image(systemName: p.1).font(.system(size: 18, weight: .bold)).foregroundStyle(pen == p.0 ? .black : .white)
                                .frame(width: 44, height: 44).background(pen == p.0 ? Color.white : Color.black.opacity(0.45), in: Circle())
                        }
                        .buttonStyle(.plain).accessibilityLabel(p.0.capitalized)
                    }
                }
                if pen != "eraser" { swatches($penColor) }
            }
        case .filters:
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(StoryArt.filters, id: \.self) { f in
                        Button { withAnimation(.easeOut(duration: 0.2)) { filter = f } } label: {
                            VStack(spacing: 5) {
                                Group {
                                    if let t = thumbs[f] { Image(uiImage: t).resizable().scaledToFill() }
                                    else { LinearGradient(colors: [Color(white: 0.3), Color(white: 0.15)], startPoint: .top, endPoint: .bottom) }
                                }
                                .frame(width: 58, height: 58).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(filter == f ? Color.white : .clear, lineWidth: 2.5).padding(-3))
                                Text(f).font(.caption2.weight(.bold)).foregroundStyle(.white)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
        case .adjust:
            adjuster
        case .trim:
            trimmer(cw - 24)
        case .none:
            EmptyView()
        }
    }

    /// Adjust: the tools in a row, and over them the slider for the one picked. Tapping its number puts it back.
    private var adjuster: some View {
        VStack(spacing: 8) {
            if let k = tool, let spec = StoryArt.tunes.first(where: { $0.0 == k }) {
                TuneSlider(name: spec.1, degrees: k == "t", lo: spec.3, hi: spec.4, value: tune[k] ?? 0,
                           changed: { v in
                               if video != nil {
                                   // a clip: straight to the frames being drawn; this screen isn't told until the finger lifts
                                   var t = tune; t[k] = v == 0 ? nil : v
                                   lookBox.name = StoryArt.look(filter, t)
                               } else if k == "t" {
                                   tune[k] = v == 0 ? nil : v   // Straighten turns the picture as a view: no new picture to make
                               } else {
                                   // a photo: straight to the picture on screen; this screen isn't told until the finger lifts
                                   var t = tune; t[k] = v == 0 ? nil : v
                                   photoBox.look = StoryArt.look(filter, t.filter { $0.key != "t" })
                               }
                           },
                           sliding: { _ in },
                           done: { v in tune[k] = v == 0 ? nil : v; settled = tune })
                    .id(k)
            }
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    ForEach(StoryArt.tunes, id: \.0) { t in
                        let on = tool == t.0, changed = (tune[t.0] ?? 0) != 0
                        Button { withAnimation(.snappy(duration: 0.2)) { tool = on ? nil : t.0 } } label: {
                            VStack(spacing: 5) {
                                Image(systemName: t.2).font(.system(size: 18, weight: .semibold)).foregroundStyle(on ? .black : .white)
                                    .frame(width: 46, height: 46).background(on ? Color.white : Color.black.opacity(0.55), in: Circle())
                                    .overlay(Circle().stroke(Theme.accent, lineWidth: changed && !on ? 2 : 0))
                                Text(t.1).font(.caption2.weight(.bold)).foregroundStyle(.white).shadow(color: .black.opacity(0.6), radius: 3)
                            }
                            .frame(width: 66)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func swatches(_ value: Binding<String>) -> some View {
        HStack(spacing: 0) {
            ForEach(StoryArt.colors, id: \.self) { c in
                Button { UISelectionFeedbackGenerator().selectionChanged(); value.wrappedValue = c } label: {
                    Circle().fill(StoryArt.color(c)).frame(width: 28, height: 28)
                        .overlay(Circle().stroke(.white, lineWidth: value.wrappedValue == c ? 3 : 1.5))
                        .scaleEffect(value.wrappedValue == c ? 1.15 : 1)
                        .frame(width: 40, height: 46).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// Size for text, line width for drawing: the slider down the left, as Instagram has it.
    private var sizeSlider: some View {
        let binding = mode == .text
            ? Binding(get: { (size - 16) / 44 }, set: { size = 16 + $0 * 44 })
            : Binding(get: { (penWidth - 0.004) / 0.036 }, set: { penWidth = 0.004 + $0 * 0.036 })
        return GeometryReader { g in
            ZStack(alignment: .bottom) {
                Capsule().fill(LinearGradient(colors: [.white, .white.opacity(0.25)], startPoint: .top, endPoint: .bottom)).frame(width: 6)
                Circle().fill(.white).frame(width: 24, height: 24).shadow(radius: 3)
                    .offset(y: -binding.wrappedValue * (g.size.height - 24))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in binding.wrappedValue = min(1, max(0, 1 - (v.location.y - 12) / (g.size.height - 24))) })
        }
        .frame(width: 30, height: 230)
        .accessibilityElement().accessibilityLabel(mode == .text ? "Text size" : "Line width")
        .accessibilityAdjustableAction { d in binding.wrappedValue = min(1, max(0, binding.wrappedValue + (d == .increment ? 0.1 : -0.1))) }
    }

    // MARK: text

    private func newText() {
        editing = nil; draft = ""; font = "classic"; color = "FFFFFF"; highlight = false; plain = false; align = "center"; glow = false; size = 30
        mode = .text; typing = true
    }

    private func textEditor(_ cw: CGFloat) -> some View {
        ZStack {
            Color.black.opacity(0.45).onTapGesture { finishText() }
            let k = cw / StoryArt.design, glows = glow || font == "neon"
            let ink = highlight ? StoryArt.onColor(color) : StoryArt.color(color)
            let textAlign: TextAlignment = align == "left" ? .leading : align == "right" ? .trailing : .center
            let shade: Color = glows ? StoryArt.color(color).opacity(0.9) : (highlight || plain ? .clear : .black.opacity(0.45))
            // The words typed are drawn over the field, the field's own letters clear (18 Nov): a colour picked while
            // typing sometimes didn't recolour what was already typed (the field kept its old colour), only what came after
            TextField("", text: $draft, prompt: Text("Type something").foregroundStyle(.white.opacity(0.5)), axis: .vertical)
                .focused($typing)
                .font(StoryArt.font(font, size * k))
                .foregroundStyle(.clear)
                .tint(ink)
                .multilineTextAlignment(textAlign)
                .overlay(alignment: .top) {
                    Text(draft).font(StoryArt.font(font, size * k)).foregroundStyle(ink).multilineTextAlignment(textAlign)
                        .frame(maxWidth: .infinity, alignment: align == "left" ? .leading : align == "right" ? .trailing : .center)
                        .shadow(color: shade, radius: glows ? 10 * k : 4 * k)
                        .allowsHitTesting(false)
                }
                .padding(.horizontal, highlight ? 12 * k : 0).padding(.vertical, highlight ? 6 * k : 0)
                .background { if highlight { RoundedRectangle(cornerRadius: 10 * k, style: .continuous).fill(StoryArt.color(color)) } }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 330 * k)
                .offset(y: -cw * 0.25)
                .animation(.snappy(duration: 0.2), value: highlight)
            // "@" and a few letters while typing: the friends it could be, to tap (there was only the Mention sticker)
            let found = tagging
            if !found.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(found, id: \.id) { m in
                            Button { tag(m) } label: {
                                HStack(spacing: 6) {
                                    Avatar(id: m.id, size: 26)
                                    Text(m.name).font(.subheadline.weight(.bold)).foregroundStyle(.white).lineLimit(1)
                                }
                                .padding(.leading, 5).padding(.trailing, 12).frame(height: 36).background(.black.opacity(0.65), in: Capsule())
                            }
                            .buttonStyle(.plain).accessibilityIdentifier("tag-suggestion")
                        }
                    }
                    .padding(.leading, 46).padding(.trailing, 12)   // (clear of the size slider down the left)
                }
                .scrollIndicators(.hidden)
                // just over the keyboard, out of the way of what's being typed and the slider (21 Nov: they sat across
                // the middle, over both)
                .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 10)
                .modifier(KeyboardLift())
            }
        }
    }

    /// The friends the "@word" being typed could be (the last word of the text), on a story.
    private var tagging: [(id: String, name: String, tag: String)] {
        guard !forPost, let last = draft.last, last != " ", !last.isNewline,
              let word = draft.split(whereSeparator: { $0 == " " || $0.isNewline }).last, word.hasPrefix("@") else { return [] }
        let q = word.dropFirst().lowercased()
        let all = Friends.shared.people.compactMap { p -> (id: String, name: String, tag: String)? in
            let u = Profiles.shared.all[p.id]?.username ?? ""
            guard q.isEmpty || p.name.lowercased().contains(q) || u.lowercased().contains(q) else { return nil }
            return (id: p.id, name: p.name, tag: u.isEmpty ? p.name : u)
        }
        return Array(all.prefix(8))
    }

    /// One of them tapped: the "@word" comes out of the text (what's left is placed as text), and the person goes on
    /// as a tag of their own, which tells them and can be tapped by whoever watches.
    private func tag(_ m: (id: String, name: String, tag: String)) {
        if let at = draft.range(of: "@", options: .backwards) { draft = String(draft[..<at.lowerBound]) }
        finishText()
        place(["type": "mention", "user": m.id, "name": m.tag])
    }

    private func finishText() {
        let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        // just "@theirname", typed out in full and finished: a tag of them, not plain words
        if !forPost, editing == nil, t.hasPrefix("@"), !t.contains(" "), t.count > 1 {
            let q = t.dropFirst().lowercased()
            if let p = Friends.shared.people.first(where: { $0.name.lowercased() == q || (Profiles.shared.all[$0.id]?.username ?? "").lowercased() == q }) {
                let u = Profiles.shared.all[p.id]?.username ?? ""
                editing = nil; draft = ""; typing = false; mode = .none
                place(["type": "mention", "user": p.id, "name": u.isEmpty ? p.name : u])
                return
            }
        }
        if !t.isEmpty || editing != nil { remember() }
        let o: [String: Any] = ["type": "text", "text": String(t.prefix(200)), "font": font, "color": color, "bg": highlight, "plain": plain, "align": align, "glow": glow, "size": size]
        if let i = editing, items.indices.contains(i) {
            if t.isEmpty { items.remove(at: i) } else { items[i].merge(o) { _, n in n } }
        } else if !t.isEmpty {
            var n = o; n["x"] = 0.5; n["y"] = 0.38; n["scale"] = 1.0; n["rotation"] = 0.0
            items.append(n)
        }
        editing = nil; draft = ""; typing = false; mode = .none
    }

    // MARK: drawing

    private func drawCatcher(_ cw: CGFloat, _ ch: CGFloat) -> some View {
        Color.clear.contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    if let last = current.last, hypot(last.x - v.location.x, last.y - v.location.y) < 2.5 { return }
                    current.append(v.location)
                }
                .onEnded { _ in if !current.isEmpty { remember(); strokes.append(stroke(current, cw, ch)) }; current = [] })
    }

    private func stroke(_ pts: [CGPoint], _ cw: CGFloat, _ ch: CGFloat) -> JSON {
        ["kind": pen, "color": penColor, "width": penWidth, "points": pts.map { [Double($0.x / cw), Double($0.y / ch)] }]
    }

    // MARK: stickers

    private func add(_ pick: String) {
        let s = Store.shared
        switch pick {
        // these open their own sheet once the sticker tray has gone
        case "food": food = true
        case "recipe": choosingRecipe = true
        case "photo": choosingPhoto = true
        case "poll": polling = true
        case "mention": mentioning = true
        case "macros":
            let m = s.macros(s.todayItems)
            place(["type": "macros", "p": Int(m.p), "c": Int(m.c), "f": Int(m.f), "kcal": Int(s.eaten)])
        case "streak": place(["type": "streak", "days": s.streakInfo.days])
        case "left": place(["type": "left", "kcal": Int(max(0, s.left))])
        case "workout":
            // just the one in the last two weeks: placed; more: chosen from (WorkoutStickerPicker)
            let recent = WorkoutStickerPicker.recent()
            if recent.count == 1 { place(StoryItem.workoutSticker(recent[0].workout)) }
            else if recent.isEmpty { flash("No workouts in the last two weeks") }
            else { choosingWorkout = true }
        case "time": place(["type": "time", "text": Date().formatted(date: .omitted, time: .shortened)])
        case "ring": place(["type": "ring", "eaten": Int(s.eaten), "budget": Int(s.budgetToday)])
        case "steps": place(["type": "steps", "steps": Steps.shared.today ?? 0])
        case "badge":
            if let id = StickerSheet.latestBadge { place(["type": "badge", "id": id]) } else { flash("Earn a badge first") }
        case "rank": place(["type": "rank", "level": s.rank.level])
        case "cheat":
            if let d = StickerSheet.daysToCheat { place(["type": "cheat", "days": d]) } else { flash("Set a cheat day first") }
        case "question", "hashtag": typingSticker = pick; stickerText = ""
        case "place":
            Task {
                if let sub = await Locator.shared.suburb() { place(["type": "place", "text": sub]) } else { flash("Couldn't find your suburb") }
            }
        default: place(["type": "emoji", "text": pick])
        }
    }

    private func addFood(_ it: JSON) {
        let m = Store.shared.macros([it])
        place(["type": "food", "name": str(it["name"]), "kcal": Int(num(it["kcal"]) ?? 0), "p": Int(m.p), "style": 0])
    }

    /// Photos put on this picture as stickers, laid out two by two a little turned, so they're all seen at once and can
    /// each be moved, sized and turned from there.
    private func placePhotos(_ imgs: [UIImage]) {
        remember(); UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        for o in Self.photoStickers(imgs) { withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { items.append(o) } }
    }

    /// Photos as stickers for a story, laid out two by two and a little turned.
    static func photoStickers(_ imgs: [UIImage]) -> [JSON] {
        let n = imgs.count
        return imgs.enumerated().map { i, img in
            var o: JSON = ["type": "photo", "local": PhotoStickers.keep(img), "w": Double(img.size.width), "h": Double(img.size.height)]
            o["id"] = UUID().uuidString.prefix(8).lowercased()
            o["x"] = n == 1 ? 0.5 : (i % 2 == 0 ? 0.32 : 0.68)
            o["y"] = n <= 2 ? 0.45 + Double(i) * 0.04 : min(0.82, 0.26 + Double(i / 2) * 0.27)
            o["rotation"] = n == 1 ? 0.0 : (i % 2 == 0 ? -4.0 : 4.0)
            o["scale"] = n == 1 ? 0.85 : 0.62
            return o
        }
    }

    private func place(_ o: JSON) {
        remember(); UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        var n = o
        n["id"] = UUID().uuidString.prefix(8).lowercased(); n["x"] = 0.5; n["y"] = 0.55 + Double(items.count % 3) * 0.06; n["rotation"] = 0.0
        n["scale"] = ["poll", "question"].contains(str(o["type"])) ? 0.9 : 0.75
        withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { items.append(n) }
    }

    // MARK: video

    /// The clip as a strip of its frames, with a white frame round the part kept. The two ends of that frame are
    /// the handles: thick, with an arrow on each, standing outside the frames (inside the strip's rounded corners
    /// they were cut off and hard to catch) and taking a touch well beyond what shows.
    private func trimmer(_ width: CGFloat) -> some View {
        let total = max(length, 0.1), grip: CGFloat = 22, inner = max(1, width - 2 * grip)
        let lo = CGFloat(range.lowerBound / total), hi = CGFloat(range.upperBound / total)
        // a round end shows the picture behind in its corners when a square handle stands right against it
        let endL: CGFloat = lo < 0.01 ? 0 : 9, endR: CGFloat = hi > 0.99 ? 0 : 9
        return VStack(spacing: 10) {
            Text(scrub.map { "At \(clock($0))" } ?? "\(clock(range.lowerBound)) – \(clock(range.upperBound)) · \(max(1, Int(range.upperBound) - Int(range.lowerBound))) s")
                .font(.caption.weight(.heavy)).foregroundStyle(.white).monospacedDigit()
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    ForEach(frames.indices, id: \.self) { i in Image(uiImage: frames[i]).resizable().scaledToFill().frame(width: inner / CGFloat(max(1, frames.count)), height: 52).clipped() }
                }
                .frame(width: inner, height: 52).background(Color(white: 0.2))
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: endL, bottomLeadingRadius: endL, bottomTrailingRadius: endR, topTrailingRadius: endR, style: .continuous))
                // a finger along the strip looks through the clip: it holds on that moment, and plays on from it after
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("strip"))
                    .onChanged { v in scrub = min(length, max(0, Double((v.location.x - grip) / inner) * length)) }
                    .onEnded { _ in scrub = nil })
                .offset(x: grip)
                // outside the kept part, dimmed
                UnevenRoundedRectangle(topLeadingRadius: endL, bottomLeadingRadius: endL, bottomTrailingRadius: 0, topTrailingRadius: 0, style: .continuous)
                    .fill(.black.opacity(0.6)).frame(width: inner * lo, height: 52).offset(x: grip).allowsHitTesting(false)
                UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0, bottomTrailingRadius: endR, topTrailingRadius: endR, style: .continuous)
                    .fill(.black.opacity(0.6)).frame(width: inner * (1 - hi), height: 52).offset(x: grip + inner * hi).allowsHitTesting(false)
                // a light edge round the whole clip, so where it starts and ends shows against a dark picture
                UnevenRoundedRectangle(topLeadingRadius: endL, bottomLeadingRadius: endL, bottomTrailingRadius: endR, topTrailingRadius: endR, style: .continuous).stroke(.white.opacity(0.45), lineWidth: 1)
                    .frame(width: inner, height: 52).offset(x: grip).allowsHitTesting(false)
                // the kept part's top and bottom edges, joining the two handles
                Rectangle().fill(.white).frame(width: inner * (hi - lo) + 2, height: 4).offset(x: grip + inner * lo - 1, y: -28).allowsHitTesting(false)
                Rectangle().fill(.white).frame(width: inner * (hi - lo) + 2, height: 4).offset(x: grip + inner * lo - 1, y: 28).allowsHitTesting(false)
                if let at = scrub { Capsule().fill(Color.yellow).frame(width: 3.5, height: 66).shadow(color: .black.opacity(0.6), radius: 2).offset(x: grip + inner * CGFloat(at / total) - 1.5).allowsHitTesting(false) }
                handle(inner, grip, left: true).offset(x: inner * lo)
                handle(inner, grip, left: false).offset(x: grip + inner * hi)
            }
            .frame(width: width, height: 64, alignment: .leading)   // from the left: centred, everything sat a handle's width to the right
            .coordinateSpace(name: "strip")
        }
    }

    private func handle(_ inner: CGFloat, _ grip: CGFloat, left: Bool) -> some View {
        UnevenRoundedRectangle(topLeadingRadius: left ? 10 : 0, bottomLeadingRadius: left ? 10 : 0, bottomTrailingRadius: left ? 0 : 10, topTrailingRadius: left ? 0 : 10, style: .continuous)
            .fill(.white).frame(width: grip, height: 60)
            .overlay(Image(systemName: left ? "chevron.compact.left" : "chevron.compact.right").font(.system(size: 20, weight: .bold)).foregroundStyle(.black.opacity(0.7)))
            // a thumb's width to catch it by, not just the sliver that shows
            .padding(.horizontal, 14).padding(.vertical, 8).contentShape(Rectangle()).padding(.horizontal, -14).padding(.vertical, -8)
            // measured against the strip, which stays put: against the handle itself, which moves with the finger,
            // it came out as half the distance
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("strip")).onChanged { v in
                // from where the end was when it was caught, by how far the finger has gone: it never jumps to the finger
                let from = grabbed ?? (left ? range.lowerBound : range.upperBound)
                if grabbed == nil { grabbed = from; UISelectionFeedbackGenerator().selectionChanged() }
                let at = min(length, max(0, from + Double(v.translation.width / inner) * length))
                if left { let s = min(at, range.upperBound - 1); range = max(0, max(s, range.upperBound - Stories.longest))...range.upperBound }
                else { let e = max(at, range.lowerBound + 1); range = range.lowerBound...min(length, min(e, range.lowerBound + Stories.longest)) }
                scrub = left ? range.lowerBound : range.upperBound
            }.onEnded { _ in scrub = nil; grabbed = nil })
            .accessibilityLabel(left ? "Start" : "End")
    }

    private func clock(_ s: Double) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }

    // MARK: getting ready, filters and sharing

    /// A clip far from the frame's shape (one filmed sideways, say) starts whole in the frame, on black, as
    /// Instagram shows it; one near enough starts filling it.
    private func seat(_ size: CGSize) {
        guard clipOnly, startShape == nil, bgScale == 1, bgOffset == .zero, bgSpin == 0 else { return }
        let own = size.width / max(size.height, 1), fits = min(own / ratio, ratio / own)
        if fits < 0.75 { bgScale = max(0.25, fits); clipCovers = false }
    }

    private func prepare() async {
        if shape == nil, let startShape { shape = startShape }
        if let image {
            // made off the main thread: shrinking a camera photo there held the screen black while the editor opened
            let src = image
            let (w, t) = await Task.detached(priority: .userInitiated) { () -> (UIImage, [String: UIImage]) in
                let long = max(src.size.width, src.size.height), k = min(1, 1920 / long)
                let w = k < 1 ? (src.preparingThumbnail(of: CGSize(width: src.size.width * k, height: src.size.height * k)) ?? src) : src
                let small = src.preparingThumbnail(of: CGSize(width: 140, height: 140 / src.size.width * src.size.height)) ?? src
                var t: [String: UIImage] = [:]
                for f in StoryArt.filters { t[f] = StoryArt.filtered(small, f) }
                return (w, t)
            }.value
            guard !wholeUp else { return }   // (their story was made the whole of it while this was made)
            work = w; thumbs = t
            let long = max(w.size.width, w.size.height)
            if long > 1100 { lite = await w.byPreparingThumbnail(ofSize: CGSize(width: w.size.width * 1100 / long, height: w.size.height * 1100 / long)) }
            // turned as it was when it was last left (with where it sat and how big, which a turn by hand would reset)
            if owedTurns > 0 {
                for _ in 0..<owedTurns { work = work?.quarterTurned(); lite = lite?.quarterTurned(); thumbs = thumbs.mapValues { $0.quarterTurned() } }
                photoTurns = owedTurns; owedTurns = 0; preview = nil
                await refilter(flatLook)
            }
        }
        if let video {
            let asset = AVURLAsset(url: video)
            length = (try? await asset.load(.duration).seconds) ?? 0
            range = 0...min(length, Stories.longest)
            // the part kept last time, if this is the clip it was kept from
            if let r = startEdit?.range, r.lowerBound >= 0, r.upperBound <= length + 0.05, r.upperBound - r.lowerBound > 0.2 {
                range = r.lowerBound...min(length, r.upperBound)
            }
            clipReady = true
            // Its first frame straight away, behind the player, so there's never a black screen while it loads; then
            // eight along it for the trim strip and one for the filters' little pictures. Each is asked for the way
            // the cover picker asks (near the moment wanted, not "any frame you like"), and if none comes back the
            // lot is asked for again a moment later: asked once, as the player was starting, they sometimes all
            // failed, and the strip and the filters stayed blank.
            let plain = ClipEdit()
            if poster == nil, let first = await plain.still(video, at: 0, width: 1920) {
                poster = first
                seat(first.size)
            }
            var got: [UIImage] = []
            for attempt in 0..<4 {
                if attempt > 0 { try? await Task.sleep(for: .milliseconds(700)) }
                if Task.isCancelled { return }
                got = []
                for i in 0..<8 {
                    if let f = await plain.still(video, at: min(max(0, length - 0.1), length * Double(i) / 8), width: 200) { got.append(f); frames = got }
                }
                if !got.isEmpty { break }
            }
            if poster == nil, let f = got.first { poster = f }
            if let first = got.first {
                let t = await Task.detached(priority: .userInitiated) { () -> [String: UIImage] in
                    var t: [String: UIImage] = [:]; for f in StoryArt.filters { t[f] = StoryArt.filtered(first, f) }; return t
                }.value
                thumbs = t
            }
        }
    }

    /// The photo through the look. A slider asks many times a second: each asking waits a moment and gives way to
    /// the next, so only the latest is drawn.
    private func refilter(_ f: String) async {
        guard let src = (sliding ? lite : nil) ?? work ?? image else { return }
        if f == "Normal" { preview = nil; return }
        let was = wholeUp
        try? await Task.sleep(for: .milliseconds(12))
        if Task.isCancelled { return }
        let out = await Task.detached { StoryArt.filtered(src, f) }.value
        if !Task.isCancelled, was == wholeUp { preview = out }
    }

    /// The photo as framed (zoom, position, turn, look), 1080 wide (1920 high for a story): the editor's own view of
    /// it (StoryBackdrop) drawn bigger, from the full photo, so it's what was on screen. What's placed on it stays sharp
    /// as its own layer.
    private func framedPhoto(_ cw: CGFloat) -> UIImage? {
        guard let plain = work ?? image else { return nil }
        // the look without Straighten, which the view turns, as on screen (the look with it turned the photo and
        // grew its picture to hold the corners, so it came out smaller than it was shown)
        let base = flatLook == "Normal" ? plain : StoryArt.filtered(plain, flatLook)
        return StoryBackdrop.picture(photo: base, cw: cw, ch: cw / ratio, scale: bgScale, offset: bgOffset, spin: bgSpin,
                                     tilt: tune["t"] ?? 0, style: bgStyle)
    }

    private var everything: [JSON] {
        var all: [JSON] = wholeLayer
        if !strokes.isEmpty { all.append(["type": "drawing", "strokes": strokes]) }
        all += items
        if let s = storySong { var j: JSON = s.tag; j["type"] = "song"; all.append(j) }
        return all
    }

    @ViewBuilder private var bottomBar: some View {
        if let finishVideo {
            Button {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                var e = ClipEdit(look: look, range: length > 0 ? range : nil, muted: muted, crop: clipCovers ? clipCrop : nil, shape: ratio, overlay: overlayPicture(), turns: turns, spin: bgSpin, zoom: bgScale, move: clipMove, loose: !clipCovers)
                e.kept = ClipEdit.Kept(filter: filter, tune: tune, items: items, strokes: strokes, range: length > 0 ? range : nil, scale: bgScale, offset: bgOffset, covers: clipCovers)
                finishVideo(e)
            } label: {
                Text("Next").font(.headline).foregroundStyle(.black).frame(maxWidth: .infinity).padding(.vertical, 13).background(.white, in: Capsule())
            }
            .buttonStyle(.plain).disabled(mode != .none).opacity(mode == .none ? 1 : 0.3)
        } else if forPost {
            Button {
                if let out = baked() {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    var e = ClipEdit(look: look, shape: ratio, turns: photoTurns, spin: bgSpin, zoom: bgScale)
                    e.kept = ClipEdit.Kept(filter: filter, tune: tune, items: items, strokes: strokes, range: nil, scale: bgScale, offset: bgOffset, covers: true, style: bgStyle)
                    photoKept?(e)
                    finish?(out)
                }
            } label: {
                Text("Next").font(.headline).foregroundStyle(.black).frame(maxWidth: .infinity).padding(.vertical, 13).background(.white, in: Capsule())
            }
            .buttonStyle(.plain).disabled(mode != .none).opacity(mode == .none ? 1 : 0.3)
        } else { storyButtons }
    }

    private var storyButtons: some View {
        HStack(spacing: 10) {
            Button { share("friends") } label: {
                HStack(spacing: 7) {
                    Image(systemName: "person.2.fill").font(.system(size: 10, weight: .black)).foregroundStyle(Theme.onAccent).frame(width: 22, height: 22).background(Theme.accent, in: Circle())
                    Text("Friends only").font(.subheadline.weight(.heavy)).foregroundStyle(.white)
                }
                .padding(.horizontal, 14).padding(.vertical, 11).background(Color(white: 0.14), in: Capsule())
            }
            Button { share("all") } label: {
                HStack(spacing: 8) {
                    Avatar(id: Profiles.shared.me, size: 24)
                    Text(stories.posting ? "Sharing…" : "Your story").font(.subheadline.weight(.heavy)).foregroundStyle(.black)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.right").font(.subheadline.weight(.black)).foregroundStyle(.black)
                }
                .padding(.horizontal, 12).padding(.vertical, 9).background(.white, in: Capsule())
            }
        }
        .buttonStyle(.plain).disabled(stories.posting || mode != .none)
        .opacity(mode == .none ? 1 : 0.3)
    }

    private func share(_ audience: String) {
        Task {
            // pictures stuck on it go up first: whoever watches fetches them from there
            var layers = everything
            for i in layers.indices where str(layers[i]["type"]) == "photo" && str(layers[i]["url"]).isEmpty {
                guard let img = PhotoStickers.local[str(layers[i]["local"])], let jpeg = Feed.prepare(img),
                      let url = try? await Supabase.shared.uploadPhoto(jpeg) else { flash("Couldn't upload a photo sticker"); return }
                layers[i]["url"] = url; layers[i]["local"] = nil
            }
            let ok: Bool
            if let video {
                ok = await stories.post(image: nil, video: video, overlays: layers, audience: audience, filter: look, range: length > 0 ? range : nil, muted: muted)
            } else {
                ok = await stories.post(image: framedPhoto(canvasWidth), video: nil, overlays: layers, audience: audience)
            }
            if ok { UINotificationFeedbackGenerator().notificationOccurred(.success); posted() }
            else { flash(stories.error ?? "Couldn't share it") }
        }
    }

    /// What's written, stuck and drawn on a post's clip, as one see-through picture in the frame's shape: the video
    /// is made with it over every frame. Nil when there's nothing on it.
    private func overlayPicture() -> UIImage? {
        guard !everything.isEmpty else { return nil }
        let r = ImageRenderer(content: StoryLayer(items: everything).frame(width: StoryArt.design, height: StoryArt.design / ratio).environment(\.flatPicture, true))
        r.scale = 1080 / StoryArt.design; r.isOpaque = false
        return r.uiImage
    }

    /// The photo with everything on it, as one picture: a feed post, or Save to Photos.
    private func baked() -> UIImage? {
        guard let photo = framedPhoto(canvasWidth) else { return nil }
        let layer = ZStack {
            Image(uiImage: photo).resizable()
            StoryLayer(items: everything)
        }
        .frame(width: StoryArt.design, height: StoryArt.design / ratio)
        .environment(\.flatPicture, true)
        let r = ImageRenderer(content: layer); r.scale = 1080 / StoryArt.design
        return r.uiImage
    }

    /// The finished story, everything on it, saved as a photo.
    private func save() async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { flash("Allow Photos in Settings to save"); return }
        if let video {
            // a video: made as it would be posted (the part kept, the look, its sound on or off) with what's written
            // and drawn laid over it, then handed to Photos
            flash("Saving…")
            let top = overlayPicture()
            guard let (data, _) = try? await Stories.compress(video, filter: look, range: length > 0 ? range : nil, muted: muted, overlay: top) else { flash("Couldn't save it"); return }
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
            guard (try? data.write(to: file)) != nil else { flash("Couldn't save it"); return }
            let saved = (try? await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: file) }) != nil
            try? FileManager.default.removeItem(at: file)
            flash(saved ? "Saved to Photos" : "Couldn't save it")
            return
        }
        guard let out = baked() else { return }
        UIImageWriteToSavedPhotosAlbum(out, nil, nil, nil)
        flash("Saved to Photos")
    }

    private func flash(_ text: String) {
        withAnimation(.snappy) { note = text }
        Task { try? await Task.sleep(for: .seconds(1.4)); withAnimation { if note == text { note = nil } } }
    }
}

/// The sticker tray, Instagram's way: each sticker shown as it'll look. Yours, made from your own numbers (your food,
/// macros, a calories ring, steps, streak, latest badge, rank, the cheat-day countdown, a workout), the interactive ones
/// (poll, question, mention), the fun ones (time, place, hashtag); then 3D stickers built in, and GIPHY's.
struct StickerSheet: View {
    var forPost = false
    /// On a video (the clip editor, 21 Nov): GIFs (they move in the video), none of the ones a story's viewers answer,
    /// and a recipe or workout as a tile that opens the editor's own (23 Nov: they were buttons in its tool row).
    var forVideo = false
    var pick: (String) -> Void
    var place: (JSON) -> Void
    @State private var q = ""
    @State private var tab = 0
    @State private var gifKind = "stickers"
    @State private var gifs: [JSON] = []
    @State private var limited = false
    @State private var loading = false
    private var store: Store { Store.shared }
    /// Trending stickers and GIFs, kept while the app's open: switching to the tab was a wait every time.
    @MainActor static var kept: [String: [JSON]] = [:]

    static var latestBadge: String? { (Store.shared.doc["seenBadges"] as? [String])?.last }
    /// Days until the cheat day, 0 on it; nil when there isn't one.
    static var daysToCheat: Int? {
        guard let c = Store.shared.cheatWeekday else { return nil }
        return (c - DayKey.weekday(Store.shared.today) + 7) % 7
    }

    /// Each of the app's stickers: its name for search, and how it looks with today's numbers.
    private var mine: [(id: String, words: String, sample: JSON)] {
        let m = store.macros(store.todayItems), food = store.todayItems.last
        var out: [(String, String, JSON)] = [
            ("food", "your food meal", ["type": "food", "name": food.map { str($0["name"]) } ?? "Your food", "kcal": Int(num(food?["kcal"]) ?? 410), "p": Int(food.map { store.macros([$0]).p } ?? 33), "style": 0]),
            ("ring", "calories ring today budget", ["type": "ring", "eaten": Int(store.eaten), "budget": Int(store.budgetToday)]),
            ("macros", "macros protein carbs fat", ["type": "macros", "p": Int(m.p), "c": Int(m.c), "f": Int(m.f), "kcal": Int(store.eaten)]),
            ("left", "calories left", ["type": "left", "kcal": Int(max(0, store.left))]),
            ("streak", "streak fire days", ["type": "streak", "days": store.streakInfo.days]),
            ("steps", "steps walk", ["type": "steps", "steps": Steps.shared.today ?? 0]),
        ]
        if let b = Self.latestBadge { out.append(("badge", "badge achievement", ["type": "badge", "id": b])) }
        out.append(("rank", "rank level", ["type": "rank", "level": store.rank.level]))
        if let d = Self.daysToCheat { out.append(("cheat", "cheat day countdown", ["type": "cheat", "days": d])) }
        // a recipe of yours (18 Nov): shown with the first saved meal that has a method, else the first
        let meals = list(store.doc["meals"]).filter { !str($0["name"]).isEmpty && !list($0["items"]).isEmpty }
        if let m = meals.first(where: { !(($0["steps"] as? [Any]) ?? []).isEmpty }) ?? meals.first {
            var s = RecipeStickerPicker.sticker(m); s["meal"] = nil
            out.append(("recipe", "recipe meal cook share", s))
        }
        // a workout from the last two weeks (the newest shown), as the sticker it makes
        if let w = WorkoutStickerPicker.recent().first?.workout { out.append(("workout", "workout gym lift training", StoryItem.workoutSticker(w))) }
        if !forPost && !forVideo {
            out.append(("poll", "poll vote", ["type": "poll", "q": "Cheat day or not?", "a": "Yes", "b": "No"]))
            out.append(("question", "question ask me anything", ["type": "question", "q": "Ask me anything"]))
            out.append(("mention", "mention friend", ["type": "mention", "name": "friend"]))
        }
        out.append(("time", "time clock", ["type": "time", "text": Date().formatted(date: .omitted, time: .shortened)]))
        out.append(("place", "location place suburb", ["type": "place", "text": "Your suburb"]))
        out.append(("hashtag", "hashtag tag", ["type": "hashtag", "text": "mealprep"]))
        return out.filter { !forVideo || !["recipe", "workout"].contains($0.0) }.map { (id: $0.0, words: $0.1, sample: $0.2) }
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(tab == 2 ? "Search GIPHY" : "Search stickers", text: $q).autocorrectionDisabled()
                if !q.isEmpty { Button { q = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain) }
            }
            .padding(10).background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))
            // GIFs move, and a post is one still picture, so they're for stories
            Picker("Stickers", selection: $tab) { Text("Yours").tag(0); Text("3D").tag(1); if !forPost { Text("GIPHY").tag(2) } }.pickerStyle(.segmented)
            ScrollView {
                switch tab {
                case 1: threeD
                case 2: giphy
                default: yours
                }
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .padding(.horizontal, 16).padding(.top, 16)
        .task { if !forPost, Self.kept[gifKind] == nil { await loadGifs() } }   // ready before the tab's opened
        .task(id: "\(tab)|\(q)|\(gifKind)") {
            guard tab == 2 else { return }
            if q.isEmpty, let k = Self.kept[gifKind] { gifs = k; return }
            try? await Task.sleep(for: .milliseconds(q.isEmpty ? 0 : 450))   // when typing stops, not every letter: 100 calls an hour
            if !Task.isCancelled { await loadGifs() }
        }
    }

    /// A tile that asks for more once it's tapped: a picture, or (on a video) a recipe or workout from the log.
    private func iconTile(_ icon: String, _ name: String, id: String) -> some View {
        Button { pick(id) } label: {
            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.tertiarySystemFill).opacity(0.5))
                .frame(maxWidth: .infinity).frame(height: 104)
                .overlay {
                    VStack(spacing: 6) {
                        Image(systemName: icon).font(.system(size: 28, weight: .semibold))
                        Text(name).font(.subheadline.weight(.heavy))
                    }
                    .foregroundStyle(.white)
                }
                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain).accessibilityIdentifier("tile-" + id)
    }

    private var yours: some View {
        let shown = mine.filter { q.isEmpty || $0.words.localizedCaseInsensitiveContains(q) }
        return VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                // a picture of your own, stuck on top: more than one picture on a story
                if q.isEmpty || "photo picture image".localizedCaseInsensitiveContains(q) {
                    iconTile("photo.on.rectangle.angled", "Photo", id: "photo")
                }
                if forVideo && (q.isEmpty || "recipe meal cook steps ingredients".localizedCaseInsensitiveContains(q)) {
                    iconTile("fork.knife", "Recipe", id: "recipe")
                }
                if forVideo && (q.isEmpty || "workout gym lift training sets".localizedCaseInsensitiveContains(q)) {
                    iconTile("dumbbell", "Workout", id: "workout")
                }
                ForEach(shown, id: \.id) { s in
                    // the sticker laid out at its own size first, then shrunk: squeezed into the tile it was cut short
                    // ("54-day str…") and spilled into its neighbours; and the tile itself takes the tap (it didn't)
                    // the tile is the size; the sticker sits over it, so a wide one (the poll) can't widen its column
                    Button { pick(s.id) } label: {
                        RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.tertiarySystemFill).opacity(0.5))
                            .frame(maxWidth: .infinity).frame(height: 104)
                            .overlay { StoryItem(o: s.sample).fixedSize().scaleEffect(0.5).allowsHitTesting(false) }
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("tile-" + s.id)
                }
            }
            if q.isEmpty {
                Text("Emoji").font(.subheadline.weight(.bold)).foregroundStyle(.secondary)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                    ForEach(Self.emoji, id: \.self) { e in Button { place(["type": "emoji", "text": e]) } label: { Text(e).font(.system(size: 34)) }.buttonStyle(.plain) }
                }
            }
        }
        .padding(.bottom, 20)
    }

    private var threeD: some View {
        let all = BuiltInStickers.all.filter { q.isEmpty || $0.emoji.contains(q) || q.count > 1 && (Self.names[$0.emoji] ?? "").localizedCaseInsensitiveContains(q) }
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 12) {
            ForEach(all, id: \.code) { st in
                Button { place(["type": "sticker3d", "code": st.code]) } label: {
                    Image("sticker-" + st.code).resizable().interpolation(.high).scaledToFit().frame(width: 66, height: 66)
                }
                .buttonStyle(.plain).accessibilityIdentifier("tile-3d")
            }
        }
        .padding(.bottom, 20)
    }

    private var giphy: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Chip(text: "Stickers", on: gifKind == "stickers") { gifKind = "stickers" }
                Chip(text: "GIFs", on: gifKind == "gifs") { gifKind = "gifs" }
                Spacer()
            }
            if limited && gifs.isEmpty {
                Text("GIF search is busy right now. Try the 3D stickers, or again in a bit.").font(.subheadline).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).padding(.top, 30)
            } else if loading && gifs.isEmpty {
                Skeleton.grid(9).padding(.top, 6)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(gifs.indices, id: \.self) { i in
                    let g = gifs[i]
                    Button { place(["type": "gif", "url": g["url"] ?? "", "w": g["w"] ?? 200, "h": g["h"] ?? 200]) } label: {
                        // GIPHY's 100-pixel copy in the grid (the 200 one is placed): a quarter of the frames to decode
                        AnimatedGIF(url: str(g["url"]).replacingOccurrences(of: "/200w.gif", with: "/100w.gif"), maxPixel: 200).allowsHitTesting(false).frame(height: 96).frame(maxWidth: .infinity).contentShape(Rectangle())
                            .background(gifKind == "stickers" ? Color.clear : Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
            }
            // GIPHY asks for its name wherever its search is
            Text("Powered by GIPHY").font(.caption.weight(.heavy)).foregroundStyle(.secondary).padding(.vertical, 12)
        }
    }

    private func loadGifs() async {
        loading = true; defer { loading = false }
        guard let (d, code) = try? await Supabase.shared.call("/functions/v1/giphy", body: ["q": q, "kind": gifKind] as JSON, timeout: 20), code == 200,
              let r = (try? JSONSerialization.jsonObject(with: d)) as? JSON else { limited = true; return }
        gifs = CheatDays.list(r["items"])
        limited = r["limited"] as? Bool ?? false
        if q.isEmpty && !gifs.isEmpty { Self.kept[gifKind] = gifs }
    }

    private static let emoji = ["😋", "🔥", "💪", "🥗", "🍕", "🎉", "🥵", "🤤", "🏋️", "🍳", "🍰", "👏", "😮‍💨", "🥑", "🍜", "🍣", "🥩", "🍓", "☕️", "🥤", "🏃", "🧘", "⚡️", "✨", "❤️", "😂", "🙌", "🤯", "😴", "🍫"]
    /// Words to find the 3D ones by.
    private static let names: [String: String] = [
        "🍕": "pizza", "🍔": "burger", "🌮": "taco", "🌯": "burrito wrap", "🥗": "salad", "🍜": "noodles ramen", "🍣": "sushi", "🍱": "bento",
        "🍛": "curry", "🍝": "pasta", "🥩": "steak meat", "🍗": "chicken", "🥓": "bacon", "🍳": "eggs breakfast", "🥞": "pancakes", "🧇": "waffle",
        "🥐": "croissant", "🥑": "avocado", "🍓": "strawberry", "🍌": "banana", "🍎": "apple", "🍉": "watermelon", "🫐": "blueberries", "🥦": "broccoli",
        "🥕": "carrot", "🌶️": "chilli spicy", "🧀": "cheese", "🥚": "egg", "🍞": "bread", "🍰": "cake", "🍩": "donut", "🍪": "cookie", "🍫": "chocolate",
        "🍦": "ice cream", "🧁": "cupcake", "🍿": "popcorn", "☕": "coffee", "🥤": "drink shake", "🧋": "bubble tea", "🍷": "wine", "🍺": "beer",
        "🥂": "cheers", "💧": "water", "🍽️": "plate dinner", "🥄": "spoon", "💪": "strong muscle", "🏋️": "lifting gym", "🏃": "running", "🚴": "cycling",
        "🧘": "yoga", "🤸": "workout", "⚽": "football", "🏆": "trophy win", "🥇": "gold first", "🔥": "fire", "⚡": "energy", "✨": "sparkle", "🎉": "party",
        "🎯": "target goal", "⏰": "time", "📈": "progress", "❤️": "love heart", "💯": "hundred", "😋": "yum", "🤤": "drool", "🥵": "hot", "😮‍💨": "phew",
        "😴": "sleep", "🤯": "mind blown", "😂": "laugh", "🥳": "celebrate", "😎": "cool", "🤩": "wow", "🙌": "hands", "👏": "clap", "👀": "eyes", "💀": "dead"]
}

/// A question and two answers for a poll sticker.
struct PollMaker: View {
    var done: (String, String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var q = ""
    @State private var a = "Yes"
    @State private var b = "No"
    var body: some View {
        NavigationStack {
            Form {
                TextField("Ask a question… (Cheat day or not?)", text: $q, axis: .vertical)
                Section("Answers") { TextField("First answer", text: $a); TextField("Second answer", text: $b) }
            }
            .navigationTitle("Poll").navigationBarTitleDisplayMode(.inline)
            .onAppear { KeyboardDone.quiet = false }
            .onDisappear { KeyboardDone.quiet = true }   // back in the editor, which has none
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { done(String(q.prefix(80)), String(a.prefix(20)), String(b.prefix(20))); dismiss() }
                        .disabled(q.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

/// A friend to mention: they get a message saying so.
struct MentionPicker: View {
    var done: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List(Friends.shared.people) { p in
                Button { done(p.id, Profiles.shared.all[p.id]?.username.isEmpty == false ? Profiles.shared.all[p.id]!.username : p.name); dismiss() } label: {
                    HStack(spacing: 12) { Avatar(id: p.id, size: 34); Text(p.name) }
                }
                .buttonStyle(.plain)
            }
            .navigationTitle("Mention").navigationBarTitleDisplayMode(.inline)
            .onAppear { KeyboardDone.quiet = false }
            .onDisappear { KeyboardDone.quiet = true }   // back in the editor, which has none
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

/// One of Adjust's sliders with its number over it. The number it's at is its own while a finger's on it: each
/// step goes straight to whatever draws the picture, and the editor around it is only told when the finger lifts.
/// Tapping the number puts it back to nothing.
struct TuneSlider: View {
    let name: String
    let degrees: Bool
    let lo: Double
    let hi: Double
    let value: Double
    var changed: (Double) -> Void
    var sliding: (Bool) -> Void
    var done: (Double) -> Void
    @State private var v: Double
    @State private var held = false

    init(name: String, degrees: Bool, lo: Double, hi: Double, value: Double,
         changed: @escaping (Double) -> Void, sliding: @escaping (Bool) -> Void, done: @escaping (Double) -> Void) {
        self.name = name; self.degrees = degrees; self.lo = lo; self.hi = hi; self.value = value
        self.changed = changed; self.sliding = sliding; self.done = done
        _v = State(initialValue: value)
    }

    var body: some View {
        let n = Int(v.rounded())
        VStack(spacing: 8) {
            Button { v = 0; changed(0); done(0) } label: {
                Text(degrees ? String(format: "%.1f°", v) : n > 0 ? "+\(n)" : "\(n)").font(.title3.weight(.heavy)).foregroundStyle(.white).monospacedDigit()
                    .shadow(color: .black.opacity(0.5), radius: 4)
            }
            .buttonStyle(.plain).accessibilityLabel("Put \(name) back")
            // no steps: it moves as finely as the finger does (to a tenth of a degree for Straighten, a fifth of a
            // point for the rest), and catches at nothing when it's all but there
            Slider(value: Binding(get: { v }, set: { raw in
                       let fine: Double = degrees ? 10 : 5
                       var r = (raw * fine).rounded() / fine
                       if abs(r) < (degrees ? 0.25 : 1.2) { r = 0 }
                       if r != v { v = r; changed(r) }
                   }), in: lo...hi,
                   onEditingChanged: { on in held = on; sliding(on); if !on { done(v) } })
                .tint(.white).padding(.horizontal, 24).accessibilityLabel(name)
        }
        // put back from outside (Reset): follow it, unless a finger's on the slider
        .onChange(of: value) { _, now in if !held { v = now } }
    }
}

/// How loud something is, as a fine white line with a round handle: the editor's own, over the video. (The system's
/// slider came out with a wide pill of a handle and the app's blue, which sat oddly on a video.)
struct LevelBar: View {
    let symbol: String
    let name: String
    @Binding var value: Double

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).frame(width: 22)
            Text(name).font(.subheadline.weight(.semibold)).frame(width: 48, alignment: .leading)
            GeometryReader { g in
                let w = g.size.width, x = CGFloat(value) * w
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.25)).frame(height: 4)
                    Capsule().fill(.white).frame(width: max(0, x), height: 4)
                    Circle().fill(.white).frame(width: 20, height: 20).shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                        .offset(x: min(max(0, x - 10), max(0, w - 20)))
                }
                .frame(height: 34).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { d in value = Double(min(1, max(0, d.location.x / max(1, w)))) })
            }
            .frame(height: 34)
            Text("\(Int((value * 100).rounded()))%").font(.footnote.weight(.semibold)).monospacedDigit().opacity(0.8).frame(width: 44, alignment: .trailing)
        }
        .foregroundStyle(.white)
        .accessibilityElement(children: .ignore).accessibilityLabel(name + " volume").accessibilityValue("\(Int((value * 100).rounded())) percent")
        .accessibilityAdjustableAction { way in value = min(1, max(0, value + (way == .increment ? 0.1 : -0.1))) }
    }
}

/// Where a clip had got to, kept outside the editor's own state so hearing it many times a second redraws nothing.
final class ClipClock {
    var at = 0.0
    var waiting = false   // the song's held at its start until the clip reaches the part that's kept
}

/// The photo behind a story or post, exactly as the editor shows it: the photo itself blurred and dimmed to fill the
/// frame, then the photo at its size, place and turn, straightened, in its look (Frame, Polaroid...). The posted
/// picture is this same view drawn 1080 wide (`picture`). It was drawn again by hand for posting, and every look
/// copied twice drifted: a polaroid came out lower and smaller than placed, under the stickers put on its strip.
struct StoryBackdrop: View {
    let photo: UIImage
    let cw: CGFloat
    let ch: CGFloat
    let scale: CGFloat
    let offset: CGSize
    let spin: Double
    /// Straighten, in degrees.
    let tilt: Double
    /// StoryEditor.bgStyles
    let style: Int
    var movable = false
    var grab = Grab()
    /// Over the photo while Adjust's sliders move (the editor only).
    var live: AnyView? = nil
    /// Moving with the photo, over it: what's live of someone's story that's the whole of yours (the editor only).
    var over: [JSON] = []

    /// The photo's size when it just fills the frame.
    static func fill(_ img: UIImage, _ cw: CGFloat, _ ch: CGFloat) -> CGSize {
        let k = max(cw / max(1, img.size.width), ch / max(1, img.size.height))
        return CGSize(width: img.size.width * k, height: img.size.height * k)
    }

    var body: some View {
        let full = Self.fill(photo, cw, ch)
        // Straighten: turned about its middle and grown just enough that no corner comes up empty
        let lean = abs(tilt) * Double.pi / 180
        let grow = CGFloat(cos(lean) + Double(max(full.width / max(full.height, 1), full.height / max(full.width, 1))) * sin(lean))
        ZStack {
            Color(white: 0.08)
            // behind it, for when it's pinched smaller than the frame (a wide photo shown whole, or one set in a
            // border): the photo itself, filling the frame, blurred and dimmed, as Instagram fills the space
            Image(uiImage: photo).resizable().scaledToFill().frame(width: cw, height: ch).clipped()
                .blur(radius: 36, opaque: true).overlay(Color.black.opacity(0.28)).frame(width: cw, height: ch).clipped()
            MovableClip(cw: cw, ch: ch, fill: full, scale: scale, offset: offset, spin: spin, movable: movable, photo: true, grab: grab) {
                Self.styled(ZStack {
                    Image(uiImage: photo).resizable()
                    if let live { live }
                    if !over.isEmpty { StoryLayer(items: over).allowsHitTesting(false) }
                }
                    .frame(width: full.width, height: full.height)
                    .rotationEffect(.degrees(tilt)).scaleEffect(grow)
                    .frame(width: full.width, height: full.height).clipped(), full, style)
            }
        }
        .frame(width: cw, height: ch)
    }

    /// This view as the picture that's posted: 1080 wide, the frame's shape, one point to a pixel.
    @MainActor static func picture(photo: UIImage, cw: CGFloat, ch: CGFloat, scale: CGFloat, offset: CGSize, spin: Double, tilt: Double, style: Int) -> UIImage? {
        guard cw > 0, ch > 0 else { return nil }
        let r = ImageRenderer(content: StoryBackdrop(photo: photo, cw: cw, ch: ch, scale: scale, offset: offset, spin: spin, tilt: tilt, style: style))
        r.scale = 1080 / cw
        r.isOpaque = true
        guard let cg = r.cgImage else { return nil }
        let oh = (1080 * ch / cw).rounded()
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: 1080, height: oh), format: format).image { _ in
            UIImage(cgImage: cg).draw(in: CGRect(x: 0, y: 0, width: 1080, height: oh))
        }
    }

    /// The photo in its look. Measured as fractions of its own width, so it looks the same at any size.
    @ViewBuilder static func styled<V: View>(_ v: V, _ size: CGSize, _ style: Int) -> some View {
        let w = size.width
        switch style {
        case 1:
            v.clipShape(RoundedRectangle(cornerRadius: w * 0.04, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: w * 0.04, style: .continuous).strokeBorder(.white, lineWidth: w * 0.02))
        case 2:
            v.clipShape(RoundedRectangle(cornerRadius: w * 0.04, style: .continuous))
        case 3:
            v.overlay(Rectangle().strokeBorder(.black.opacity(0.08), lineWidth: max(0.5, w * 0.004)))
                .padding(.horizontal, w * 0.05).padding(.top, w * 0.05).padding(.bottom, w * 0.22)
                .background(Rectangle().fill(LinearGradient(colors: [Color(red: 0.99, green: 0.98, blue: 0.96), Color(red: 0.95, green: 0.94, blue: 0.91)], startPoint: .top, endPoint: .bottom)))
                .shadow(color: .black.opacity(0.3), radius: w * 0.04, y: w * 0.025)
        case 4:
            let d = min(size.width, size.height)
            v.clipShape(Circle().size(width: d, height: d).offset(x: (size.width - d) / 2, y: (size.height - d) / 2))
                .overlay(Circle().strokeBorder(.white, lineWidth: d * 0.02).frame(width: d, height: d))
        default: v
        }
    }
}
