import PhotosUI
import SwiftUI

/// The assistant: a chat that can log a plate from a photo or words, plan the rest of the day, fix today's list,
/// write a recipe to save as a meal, or find a lighter version. Chats are kept, without photos.
struct AssistantView: View {
    let meal: String
    var firstQuestion = ""
    var startCamera = false   // opened from a meal pop-up's +: the fridge or the plate
    @Environment(\.dismiss) private var dismiss
    private var live: AssistantLive { AssistantLive.shared }
    private var turns: [Assistant.Turn] { get { live.turns } nonmutating set { live.turns = newValue } }
    private var chatId: String { get { live.chatId } nonmutating set { live.chatId = newValue } }
    private var busy: Bool { get { live.busy } nonmutating set { live.busy = newValue } }
    private var problem: String? { get { live.problem } nonmutating set { live.problem = newValue } }
    @State private var text = ""
    @State private var pending: [UIImage] = []
    @State private var plateGrams = ""   // "Weighed it?" under the waiting photos
    @State private var speech = Speech()
    @State private var picked: [PhotosPickerItem] = []
    @State private var camera = false
    @State private var scanning = false   // a barcode, with the Add sheet's scanner
    @State private var packs: [JSON] = []   // scanned, waiting over the box to go with the message (16 Dec; it was logged on its own)
    @State private var adding = false   // the ＋'s choices, over the box
    @State private var boxTop: CGFloat = 1000   // where the box's top is on screen: is there room above it for the choices
    @State private var scanChoice = false   // a recipe on screen: swap the scanned pack into it, or add it to the message
    @Environment(\.accessibilityReduceMotion) private var stillMotion
    @State private var chatSwap: ChatSwapRef?   // a recipe card's ingredient, being swapped for your own food
    @State private var chatScan: ChatSwapRef?   // or for a pack scanned there and then
    @AppStorage("pantry.scans") private var scansJSON = "[]"
    @State private var library = false
    private var done: [UUID: String] { get { live.done } nonmutating set { live.done = newValue } }
    @State private var showChats = false
    @State private var viewing: Photos?
    @State private var openPart: String?   // the estimate part showing its details ("turn-index")
    @State private var stepsDone: [String] = []   // what the AI has done so far for this message, ticked
    @State private var stepNow = "Thinking…"
    @State private var changing: PartRef?
    @State private var amount: EditTarget?   // a typed food's How much, from its card
    private var addedFoods: [String: Set<Int>] { get { live.addedFoods } nonmutating set { live.addedFoods = newValue } }   // a meal card's foods put on one at a time
    private var mealNames: [String: String] { get { live.mealNames } nonmutating set { live.mealNames = newValue } }   // what a meal card's foods are called, as one
    @State private var keeping: Task<Void, Never>?
    @State private var keptKey = ""
    @State private var openCombo: [UUID: Int] = [:]   // which of a takeaway answer's combos is open
    @State private var openMethod: Set<UUID> = []   // the dish cards whose method is showing
    @State private var cardEdits: [String: CardEdit] = [:]   // what's been changed on each takeaway combo ("turn-combo")
    @FocusState private var typing: Bool
    @State private var caloriesSet: [UUID: CaloriesChange] = [:]   // calorie changes made from a chat card, by turn
    @AppStorage("share.chats") private var shareChats = false   // ChatShare.onKey
    struct Reporting: Identifiable { let id: UUID }
    @State private var reporting: Reporting?   // the card a "Looks wrong?" is about
    @State private var reported: Set<UUID> = []
    @AppStorage("share.asked") private var shareAsked = false   // the share question, asked the first time Ask opens (28 Nov)
    @State private var askShare = false
    private var store: Store { Store.shared }

    private static let examples = ["What fits the rest of today?", "2 eggs on toast and a flat white", "Any healthy lunch spots near me?", "A recipe under 600 kcal", "Make today healthier"]
    @State private var exampleAt = 0

    // a paid part of the app: the paywall in its place once the trial is over (Subscription, 28 Nov)
    var body: some View { Paid { unlocked } }

    @ViewBuilder private var unlocked: some View {
        NavigationStack {
            ScrollViewReader { proxy in
              VStack(spacing: 0) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        // one line and one example at a time, like Plan a meal (a paragraph and four suggestion buttons
                        // were too much); the examples fade to the next every 4 seconds, all laid out so the bubble
                        // keeps the tallest one's height, and stay put once they're typing or talking
                        bot(VStack(alignment: .leading, spacing: 8) {
                            Text("**Ask me anything about your day.**")
                            if turns.isEmpty {
                                ZStack(alignment: .topLeading) {
                                    ForEach(Self.examples.indices, id: \.self) { i in
                                        Text("For example: “\(Self.examples[i])”").italic().foregroundStyle(.secondary)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .opacity(i == exampleAt % Self.examples.count ? 1 : 0).accessibilityHidden(i != exampleAt % Self.examples.count)
                                    }
                                }
                            }
                        })
                        .task {
                            while !Task.isCancelled {
                                try? await Task.sleep(for: .seconds(4))
                                if text.isEmpty && turns.isEmpty && !Task.isCancelled { withAnimation(.easeInOut(duration: 0.5)) { exampleAt += 1 } }
                            }
                        }
                        if turns.isEmpty {
                            HStack(spacing: 10) {
                                Button { openPhotos(camera: true) } label: { Label("Snap a plate", systemImage: "camera.fill").lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity) }
                                Button { openPhotos(camera: false) } label: { Label("Photos", systemImage: "photo.on.rectangle").lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity) }
                            }
                            .buttonStyle(.bordered).buttonBorderShape(.roundedRectangle(radius: 14)).controlSize(.large)
                        }
                        ForEach(turns) { t in turnView(t).id(t.id) }
                        // only while their message is the last thing: once an answer's in, it never lingers under it
                        if busy, turns.last?.me == true { bot(progress).id("busy") }
                        if let problem { Text(problem).font(.footnote).foregroundStyle(Theme.warn).padding(.horizontal, 4) }
                    }
                    .padding(16)
                }
                .contentShape(Rectangle())   // the empty space counts too, not just the bubbles
                .scrollIndicators(.hidden)   // no scroll bar here either (25 Nov)
                .accessibilityIdentifier("chat")
                .scrollDismissesKeyboard(.immediately)
                // a short chat doesn't scroll, so a swipe can't put the keyboard away: a tap on the chat does
                .simultaneousGesture(TapGesture().onEnded {
                    // straight to UIKit: the focus flag can be stale after a plain tap into the box, so clearing it did nothing
                    typing = false
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                })
                .onChange(of: turns.count) { _, _ in withAnimation { proxy.scrollTo(turns.last?.id, anchor: .bottom) } }
                .onChange(of: busy) { _, b in if b { withAnimation { proxy.scrollTo("busy", anchor: .bottom) } } }
                .onChange(of: typing) { _, t in
                    guard t, let last = turns.last?.id else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { withAnimation { proxy.scrollTo(last, anchor: .bottom) } }
                }
                .overlay(alignment: .bottomLeading) { addChoices }
                // the box floats over the foot of the chat, as in the Claude app (8 Dec): the chat scrolls on behind its
                // glass and comes to rest above it, where it used to stop at a hard line
                .safeAreaInset(edge: .bottom, spacing: 0) { composer.chatFoot() }
              }
              .keyboardLift()
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Assistant")
            .keyboardDone()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { turns = []; chatId = uid(); done = [:]; addedFoods = [:]; mealNames = [:] } label: { Label("New chat", systemImage: "square.and.pencil") }
                        Button { showChats = true } label: { Label("Past chats", systemImage: "clock.arrow.circlepath") }
                        // a card that came out wrong, to the team (28 Nov, design/report-menu-mockup.png): here, where it can't be
                        // tapped by accident, in place of Copy details, which moved into the sheet. Works with sharing off:
                        // Send sends just this chat
                        Button { reporting = Reporting(id: turns.last(where: { !$0.me })?.id ?? UUID()) } label: { Label("Report a problem", systemImage: "flag") }
                            .disabled(turns.isEmpty)
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .sheet(isPresented: $showChats) { ChatsList { c in live.show(c); keptKey = cardsKey; showChats = false } }
            // what's done on the cards (grams changed, a sauce added, Add as a meal…) is saved too, not just the messages:
            // a chat where a meal was built on the cards came back from Past chats without any of it
            .onChange(of: cardsKey) { _, k in
                guard k != keptKey, !turns.isEmpty, !busy else { return }
                keeping?.cancel()
                keeping = Task { try? await Task.sleep(for: .seconds(1.5)); guard !Task.isCancelled else { return }; keptKey = k; live.keep(store) }
            }
            // the Add sheet's own scanner, but what it finds joins the message being typed (16 Dec): nothing is logged. Not
            // found and they'd rather take a picture of the label: the camera, into the chat
            .sheet(isPresented: $scanning) {
                ScanSheet(meal: meal, onAdded: { scanning = false }, onFlow: { f in
                    scanning = false
                    if f.view == "scan" { DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { openPhotos(camera: true) } }
                }, onFound: { packFound($0) })
            }
            // a recipe card's ⇄: your own food (the same picker as a recipe's), or a pack scanned with the usual scanner and
            // a banner saying what it's swapping
            .sheet(item: $chatSwap) { ref in
                SwapPicker(original: ref.name, grams: ref.grams, portions: ref.portions, foods: PantryItem.yourFoods,
                           cupboard: PantryItem.Saved.load(scansJSON)) { item in
                    swapOnCard(ref, item, scanned: false); chatSwap = nil
                } scan: { _ in
                    chatSwap = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { chatScan = ref }
                }
                .presentationDetents([.medium, .large])
            }
            .sheet(item: $chatScan) { ref in
                PantryScanSheet(mode: .barcode, swapping: scanBanner(ref)) { items in
                    let names = Set(items.map { $0.name.lowercased() })
                    scansJSON = PantryItem.Saved.save(items + PantryItem.Saved.load(scansJSON).filter { !names.contains($0.name.lowercased()) })
                    if let first = items.first { swapOnCard(ref, first, scanned: true) }
                }
            }
            .confirmationDialog("Scan a barcode", isPresented: $scanChoice, titleVisibility: .visible) {
                Button("Add to my message") { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { scanning = true } }
                ForEach(scanTargets, id: \.index) { s in
                    Button("Swap for \(s.name.lowercased())") {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { chatScan = s }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Add the pack to what you're typing, or put it in the recipe in place of one of its ingredients.") }
            .fullScreenCover(isPresented: $camera) { CameraPicker { img in camera = false; if let img { Task { pending.append(await Self.shrunk(img)) } } }.ignoresSafeArea() }
            .fullScreenCover(item: $viewing) { PhotoViewer(photos: $0) }
            .alert("Help us make Ask better?", isPresented: $askShare) {
                Button("Not now", role: .cancel) { shareAsked = true }
                Button("Share chats") { shareAsked = true; shareChats = true; live.keep(store) }
            } message: {
                Text("Share your chats with the Cheat Days team so we can find and fix its mistakes. Only the team sees them. Photos aren't included. You can change it any time in Settings › Assistant.")
            }
            .sheet(item: $reporting) { r in
                WrongSheet(send: { reason, note in
                    let ok = await ChatShare.flag(chatId: chatId, turns: turns, record: live.record, turn: r.id, reason: reason, note: note)
                    if ok { reported.insert(r.id) }
                    return ok
                }, copy: { UIPasteboard.general.string = Assistant.report(turns) })   // what every check did to each card, to paste
                .presentationDragIndicator(.visible)
            }
            .sheet(item: $changing) { ref in MatchPicker(ref: ref) { food in setMatch(ref, to: food); changing = nil }.presentationDetents([.medium]) }
            .sheet(item: $amount) { t in
                NavigationStack { AmountView(target: t) { amount = nil } }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
            }
            .photosPicker(isPresented: $library, selection: $picked, maxSelectionCount: max(1, Assistant.maxPhotos - pending.count), matching: .images)
            .onChange(of: picked) { _, items in if !items.isEmpty { Task { await load(items) } } }
            .onChange(of: showChats) { _, open in KeyboardDone.quiet = !open }   // past chats keep their Done
            // the chat box never has the Done bar, whatever a sheet opened from here left behind: with the bar on, the next
            // redraw (a return) took it off again and the box dropped its 44 points (30 Dec, the owner: "the button drops")
            .onChange(of: typing) { _, on in if on { KeyboardDone.quiet = true; KeyboardDone.strip() } }
            .onChange(of: amount == nil) { _, none in KeyboardDone.quiet = none }   // and How much, for its number pad
            .onDisappear { KeyboardDone.quiet = false }
            .onAppear {
                KeyboardDone.quiet = true   // a chat box: the send button's right there, and scrolling or tapping away closes it
                live.open(fresh: !firstQuestion.isEmpty || startCamera)
                // not over the camera: that time it waits for the next open
                // nor in the tests and screenshots (-uitest…, -demo…), where an alert would sit over the chat
                let testing = ProcessInfo.processInfo.arguments.contains { $0.hasPrefix("-uitest") || $0.hasPrefix("-demo") }
                if !shareAsked, !shareChats, !startCamera, !testing, Supabase.shared.userId != nil { askShare = true }
                if ProcessInfo.processInfo.arguments.contains("-uitest-chatscan"), turns.isEmpty { packs = [Self.samplePack] }
                if startCamera { text = firstQuestion; camera = true }
                else if !firstQuestion.isEmpty && turns.isEmpty { text = firstQuestion; send() }
            }
        }
    }

    // MARK: bubbles

    /// A reply's **bold** shown bold, its lines and "- " points kept as written.
    static func rich(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }

    /// While the AI works: the steps done so far, ticked, and the one it's on.
    private var progress: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(stepsDone, id: \.self) { s in
                Label { Text(s).foregroundStyle(.secondary) } icon: { Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(.green) }
            }
            Label { Text(stepNow).fontWeight(.semibold) } icon: { ProgressView().controlSize(.small) }
        }
        .animation(.snappy, value: stepsDone)
    }

    /// Under a reply: what was checked, once it's all done.
    @ViewBuilder private func trailLines(_ lines: [String]) -> some View {
        if !lines.isEmpty {
            Divider().overlay(Color.white.opacity(0.08))
            ForEach(lines, id: \.self) { s in
                Label { Text(s).foregroundStyle(.secondary) } icon: { Image(systemName: "checkmark").font(.caption2.weight(.bold)).foregroundStyle(.green) }
                    .font(.caption)
            }
        }
    }

    /// A menu, or a dish on one, that couldn't be seen: the photo library, for a screenshot of it. Under the latest answer only.
    @ViewBuilder private func screenshotButton(_ t: Assistant.Turn) -> some View {
        if t.result?["menuMissing"] as? Bool == true, turns.last?.id == t.id {
            Button { library = true } label: {
                Text("Add a screenshot").font(.subheadline.weight(.bold)).foregroundStyle(Theme.accent)
                    .padding(.vertical, 9).padding(.horizontal, 16).background(Theme.accent.opacity(0.16), in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private func bot<C: View>(_ content: C) -> some View {
        content.font(.subheadline).padding(12)
            .background(Theme.hero, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Hold a message to copy it (6 Dec, the owner: "the ability to copy a message would be nice"), like Messages.
    @ViewBuilder private func copyButton(_ text: String) -> some View {
        Button { UIPasteboard.general.string = text } label: { Label("Copy", systemImage: "doc.on.doc") }
    }

    /// Their words; a delivery app's link shows as the place it's for, over the rest of the message (design/menu-link-mockup.html).
    @ViewBuilder private func saidBubbles(_ text: String) -> some View {
        let shops: [Takeaway.Link] = Takeaway.links(in: text).filter { (l: Takeaway.Link) -> Bool in !l.site.isEmpty }
        let words: String = shops.isEmpty ? text : Takeaway.withoutLinks(text)
        ForEach(shops, id: \.self) { (l: Takeaway.Link) in
            VStack(alignment: .leading, spacing: 2) {
                Text(l.name.isEmpty ? "Link" : l.name).font(.subheadline.weight(.bold))
                Text(URL(string: l.url)?.host?.replacingOccurrences(of: "www.", with: "") ?? l.site).font(.caption).foregroundStyle(.secondary)
            }
            .padding(.vertical, 10).padding(.horizontal, 14)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contextMenu { copyButton(l.url) }
        }
        if !words.isEmpty {
            Text(words).font(.subheadline).padding(12).foregroundStyle(Theme.onAccent)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 18, style: .continuous))
                .contextMenu { copyButton(text) }
        }
    }

    @ViewBuilder private func turnView(_ t: Assistant.Turn) -> some View {
        if t.me {
            VStack(alignment: .trailing, spacing: 6) {
                if !t.images.isEmpty {
                    // four a row: eight in one line ran off the screen
                    VStack(alignment: .trailing, spacing: 8) {
                        ForEach(Array(stride(from: 0, to: t.images.count, by: 4)), id: \.self) { start in
                            HStack(spacing: 8) {
                                ForEach(start..<min(start + 4, t.images.count), id: \.self) { i in
                                    Button { viewing = Photos(images: t.images, start: i) } label: {
                                        Image(uiImage: t.images[i]).resizable().scaledToFill().frame(width: 70, height: 70).clipShape(RoundedRectangle(cornerRadius: 12))
                                    }
                                    .buttonStyle(.plain).accessibilityLabel("Photo \(i + 1), full screen")
                                }
                            }
                        }
                    }
                }
                ForEach(t.scans.indices, id: \.self) { i in packRow(t.scans[i]).frame(maxWidth: 290) }
                saidBubbles(t.text)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                bot(VStack(alignment: .leading, spacing: 8) { Text(Self.rich(t.text)); trailLines(t.result?["trail"] as? [String] ?? []); screenshotButton(t) })
                    .contextMenu { copyButton(t.text.replacingOccurrences(of: "**", with: "")) }
                if str(t.result?["engine"]) == "device" {
                    Label("Answered on this iPhone", systemImage: "bolt.fill").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary).padding(.leading, 6)
                }
                if let r = t.result {
                    card(r, turn: t.id)
                    // (no "Shared with the team · Looks wrong?" line under the cards any more: the owner found it odd,
                    // 28 Nov. Sharing, when switched on, still sends the chats, and the team reads them from there.)
                }
            }
        }
    }

    @ViewBuilder private func card(_ r: JSON, turn: UUID) -> some View {
        let meal = str(r["meal"]).isEmpty ? self.meal : str(r["meal"])   // "add to lunch" adds to lunch
        switch str(r["kind"]) {
        case "estimate":
            if let e = r["estimate"] as? JSON { estimateCard(e, turn: turn, meal: str(r["meal"]).isEmpty ? Meals.forEstimate(e, opened: meal) : meal) }
        case "plan":
            if let p = r["plan"] as? JSON { planCard(p, turn: turn, meal: str(r["meal"]).isEmpty ? Meals.now : meal) }
        case "edit":
            if let e = r["edit"] as? JSON { editCard(e, turn: turn, meal: meal) }
        case "recipe":
            if let rc = r["recipe"] as? JSON { recipeCard(rc, turn: turn, meal: meal) }
        case "lighter":
            if let l = r["lighter"] as? JSON { lighterCard(l, turn: turn, meal: meal) }
        case "takeaway":
            if let ta = r["takeaway"] as? JSON { takeawayCard(ta, turn: turn, meal: meal) }
        case "places":
            if let pl = r["places"] as? JSON { placesCard(pl) }
        case "options":
            if let op = r["options"] as? JSON { optionsCard(op) }
        case "quick":
            quickCard(list(r["foods"]), turn: turn, meal: meal)
        case "meal":
            // a meal as it happens: one running card, under the latest answer only (the earlier ones keep their words)
            if turns.last(where: { !$0.me && str($0.result?["kind"]) == "meal" })?.id == turn { MealRunCard(result: r, turn: turn, meal: meal) }
        default: EmptyView()
        }
    }

    private func panel<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) { c() }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func macros(_ k: Double, _ p: Double, _ c: Double, _ f: Double) -> some View {
        HStack(spacing: 14) {
            Text("\(Fmt.int(k)) kcal").font(.headline.weight(.heavy))
            Text("P \(Int(p.rounded()))g").foregroundStyle(.secondary); Text("C \(Int(c.rounded()))g").foregroundStyle(.secondary); Text("F \(Int(f.rounded()))g").foregroundStyle(.secondary)
        }
        .font(.subheadline.weight(.semibold)).monospacedDigit()
    }

    private func addButton(_ label: String, key: String, turn: UUID, action: @escaping () -> Void) -> some View {
        let tag = "\(turn)-\(key)"
        return Button {
            action(); withAnimation { done[turn, default: ""] += "|\(tag)" }
        } label: {
            Label(done[turn, default: ""].contains(tag) ? "Added" : label, systemImage: done[turn, default: ""].contains(tag) ? "checkmark" : "plus.circle.fill").font(.subheadline.weight(.bold))
        }
        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.small)
        .foregroundStyle(done[turn, default: ""].contains(tag) ? Color.primary : Theme.onAccent)
        .disabled(done[turn, default: ""].contains(tag))
    }

    private func estimateCard(_ e: JSON, turn: UUID, meal: String) -> some View {
        let k = num(e["kcal_total"]) ?? 0, p = num(e["protein_g"]) ?? 0, c = num(e["carbs_g"]) ?? 0, f = num(e["fat_g"]) ?? 0
        return panel {
            Text(str(e["name"])).font(.headline)
            // the shop once here, not in every part
            Text((str(e["shop"]).isEmpty ? "" : "\(str(e["shop"])) · ") + "\(Fmt.int(num(e["portion_g"]) ?? 0)) \(str(e["unit"]).isEmpty ? "g" : str(e["unit"]))")
                .font(.caption).foregroundStyle(.secondary)
            if let w = pos(e["weighedTotal"]) {
                // the plate's weight from their scale, which every part is held to
                let said: String = str(e["weighedFrom"]) == "scale" ? " \(Fmt.int(w)) g read off your scale" : " Weighed \(Fmt.int(w)) g in total"
                (Text(Image(systemName: "scalemass.fill")) + Text(said))
                    .font(.caption2.weight(.bold)).foregroundStyle(Theme.accent)
            }
            macros(k, p, c, f)
            if let r = Assistant.kcalRange(e) {
                Text("Could be \(Fmt.int(r.low))–\(Fmt.int(r.high)) kcal").font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            let parts = list(e["parts"])
            let own = parts.filter { ["label", "them"].contains(str($0["src"])) }.count
            let web = parts.first { str($0["src"]) == "web" }
            ForEach(keyed(parts)) { entry in
                let i = entry.index, pt = entry.item, key = "\(turn)-\(i)"
                let flagged = pt["flagged"] as? Bool == true, ok = !["", "ai"].contains(str(pt["src"])) && !flagged
                Button { withAnimation(.snappy) { openPart = openPart == key ? nil : key } } label: {
                    HStack(spacing: 10) {
                        // the food's own icon, with a small tick when it was checked against the food tables, amber when
                        // its numbers still look wrong for that kind of food (the warning below says why), nothing when unchecked
                        FoodDot(name: str(pt["name"]), size: 30, hint: str(pt["match"]))
                            .overlay(alignment: .bottomTrailing) {
                                if flagged || ok {
                                    Image(systemName: flagged ? "exclamationmark" : "checkmark").font(.system(size: 7, weight: .black)).foregroundStyle(.black)
                                        .frame(width: 13, height: 13).background(flagged ? Theme.warn : Color.green, in: Circle())
                                        .overlay(Circle().stroke(Color(.secondarySystemGroupedBackground), lineWidth: 2)).offset(x: 3, y: 3)
                                }
                            }
                            .accessibilityLabel(flagged ? "Check this one" : ok ? "Checked" : "Not checked")
                        Text(str(pt["name"])).font(.subheadline.weight(.medium)).foregroundStyle(.primary).multilineTextAlignment(.leading)
                        if !str(pt["weighed"]).isEmpty, str(pt["weighed"]) != "share" {   // a share of the plate's weight: said once, above
                            (Text(Image(systemName: str(pt["weighed"]) == "counted" ? "number" : "scalemass.fill")) + Text(" " + str(pt["weighed"])))
                                .font(.caption2.weight(.bold)).foregroundStyle(Theme.accent).fixedSize()
                        }
                        Spacer()
                        // rounded, as the total is (cut down, 290.6 showed 290 under a total of 1,006)
                        Text("\(Int((num(pt["grams"]) ?? 0).rounded())) g · \(Int((num(pt["kcal"]) ?? 0).rounded()))").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                        Image(systemName: openPart == key ? "chevron.down" : "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if openPart == key { partDetail(pt, index: i, turn: turn) }
            }
            flagList(e["flags"] as? [String] ?? [])
            let pending = !parts.isEmpty && parts.allSatisfy { str($0["src"]).isEmpty }   // not checked yet
            if pending { Label("Checking against the food database…", systemImage: "hourglass").font(.caption2).foregroundStyle(.secondary) }
            else if let web, parts.count == 1 { Text("From its label, found online: \(str(web["source"]))").font(.caption2).foregroundStyle(.secondary).lineLimit(3) }
            else if web != nil, parts.allSatisfy({ str($0["src"]) == "web" }) {   // every item from the shop's own published numbers
                // each item's own page (it cited the chicken's alone, nothing for the chips)
                let sources = parts.map { str($0["source"]) }.filter { !$0.isEmpty }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
                Text("From \(str(e["shop"]).isEmpty ? "the shop's" : Assistant.possessive(str(e["shop"]))) own published numbers: \(sources.joined(separator: " · "))")
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(6)
            }
            else if own > 0, own == parts.count { Text("Worked out from your label or your numbers.").font(.caption2).foregroundStyle(.secondary) }
            else { Text(Assistant.checkedLine(parts).map { "\($0)\(num(e["aiKcal"]).map { " (the AI first said \(Int($0)) kcal)" } ?? ""). An estimate, not a label." }
                             ?? "The AI's estimate: none of the parts could be checked against a food database.")
                .font(.caption2).foregroundStyle(.secondary) }
            // added, and still on the day: one taken off again can be added again
            let tag = "\(turn)-est", added = done[turn, default: ""].contains(tag) && (live.addedIDs[tag].map { store.hasItem($0) } ?? true)
            let asking = Assistant.worthWeighing(e)
            if !added, !pending, !asking.isEmpty { weighBox(parts, asking, turn: turn) }
            if e["size_unsure"] as? Bool == true, !added {
                // nothing in the photo showed its size: one tap says, and stays picked so it can be changed
                choiceRow("How big was it?", ["Small", "Regular", "Large"], picked: str(e["sizeAnswer"])) { answerSize(turn, $0) }
            }
            if e["eaten_unsure"] as? Bool == true, !added {
                // only a finished or part-eaten plate: the parts are the full serving, scaled to how much they had
                choiceRow("How much did you have?", Self.eaten.map { $0.name }, picked: str(e["eatenAnswer"]).isEmpty ? "All" : str(e["eatenAnswer"])) { answerEaten(turn, $0) }
            }
            let sauce = str(e["side_sauce"])
            if !sauce.isEmpty, !added, e["sauceAdded"] as? Bool != true, let food = Self.sauceFood(sauce) {
                // left out because it wasn't on the food: one tap puts the usual amount in
                choiceRow("Had \(sauce.lowercased())?", ["None"] + Self.spoons.map { $0.name }, picked: "") { name in
                    if let g = Self.spoons.first(where: { $0.name == name })?.grams { addSauce(turn, sauce, food, grams: g) } else { noSauce(turn) }
                }
            }
            // a plate of several things can be called what they call it, as a card of separate foods can
            let nameKey = "\(turn)-name", typed = (mealNames[nameKey] ?? "").trimmingCharacters(in: .whitespaces)
            if parts.count > 1, !added {
                HStack(spacing: 8) {
                    Text("Name").foregroundStyle(.secondary)
                    TextField(str(e["name"]), text: Binding(get: { mealNames[nameKey] ?? "" }, set: { mealNames[nameKey] = $0 })).submitLabel(.done)
                }
                .font(.subheadline).padding(.horizontal, 12).padding(.vertical, 9)
                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            HStack(spacing: 10) {
                // one clear Add, the full width left over; every control on the card 40 pt tall with the same corners
                Button {
                    var b = Assistant.basis(name: typed.isEmpty ? str(e["name"]) : typed, kcal: k, grams: num(e["portion_g"]), unit: str(e["unit"]).isEmpty ? "g" : str(e["unit"]), p: p, c: c, f: f)
                    // what the AI made it, kept on the item so a later change of amount can be learnt from
                    if !str(e["shop"]).isEmpty { b["shop"] = str(e["shop"]) }
                    if let g = pos(e["aiPortion"]) ?? pos(e["portion_g"]) { b["aiGrams"] = g; b["aiKcal"] = num(e["aiPortionKcal"]) ?? k }
                    b["aiMatches"] = parts.map { "\(str($0["name"])) → \(str($0["match"]).isEmpty ? "unchecked" : str($0["match"]))" }.joined(separator: "; ")
                    live.addedIDs[tag] = store.add(b, kcal: k, meal: meal)
                    withAnimation { done[turn, default: ""] += "|\(tag)" }
                } label: {
                    Label(added ? "Added" : "Add to \(meal.lowercased())", systemImage: added ? "checkmark" : "plus.circle.fill")
                        .font(.subheadline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity).frame(height: Self.control)
                        .foregroundStyle(added ? Color.primary : Theme.onAccent).background(Theme.accent.opacity(added ? 0.25 : 1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain).disabled(added)
                if !added && !parts.isEmpty {   // the whole plate a size down or up, every part with it
                    let start = pos(e["pctBase"]) ?? pos(e["aiPortion"]) ?? pos(e["portion_g"]) ?? 1
                    // 10% steps of what the AI first said (100, 90, 80…), or a percentage typed in the middle
                    let pct = ((num(e["portion_g"]) ?? start) / start * 100).rounded()
                    SizeStepper(less: { setPercent(turn, Self.step(pct, by: -10, min: 10)) }, more: { setPercent(turn, Self.step(pct, by: 10, min: 10)) }) {
                        NumberBox(value: pct, unit: "%") { setPercent(turn, $0) }
                    }
                }
            }
        }
    }

    /// Whether an answer shows a card (a plain answer has none, so nothing to call wrong but the words).
    private func hasCard(_ r: JSON, turn: UUID) -> Bool {
        // a meal's running card is under its latest answer only
        if str(r["kind"]) == "meal" { return turns.last(where: { !$0.me && str($0.result?["kind"]) == "meal" })?.id == turn }
        return ["plan", "edit", "recipe", "lighter", "takeaway", "places", "options", "quick"].contains(str(r["kind"]))
    }

    /// While they're sharing chats with the team: one small line under a card, its "Looks wrong?" a short report (28 Nov).
    private func wrongLine(_ turn: UUID) -> some View {
        let sent = reported.contains(turn)
        return HStack {
            Text(sent ? "Sent to the team. Thanks!" : "Shared with the team").foregroundStyle(.secondary)
            Spacer()
            if !sent {
                Button("Looks wrong?") { reporting = Reporting(id: turn) }.fontWeight(.semibold).foregroundStyle(Theme.accent)
            }
        }
        .font(.caption).buttonStyle(.plain)
    }

    /// "Know how much?": the weight (or count, for food in pieces) of the foods carrying the most calories that were
    /// judged from the photo. A weight typed is the part's, held through every follow-up, and it leaves the box.
    private func weighBox(_ parts: [JSON], _ asking: [Int], turn: UUID) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            let weighedPlate = pos(estimate(turn)["weighedTotal"]) != nil
            let ask: String = weighedPlate ? "Weighed each? " : "Know how much? "
            let why: String = weighedPlate ? "Only if you split them" : "Calories and macros will be much more accurate"
            (Text(ask).foregroundStyle(.primary) + Text(why).foregroundStyle(.secondary))
                .font(.caption.weight(.semibold)).padding(.vertical, 8)
            ForEach(asking, id: \.self) { i in
                let pt = parts[i], g = num(pt["grams"]) ?? 0, piece = Assistant.pieces(str(pt["size"]))
                let name = str(pt["name"]).split(separator: ",").first.map(String.init) ?? str(pt["name"])
                let total = pos(estimate(turn)["weighedTotal"])
                let looks: String = pos(pt["low"]).flatMap { l in pos(pt["high"]).map { "looks about \(Fmt.int(l))–\(Fmt.int($0)) g" } } ?? "looks about \(Fmt.int(g)) g"
                let counted: String? = piece.map { str(pt["weighed"]) == "counted" ? "\($0.n) × about \(Fmt.int($0.each)) g" : "counted \($0.n) in the photo" }
                let shared: String? = str(pt["weighed"]) == "share" ? total.map { "about \(Fmt.int(g)) of the \(Fmt.int($0)) g" } : nil
                let hint: String = shared ?? counted ?? looks
                Divider()
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).font(.subheadline)
                        Text(hint).font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    if let piece {
                        SizeStepper(less: { count(turn, index: i, piece.n - 1, each: piece.each) }, more: { count(turn, index: i, piece.n + 1, each: piece.each) }) {
                            Text("\(piece.n)").font(.subheadline.weight(.bold)).monospacedDigit()
                        }
                    } else {
                        AmountField(unit: "g") { weigh(turn, index: i, grams: $0) }
                    }
                }
                .frame(minHeight: 52)
            }
        }
        .padding(.horizontal, 12).padding(.bottom, 4)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    /// A weight typed in the box: the part at those grams, locked there (give or take 10%) for every follow-up.
    private func weigh(_ turn: UUID, index i: Int, grams g: Double, size: String? = nil, mark: String = "weighed") {
        let parts = list(estimate(turn)["parts"])
        guard parts.indices.contains(i), let was = pos(parts[i]["grams"]), g > 0 else { return }
        withAnimation(.snappy) {
            change(turn) { parts in
                parts[i] = scaled(parts[i], g / was); parts[i]["grams"] = g.rounded()
                parts[i]["weighed"] = mark; parts[i]["locked"] = true
                parts[i]["low"] = (g * (1 - Assistant.lockedSlack)).rounded(); parts[i]["high"] = (g * (1 + Assistant.lockedSlack)).rounded()
                if let size { parts[i]["size"] = size }
                // one share of the scale's total weighed by itself: what's left of the total goes to the other shares
                if let total = estimate(turn)["weighedTotal"] { parts = list(Assistant.reshared(["parts": parts, "weighedTotal": total], weighed: i)["parts"]) }
            }
        }
        logCorrection(turn, mark == "counted" ? "count" : "weighed", part: parts[i], from: was, to: g.rounded())
    }

    /// A count changed in the box: that many pieces at the weight of one.
    private func count(_ turn: UUID, index i: Int, _ n: Int, each: Double) {
        guard n >= 1 else { return }
        weigh(turn, index: i, grams: Double(n) * each, size: "\(n) × ~\(Fmt.int(each)) g", mark: "counted")
    }

    /// Every button on the estimate card is this tall, with 12 pt corners.
    static let control: CGFloat = 40

    /// A question on the card with a row of equal buttons, the picked one filled.
    private func choiceRow(_ title: String, _ names: [String], picked: String, _ tap: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach(names, id: \.self) { name in
                    let on = picked == name
                    Button { tap(name) } label: {
                        Text(name).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity).frame(height: Self.control)
                            .foregroundStyle(on ? Theme.onAccent : .primary)
                            .background(on ? Theme.accent : Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    static let eaten: [(name: String, share: Double)] = [("¼", 0.25), ("½", 0.5), ("¾", 0.75), ("All", 1)]
    static let spoons: [(name: String, grams: Double)] = [("1 tsp", 5), ("1 tbsp", 15), ("2 tbsp", 30)]

    /// The table's entry for a side sauce the AI named, so it can be added with real numbers (nil: no offer).
    static func sauceFood(_ name: String) -> FoodTable.Food? { FoodTable.current.best(name, tags: ["bought"]) }

    /// A tapped part: the size the AI judged it at, the entry it was counted as (with Change), and its grams to type over.
    private func partDetail(_ pt: JSON, index i: Int, turn: UUID) -> some View {
        let g = num(pt["grams"]) ?? 0, canChange = !["label", "them", "web"].contains(str(pt["src"]))
        return VStack(spacing: 0) {
            if !str(pt["size"]).isEmpty {
                detailRow("Sized") { Text(str(pt["size"])).foregroundStyle(.primary).multilineTextAlignment(.trailing) }
                Divider()
            }
            Button { if canChange { changing = PartRef(turn: turn, index: i, part: pt) } } label: {
                detailRow("Counted as") {
                    HStack(spacing: 6) {
                        // a shop's published numbers aren't the AI's (the chips had the tick and said they were)
                        Text(!str(pt["match"]).isEmpty ? str(pt["match"]) : str(pt["src"]) == "web" ? "Its own published numbers" : "The AI's own numbers")
                            .foregroundStyle(.primary).multilineTextAlignment(.trailing)
                        if canChange { Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary) }
                    }
                }
            }
            .buttonStyle(.plain).disabled(!canChange)
            Divider()
            detailRow("Amount") {
                // just this part a size down or up, or its grams typed in the middle
                // 10 g steps, 5 g under 50 g, landing on round numbers (97 → 90 → 80)
                let by: Double = g < 50 ? 5 : 10
                SizeStepper(less: { setGrams(turn, index: i, to: Self.step(g, by: -by, min: by)) }, more: { setGrams(turn, index: i, to: Self.step(g, by: by, min: by)) }) {
                    NumberBox(value: g, unit: "g") { setGrams(turn, index: i, to: $0) }
                }
            }
        }
        .font(.caption)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func detailRow<V: View>(_ label: String, @ViewBuilder _ value: () -> V) -> some View {
        HStack(spacing: 12) {
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            value()
        }
        .padding(.horizontal, 12).frame(minHeight: 48).contentShape(Rectangle())
    }

    // MARK: changing an estimate before it's added

    /// Changes a turn's estimate in place (parts, then the totals from them), remembering what the AI first said.
    /// A part's own amount changed (plate false): the plate stepper starts again at 100% of the new plate. Its
    /// percentage is of what the AI first said, so cutting the chips to 125 g showed 85% beside a total that already
    /// counted it, as if Add would take another 15% off (it didn't; it added the total shown).
    private func change(_ turn: UUID, plate: Bool = false, _ edit: (inout [JSON]) -> Void) {
        guard let t = turns.firstIndex(where: { $0.id == turn }), var r = turns[t].result, var e = r["estimate"] as? JSON else { return }
        if e["aiPortion"] == nil { e["aiPortion"] = e["portion_g"] ?? 0; e["aiPortionKcal"] = e["kcal_total"] ?? 0 }
        var parts = list(e["parts"])
        edit(&parts)
        func sum(_ k: String) -> Double { parts.reduce(0) { $0 + (num($1[k]) ?? 0) } }
        e["parts"] = parts
        e["kcal_total"] = sum("kcal").rounded(); e["protein_g"] = sum("protein_g"); e["carbs_g"] = sum("carbs_g"); e["fat_g"] = sum("fat_g")
        e["portion_g"] = sum("grams").rounded()
        if !plate { e["pctBase"] = e["portion_g"] }
        r["estimate"] = e
        var all = turns; all[t].result = r; turns = all
    }

    /// Changes when anything on a card does, to know when to save the chat again.
    private var cardsKey: String {
        let cards = turns.map { t -> String in
            let e = dict(t.result?["estimate"])
            return "\(t.id)\(num(e["kcal_total"]) ?? 0)/\(num(e["portion_g"]) ?? 0)/\(list(e["parts"]).count)/\(str(e["sizeAnswer"]))\(str(e["eatenAnswer"]))\(e["sauceAdded"] != nil)"
        }
        return cards.joined(separator: ",") + "\(done.sorted { $0.key.uuidString < $1.key.uuidString }.map(\.value))\(addedFoods.mapValues { $0.sorted() }.sorted { $0.key < $1.key }.map { "\($0.key)\($0.value)" })\(mealNames.sorted { $0.key < $1.key }.map(\.value))"
    }

    private func estimate(_ turn: UUID) -> JSON { dict(turns.first { $0.id == turn }?.result?["estimate"]) }

    /// What changed, kept for learning how far off the AI runs (nothing reads it yet).
    private func logCorrection(_ turn: UUID, _ change: String, part: JSON, from: Any, to: Any) {
        let e = estimate(turn)
        store.perform(["type": "correction", "row": ["at": ISO.now(), "name": str(part["name"]), "plate": str(e["name"]), "shop": str(e["shop"]),
                                                    "kind": FoodKind.of(str(part["name"])).rawValue, "change": change, "from": from, "to": to,
                                                    "match": str(part["match"]), "size": str(part["size"])] as JSON])
    }

    private func scaled(_ p: JSON, _ f: Double) -> JSON {
        var x = p
        // small parts keep a decimal: 2 g of oil at 20% went to 0 g and 0 kcal, and stayed 0 at any percentage after
        func kept(_ v: Double) -> Double { v < 10 ? (v * 10).rounded() / 10 : v.rounded() }
        x["grams"] = kept((num(p["grams"]) ?? 0) * f); x["kcal"] = kept((num(p["kcal"]) ?? 0) * f)
        for m in ["protein_g", "carbs_g", "fat_g"] { if let v = num(p[m]) { x[m] = v * f } }
        return x
    }

    /// The next round number up or down: 97 down by 10 is 90, 90 down is 80, 97 up is 100. Never below the minimum.
    static func step(_ v: Double, by d: Double, min lo: Double) -> Double {
        let size = abs(d), onStep = (v / size).rounded() * size == v.rounded()
        let next = d < 0 ? (onStep ? v.rounded() - size : (v / size).rounded(.down) * size)
                         : (onStep ? v.rounded() + size : (v / size).rounded(.up) * size)
        return max(lo, next)
    }

    /// The whole plate at a percentage of what the AI first said.
    private func setPercent(_ turn: UUID, _ pct: Double) {
        let e = estimate(turn), start = pos(e["pctBase"]) ?? pos(e["aiPortion"]) ?? pos(e["portion_g"]) ?? 0, now = pos(e["portion_g"]) ?? 0
        guard start > 0, now > 0, pct > 0 else { return }
        let f = start * pct / 100 / now
        if abs(f - 1) > 0.001 { scale(turn, by: f) }
    }

    private func scale(_ turn: UUID, by f: Double) {
        let before = num(estimate(turn)["portion_g"]) ?? 0
        change(turn, plate: true) { parts in parts = parts.map { scaled($0, f) } }
        logCorrection(turn, f < 1 ? "smaller" : "bigger", part: ["name": str(estimate(turn)["name"])], from: before, to: num(estimate(turn)["portion_g"]) ?? 0)
    }

    /// Small, Regular or Large for a plate the AI couldn't size: the whole plate scaled, and the question gone.
    /// Small, Regular or Large for a plate the AI couldn't size: the whole plate scaled from whatever was picked before
    /// (Small then Large is ×1.3 / ×0.75), and the choice kept highlighted.
    private func answerSize(_ turn: UUID, _ name: String) {
        func factor(_ n: String) -> Double { n == "Small" ? 0.75 : n == "Large" ? 1.3 : 1 }
        let was = str(estimate(turn)["sizeAnswer"])
        guard was != name else { return }
        let f = factor(name) / factor(was.isEmpty ? "Regular" : was)
        if f != 1 { scale(turn, by: f) }
        guard let t = turns.firstIndex(where: { $0.id == turn }), var r = turns[t].result, var e = r["estimate"] as? JSON else { return }
        e["sizeAnswer"] = name; r["estimate"] = e
        var all = turns; all[t].result = r
        withAnimation(.snappy) { turns = all }
        if f == 1 { logCorrection(turn, "regular", part: ["name": str(e["name"])], from: num(e["portion_g"]) ?? 0, to: num(e["portion_g"]) ?? 0) }
    }

    /// ¼, ½, ¾ or All of a plate photographed after: every part scaled from whatever was picked before (All at first).
    private func answerEaten(_ turn: UUID, _ name: String) {
        func share(_ n: String) -> Double { Self.eaten.first { $0.name == n }?.share ?? 1 }
        let was = str(estimate(turn)["eatenAnswer"])
        guard was != name, was != "" || name != "All" else { return }
        // not through scale: eating half isn't the AI sizing it wrong, so it isn't logged as a correction
        let f = share(name) / share(was.isEmpty ? "All" : was)
        change(turn, plate: true) { parts in parts = parts.map { scaled($0, f) } }
        guard let t = turns.firstIndex(where: { $0.id == turn }), var r = turns[t].result, var e = r["estimate"] as? JSON else { return }
        e["eatenAnswer"] = name; r["estimate"] = e
        var all = turns; all[t].result = r
        withAnimation(.snappy) { turns = all }
    }

    /// The side sauce they did have, as its own checked part, and the offer gone.
    private func addSauce(_ turn: UUID, _ name: String, _ food: FoodTable.Food, grams: Double) {
        let part = Assistant.checked(["name": name, "grams": grams, "numbers_from": "estimate"], kcal100: food.kcal, p100: food.p, c100: food.c, f100: food.f,
                                     source: FoodTable.current.src, match: food.name)
        withAnimation(.snappy) { change(turn) { parts in parts.append(part) } }
        guard let t = turns.firstIndex(where: { $0.id == turn }), var r = turns[t].result, var e = r["estimate"] as? JSON else { return }
        e["sauceAdded"] = true; r["estimate"] = e
        var all = turns; all[t].result = r; turns = all
        logCorrection(turn, "part added", part: part, from: 0, to: grams)
    }

    /// None: the offer goes and nothing's added.
    private func noSauce(_ turn: UUID) {
        guard let t = turns.firstIndex(where: { $0.id == turn }), var r = turns[t].result, var e = r["estimate"] as? JSON else { return }
        e["sauceAdded"] = true; r["estimate"] = e
        var all = turns; all[t].result = r
        withAnimation(.snappy) { turns = all }
    }

    private func setGrams(_ turn: UUID, index i: Int, to g: Double) {
        let parts = list(estimate(turn)["parts"])
        guard parts.indices.contains(i), let was = pos(parts[i]["grams"]), g > 0, abs(g - was) >= 1 else { return }
        // marked as theirs, with what the AI had said: the next card is told to keep it (a pack typed in at 605 g went
        // back to the AI's own guess when the card was redone, 9 Dec)
        change(turn) { parts in
            let first = parts[i]["byHandFrom"] ?? was
            parts[i] = scaled(parts[i], g / was); parts[i]["grams"] = g.rounded(); parts[i]["byHand"] = true; parts[i]["byHandFrom"] = first
        }
        logCorrection(turn, "grams", part: parts[i], from: was, to: g.rounded())
    }

    private func setMatch(_ ref: PartRef, to food: FoodTable.Food) {
        let old = str(ref.part["match"])
        change(ref.turn) { parts in
            guard parts.indices.contains(ref.index) else { return }
            parts[ref.index] = Assistant.checked(parts[ref.index], kcal100: food.kcal, p100: food.p, c100: food.c, f100: food.f, source: FoodTable.current.src, match: food.name)
        }
        logCorrection(ref.turn, "match", part: ref.part, from: old, to: food.name)
    }

    private func planCard(_ plan: JSON, turn: UUID, meal: String) -> some View {
        panel {
            ForEach(list(plan["suggestions"]).indices, id: \.self) { i in
                let s = list(plan["suggestions"])[i], k = num(s["kcal"]) ?? 0
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(str(s["name"])).font(.subheadline.weight(.bold))
                        Spacer()
                        Text("\(Fmt.int(k))").font(.subheadline.weight(.heavy)).monospacedDigit()
                    }
                    Text("\(str(s["amount"])) · \(str(s["why"]))").font(.caption).foregroundStyle(.secondary)
                    addButton("Add", key: "plan\(i)", turn: turn) {
                        store.add(Assistant.basis(name: str(s["name"]), kcal: k, grams: nil, p: num(s["protein_g"]) ?? 0, c: num(s["carbs_g"]) ?? 0, f: num(s["fat_g"]) ?? 0), kcal: k, meal: meal)
                    }
                }
                if i < list(plan["suggestions"]).count - 1 { Divider() }
            }
        }
    }

    @ViewBuilder private func editCard(_ edit: JSON, turn: UUID, meal: String) -> some View {
        let acts = list(edit["actions"])
        // (21 Dec) a change to the daily calories: the week as it would be. Once made (or already so) it's the week as it is
        if let c = caloriesSet[turn] ?? Assistant.caloriesChange(edit, store: store) { caloriesCard(c, turn: turn) }
        else if acts.contains(where: { Assistant.caloriesDay($0) != nil }) {
            panel { Label("Your calories are already set to this.", systemImage: "checkmark.circle").font(.subheadline).foregroundStyle(.secondary) }
        }
        // only foods to add, two or more (a dinner's ingredients): each can go on by itself, or the lot as one meal
        else if acts.count >= 2, acts.allSatisfy({ str($0["action"]) == "add" }) { mealCard(acts, flags: edit["flags"] as? [String] ?? [], turn: turn, meal: meal) }
        else { changesCard(edit, acts: acts, turn: turn, meal: meal) }
    }

    /// Foods to add, as a meal or one at a time: a + on each puts just that one on (it turns into a tick); Add as a meal
    /// puts the rest on as one food, named as they like (the meal to start), with their totals; Add separately puts each
    /// on as its own row, as Make these changes did.
    private func mealCard(_ acts: [JSON], flags: [String], turn: UUID, meal: String) -> some View {
        let key = turn.uuidString, gone = addedFoods[key] ?? [], all = done[turn, default: ""].contains("|meal")
        let left = acts.indices.filter { !gone.contains($0) && !all }
        let k = left.reduce(0.0) { $0 + (num(acts[$1]["kcal"]) ?? 0) }, p = left.reduce(0.0) { $0 + (num(acts[$1]["protein_g"]) ?? 0) }
        return panel {
            ForEach(acts.indices, id: \.self) { i in
                let a = acts[i], on = gone.contains(i) || all
                HStack(spacing: 11) {
                    FoodDot(name: str(a["name"]), size: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(str(a["name"])).font(.subheadline.weight(.semibold))
                        Text("\(Fmt.int(num(a["kcal"]) ?? 0)) kcal · P \(Int((num(a["protein_g"]) ?? 0).rounded()))g · C \(Int((num(a["carbs_g"]) ?? 0).rounded()))g · F \(Int((num(a["fat_g"]) ?? 0).rounded()))g")
                            .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 6)
                    Button {
                        store.add(Self.food(a), kcal: num(a["kcal"]) ?? 0, meal: meal)
                        withAnimation(.snappy) { addedFoods[key, default: []].insert(i) }
                    } label: {
                        Image(systemName: on ? "checkmark" : "plus").font(.system(size: 17, weight: .bold)).foregroundStyle(on ? Color.black : Theme.onAccent)
                            .frame(width: 36, height: 36).background(on ? AnyShapeStyle(Theme.walk) : Theme.accentFill, in: Circle())
                    }
                    .buttonStyle(.plain).disabled(on)
                    .accessibilityLabel(on ? "\(str(a["name"])) added" : "Add \(str(a["name"])) on its own")
                }
            }
            flagList(flags)
            if !left.isEmpty {
                HStack(spacing: 8) {
                    Text("Name").foregroundStyle(.secondary)
                    TextField(meal, text: Binding(get: { mealNames[key] ?? "" }, set: { mealNames[key] = $0 })).submitLabel(.done)
                }
                .font(.subheadline).padding(.horizontal, 12).padding(.vertical, 9)
                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                (Text(gone.isEmpty ? "" : "The other \(left.count): ").foregroundStyle(.secondary) + Text("\(Fmt.int(k)) kcal").bold() + Text(" · \(Int(p.rounded())) g protein").foregroundStyle(.secondary))
                    .font(.footnote)
                HStack(spacing: 8) {
                    Button {
                        let name = (mealNames[key] ?? "").trimmingCharacters(in: .whitespaces)
                        store.add(Self.meal(left.map { acts[$0] }, name: name.isEmpty ? meal : name), kcal: k, meal: meal)
                        withAnimation(.snappy) { done[turn, default: ""] += "|meal" }
                    } label: { Label("Add as a meal", systemImage: "plus.circle.fill").font(.subheadline.weight(.bold)) }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.small).foregroundStyle(Theme.onAccent)
                    Button {
                        let ids = left.map { store.add(Self.food(acts[$0]), kcal: num(acts[$0]["kcal"]) ?? 0, meal: meal) }
                        if ids.count > 1 { store.undo = Store.Undo(ids: ids, label: "Added \(ids.count) foods", at: Date()) }
                        withAnimation(.snappy) { done[turn, default: ""] += "|meal" }
                    } label: { Text("Add separately").font(.subheadline.weight(.bold)) }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small)
                }
            } else {
                Label("All added", systemImage: "checkmark.circle.fill").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.walk)
            }
        }
    }

    /// One food to add, as an edit card describes it.
    private static func food(_ a: JSON) -> JSON {
        Assistant.basis(name: str(a["name"]), kcal: num(a["kcal"]) ?? 0, grams: nil, p: num(a["protein_g"]) ?? 0, c: num(a["carbs_g"]) ?? 0, f: num(a["fat_g"]) ?? 0)
    }

    /// Several foods as one: their totals under one name, and the foods named on it ("8 ingredients" on Today).
    private static func meal(_ acts: [JSON], name: String) -> JSON {
        func sum(_ k: String) -> Double { acts.reduce(0) { $0 + (num($1[k]) ?? 0) } }
        var b = Assistant.basis(name: name, kcal: sum("kcal"), grams: nil, p: sum("protein_g"), c: sum("carbs_g"), f: sum("fat_g"))
        b["ingredients"] = acts.map { str($0["name"]) }
        return b
    }

    private func changesCard(_ edit: JSON, acts: [JSON], turn: UUID, meal: String) -> some View {
        return panel {
            ForEach(keyed(acts)) { entry in
                let a = entry.item
                VStack(alignment: .leading, spacing: 2) {
                    Label(describe(a), systemImage: ["add": "plus.circle", "remove": "minus.circle", "update": "pencil.circle", "workout": "figure.walk"][str(a["action"])] ?? "circle")
                        .font(.subheadline)
                    // each change's numbers before it's made, so a slip shows at a glance
                    if ["add", "update"].contains(str(a["action"])), let k = num(a["kcal"]) {
                        Text("\(Fmt.int(k)) kcal · P \(Int((num(a["protein_g"]) ?? 0).rounded()))g · C \(Int((num(a["carbs_g"]) ?? 0).rounded()))g · F \(Int((num(a["fat_g"]) ?? 0).rounded()))g")
                            .font(.caption).monospacedDigit().foregroundStyle(.secondary).padding(.leading, 28)
                    }
                }
            }
            flagList(edit["flags"] as? [String] ?? [])
            let key = "edit"
            Button {
                let result = Assistant.apply(edit, meal: meal, store: store)
                withAnimation { done[turn, default: ""] += "|\(turn)-\(key)|" + result.joined(separator: ". ") }
            } label: {
                Label(done[turn, default: ""].contains("\(turn)-\(key)") ? "Done" : "Make these changes", systemImage: done[turn, default: ""].contains("\(turn)-\(key)") ? "checkmark" : "checkmark.circle.fill").font(.subheadline.weight(.bold))
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.small).foregroundStyle(Theme.onAccent)
            .disabled(done[turn, default: ""].contains("\(turn)-\(key)"))
        }
    }

    /// A change to the daily calories (design/assistant-calories-mockup, 21 Dec): the week as it would be, Monday first,
    /// the days that change in the accent with their old number struck through, the others grey; one tap makes it.
    private func caloriesCard(_ c: CaloriesChange, turn: UUID) -> some View {
        let order: [Int] = [1, 2, 3, 4, 5, 6, 0]
        let top: Double = Double(max(c.now.max() ?? 1, 1))
        let avg: Double = (Double(c.now.reduce(0, +)) / 7).rounded()
        let made: Bool = done[turn, default: ""].contains("\(turn)-calories")
        return panel {
            HStack(alignment: .firstTextBaseline) {
                Text("Your daily calories").font(.subheadline.weight(.semibold))
                Spacer(minLength: 6)
                Text("\(Fmt.int(avg)) a day avg").font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(order, id: \.self) { (d: Int) in caloriesBar(was: c.was[d], now: c.now[d], day: d, top: top) }
            }
            caloriesButtons(c, turn: turn, made: made)
        }
    }

    /// (1 Jan, design/week-only-mockup) The card asks: this week only, or every week. One button before, and "move my
    /// leftovers to Saturday" changed every week to come. An undo, and a change already made, have the one.
    @ViewBuilder private func caloriesButtons(_ c: CaloriesChange, turn: UUID, made: Bool) -> some View {
        let week: Bool = done[turn, default: ""].contains("\(turn)-calories-week")
        if made || c.undo != 0 {
            Button { setCalories(c, turn: turn, weekOnly: false) } label: {
                Label(made ? (week ? "Changed for this week" : "Changed") : "Change my calories", systemImage: made ? "checkmark" : "checkmark.circle.fill").font(.subheadline.weight(.bold))
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.small).foregroundStyle(made ? Color.primary : Theme.onAccent)
            .disabled(made)
        } else {
            HStack(spacing: 8) {
                Button { setCalories(c, turn: turn, weekOnly: true) } label: { Text("Just this week").font(.subheadline.weight(.bold)) }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.small).foregroundStyle(Theme.onAccent)
                Button { setCalories(c, turn: turn, weekOnly: false) } label: { Text("Every week").font(.subheadline.weight(.bold)) }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small).tint(.primary)
            }
            Text("This week only goes back to your usual week on Monday.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func setCalories(_ c: CaloriesChange, turn: UUID, weekOnly: Bool) {
        Assistant.applyCalories(c, store: store, weekOnly: weekOnly)
        caloriesSet[turn] = c
        withAnimation { done[turn, default: ""] += weekOnly ? "|\(turn)-calories|\(turn)-calories-week|" : "|\(turn)-calories|" }
    }

    private func caloriesBar(was: Int, now: Int, day: Int, top: Double) -> some View {
        let changed: Bool = was != now
        let letter: String = ["S", "M", "T", "W", "T", "F", "S"][day]
        let name: String = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][day]
        let height: CGFloat = max(10, 70 * CGFloat(now) / CGFloat(top))
        return VStack(spacing: 3) {
            Text(changed ? Fmt.int(Double(was)) : " ").font(.system(size: 9.5)).monospacedDigit().strikethrough(changed).foregroundStyle(.tertiary)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(Fmt.int(Double(now))).font(.system(size: 11, weight: changed ? .bold : .semibold)).monospacedDigit()
                .foregroundStyle(changed ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.secondary)).lineLimit(1).minimumScaleFactor(0.7)
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(changed ? Theme.accentFill : AnyShapeStyle(Color(.tertiarySystemFill))).frame(height: height)
            Text(letter).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(changed ? "\(name): \(now) calories, was \(was)" : "\(name): \(now) calories")
    }

    /// What the checks found: numbers fixed from the macros, or values that look wrong for that kind of food.
    @ViewBuilder private func flagList(_ flags: [String]) -> some View {
        if !flags.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(flags, id: \.self) { f in
                    Label(f, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(Theme.warn)
                }
            }
        }
    }

    private func describe(_ a: JSON) -> String {
        let name = str(a["name"]).isEmpty ? str(a["target"]) : str(a["name"])
        switch str(a["action"]) {
        case "add": return "Add \(name)\(Assistant.addMeal(a).map { " to \($0)" } ?? "")\(num(a["kcal"]).map { ", \(Int($0)) kcal" } ?? "")"
        case "remove": return "Remove \(str(a["target"]))"
        case "update": return "Change \(str(a["target"]))\(num(a["kcal"]).map { " to \(Int($0)) kcal" } ?? "")"
        case "workout": return "Log \(str(a["activity"])), \(Int(num(a["minutes"]) ?? 0)) min"
        default: return name
        }
    }

    private func recipeCard(_ rc: JSON, turn: UUID, meal: String) -> some View {
        let all = list(rc["ingredients"]), portions = max(1, num(rc["portions"]) ?? 1)
        // what's taken out stays on the card, greyed with Put back, but out of the numbers and of what's saved
        let ings = all.filter { $0["removed"] as? Bool != true }
        let total = ings.reduce(0) { $0 + (num($1["kcal"]) ?? 0) }
        let p = ings.reduce(0) { $0 + (num($1["protein_g"]) ?? 0) }, c = ings.reduce(0) { $0 + (num($1["carbs_g"]) ?? 0) }, f = ings.reduce(0) { $0 + (num($1["fat_g"]) ?? 0) }
        let items: [JSON] = ings.map { i in
            var it = Assistant.basis(name: str(i["name"]), kcal: num(i["kcal"]) ?? 0, grams: num(i["grams"]), p: num(i["protein_g"]) ?? 0, c: num(i["carbs_g"]) ?? 0, f: num(i["fat_g"]) ?? 0)
            it["id"] = uid(); it["kcal"] = Int((num(i["kcal"]) ?? 0).rounded()); it["grams"] = num(i["grams"]) ?? 0; it["unitLabel"] = "g"
            return it
        }
        return panel {
            if rc["book"] as? Bool == true {
                // found in the recipe book on the phone (2 Dec): no AI, numbers checked once against the food tables
                Label("From the recipe book · checked", systemImage: "checkmark.seal.fill")
                    .font(.caption.weight(.bold)).foregroundStyle(BookStyle.green).lineLimit(1)
                    .padding(.horizontal, 9).padding(.vertical, 4).background(BookStyle.green.opacity(0.14), in: Capsule())
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(str(rc["name"])).font(.headline).fixedSize(horizontal: false, vertical: true)
                if !str(rc["local"]).isEmpty { Text(str(rc["local"])).font(.subheadline.weight(.semibold)).foregroundStyle(BookStyle.lilac) }
            }
            Text("\(Fmt.one(portions)) portion\(portions == 1 ? "" : "s")\(portions == 1 ? "" : " · per portion:")").font(.caption).foregroundStyle(.secondary)
            macros(total / portions, p / portions, c / portions, f / portions)
            // each ingredient as the foods card shows a food: its picture, its name, its numbers under it, the grams beside,
            // and ⇄ to scan your own pack in its place, swap in a food you log, or take it out
            ForEach(all.indices, id: \.self) { i in
                recipeLine(all[i], index: i, turn: turn, portions: portions)
            }
            let steps = rc["steps"] as? [String] ?? []
            if !steps.isEmpty {
                // the method on one line until it's wanted
                let open = openMethod.contains(turn)
                Divider()
                Button { withAnimation(.snappy) { if open { openMethod.remove(turn) } else { openMethod.insert(turn) } } } label: {
                    HStack {
                        Text("Method").font(.subheadline.weight(.bold)).foregroundStyle(.primary)
                        Spacer()
                        Text("\(steps.count) step\(steps.count == 1 ? "" : "s")").font(.footnote).foregroundStyle(.secondary)
                        Image(systemName: open ? "chevron.up" : "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if open {
                    VStack(alignment: .leading, spacing: 4) { ForEach(steps.indices, id: \.self) { i in Text("\(i + 1). \(steps[i])").font(.caption) } }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            // their own name for it, as the foods card has: the dish's to start with
            let key = turn.uuidString, typed = (mealNames[key] ?? "").trimmingCharacters(in: .whitespaces), named = typed.isEmpty ? str(rc["name"]) : typed
            HStack(spacing: 8) {
                Text("Name").foregroundStyle(.secondary)
                TextField(str(rc["name"]), text: Binding(get: { mealNames[key] ?? "" }, set: { mealNames[key] = $0 })).submitLabel(.done)
            }
            .font(.subheadline).padding(.horizontal, 12).padding(.vertical, 9)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            HStack(spacing: 8) {
                addButton("Add a portion", key: "portion", turn: turn) {
                    store.add(Assistant.basis(name: named, kcal: total / portions, grams: nil, p: p / portions, c: c / portions, f: f / portions), kcal: total / portions, meal: meal)
                }
                // the quieter of the two: saving it for another day
                let tag = "\(turn)-save", saved = done[turn, default: ""].contains(tag)
                Button {
                    store.perform(["type": "saveMeal", "meal": ["id": uid(), "name": named, "portions": portions, "items": items, "steps": steps, "saved": true, "updatedAt": ISO.now()] as JSON])
                    withAnimation { done[turn, default: ""] += "|\(tag)" }
                } label: {
                    // the app's own bookmark, filled once saved
                    HStack(spacing: 5) { GlyphIcon(glyph: .save, size: 16, filled: saved); Text(saved ? "Saved" : "Save as a recipe") }.font(.subheadline.weight(.bold))
                }
                .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small).disabled(saved)
            }
        }
    }

    /// One ingredient on a recipe card. Taken out: greyed, with Put back. Swapped: what it's instead of, and ↺.
    private func recipeLine(_ g: JSON, index i: Int, turn: UUID, portions: Double) -> some View {
        let out = g["removed"] as? Bool == true, from = str(g["swappedFrom"])
        let numbers = "\(Fmt.int(num(g["kcal"]) ?? 0)) kcal · P \(Int((num(g["protein_g"]) ?? 0).rounded()))g · C \(Int((num(g["carbs_g"]) ?? 0).rounded()))g · F \(Int((num(g["fat_g"]) ?? 0).rounded()))g"
        var under = numbers
        if out { under = "taken out" }
        else if !from.isEmpty { under = "instead of \(from.lowercased())" }
        else if !str(g["note"]).isEmpty { under = str(g["note"]) }
        else if g["added"] as? Bool == true { under = "added · " + numbers }
        return HStack(spacing: 11) {
            FoodDot(name: str(g["name"]), size: 30)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(str(g["name"])).font(.subheadline.weight(.semibold)).strikethrough(out).lineLimit(2)
                    if g["scanned"] as? Bool == true, !out {
                        Text("SCANNED").font(.caption2.weight(.heavy)).foregroundStyle(Theme.bg)
                            .padding(.horizontal, 5).padding(.vertical, 1).background(BookStyle.honey, in: RoundedRectangle(cornerRadius: 4)).fixedSize()
                    }
                }
                Text(under).font(.caption).monospacedDigit().foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 6)
            if out {
                Button("Put back") { editRecipe(turn) { ings in if i < ings.count { ings[i]["removed"] = nil } } }
                    .font(.footnote.weight(.bold)).foregroundStyle(Theme.accent).buttonStyle(.plain).fixedSize()
            } else {
                Text(pos(g["grams"]).map { "\(Int($0.rounded())) g" } ?? str(g["amount"])).font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                Menu {
                    Button { chatScan = ChatSwapRef(turn: turn, index: i, name: str(g["name"]), grams: num(g["grams"]) ?? 0, portions: portions) } label: {
                        Label("Scan a barcode", systemImage: "barcode.viewfinder")
                    }
                    Button { chatSwap = ChatSwapRef(turn: turn, index: i, name: from.isEmpty ? str(g["name"]) : from, grams: num(g["grams"]) ?? 0, portions: portions) } label: {
                        Label("Swap for my own", systemImage: "arrow.left.arrow.right")
                    }
                    if g["was"] is JSON {
                        Button { editRecipe(turn) { ings in if i < ings.count, let was = ings[i]["was"] as? JSON { ings[i] = was } } } label: {
                            Label("Back to \(from.lowercased())", systemImage: "arrow.uturn.backward")
                        }
                    }
                    Button(role: .destructive) { editRecipe(turn) { ings in if i < ings.count { ings[i]["removed"] = true } } } label: { Label("Take it out", systemImage: "minus.circle") }
                } label: {
                    Image(systemName: "arrow.left.arrow.right").font(.caption.weight(.bold)).foregroundStyle(Theme.accent)
                        .frame(width: 28, height: 28).background(Theme.accent.opacity(0.14), in: Circle())
                        .frame(width: 36, height: 36).contentShape(Rectangle())
                }
                .accessibilityLabel("Change \(str(g["name"]))")
            }
        }
        .opacity(out ? 0.5 : 1)
    }

    /// A change to a recipe card's ingredients, kept with the chat like every other card change.
    private func editRecipe(_ turn: UUID, _ edit: (inout [JSON]) -> Void) {
        guard let t = turns.firstIndex(where: { $0.id == turn }), var res = turns[t].result, var rc = res["recipe"] as? JSON else { return }
        var ings = list(rc["ingredients"])
        edit(&ings)
        rc["ingredients"] = ings
        res["recipe"] = rc
        withAnimation(.snappy) { turns[t].result = res }
    }

    /// Your own food or scanned pack in place of a card's ingredient: same grams with its numbers per 100 g (a macro the
    /// label didn't give keeps the recipe's), or one of your portions per portion. The original is kept, for ↺.
    private func swapOnCard(_ ref: ChatSwapRef, _ item: PantryItem, scanned: Bool) {
        editRecipe(ref.turn) { ings in
            guard ref.index < ings.count else { return }
            let g0 = ings[ref.index]
            let original = (g0["was"] as? JSON) ?? g0
            var x: JSON = ["name": item.name, "swappedFrom": str(original["name"]), "was": original]
            if scanned { x["scanned"] = true }
            if item.byPortion, let k = item.portionKcal {
                x["kcal"] = k * ref.portions; x["protein_g"] = (item.portionP ?? 0) * ref.portions
                x["carbs_g"] = (item.portionC ?? 0) * ref.portions; x["fat_g"] = (item.portionF ?? 0) * ref.portions
                x["amount"] = "\(Fmt.int(ref.portions)) × \(item.portionLabel ?? "portion")"
            } else {
                let grams = pos(g0["grams"]) ?? 100
                x["grams"] = grams
                x["kcal"] = item.kcal100 * grams / 100
                x["protein_g"] = item.p100.map { $0 * grams / 100 } ?? g0["protein_g"]
                x["carbs_g"] = item.c100.map { $0 * grams / 100 } ?? g0["carbs_g"]
                x["fat_g"] = item.f100.map { $0 * grams / 100 } ?? g0["fat_g"]
            }
            ings[ref.index] = x
        }
    }

    /// The last recipe card in the chat, for the + menu's scan: swap a pack into it, or log it as before.
    private var lastRecipe: (turn: UUID, recipe: JSON)? {
        guard let t = turns.last(where: { !$0.me }), str(t.result?["kind"]) == "recipe", let rc = t.result?["recipe"] as? JSON else { return nil }
        return (t.id, rc)
    }

    /// The scanner's banner: the dish and the ingredient being swapped.
    private func scanBanner(_ ref: ChatSwapRef) -> (into: String, what: String) {
        let dish = turns.first { $0.id == ref.turn }.map { str(dict($0.result?["recipe"])["name"]) } ?? ""
        return (into: dish.isEmpty ? "the recipe" : dish, what: ref.grams > 0 ? "\(ref.name) · \(Fmt.int(ref.grams)) g" : ref.name)
    }

    /// The last recipe card's ingredients a scanned pack could take the place of (the first ten still in it).
    private var scanTargets: [ChatSwapRef] {
        guard let lr = lastRecipe else { return [] }
        let portions = max(1, num(lr.recipe["portions"]) ?? 1)
        return list(lr.recipe["ingredients"]).enumerated().compactMap { i, g -> ChatSwapRef? in
            g["removed"] as? Bool == true ? nil : ChatSwapRef(turn: lr.turn, index: i, name: str(g["name"]), grams: num(g["grams"]) ?? 0, portions: portions)
        }.prefix(10).map { $0 }
    }

    /// A message the phone answers itself, before any AI: a typed change to the recipe on screen ("no rice cakes"),
    /// or a request the recipe book can answer ("something Korean with chicken for dinner").
    private func bookAnswer(_ t: String) async -> Assistant.Turn? {
        let earlier = Array(turns.dropLast())   // without the message just sent
        if let last = earlier.last, !last.me, str(last.result?["kind"]) == "recipe", let rc = last.result?["recipe"] as? JSON,
           let d = RecipeEdit.apply(rc, t) {
            var r: JSON = ["kind": "recipe", "recipe": d.recipe, "reply": d.said]
            if let m = last.result?["meal"] { r["meal"] = m }
            return Assistant.Turn(me: false, text: d.said, result: r)
        }
        let book = RecipeBook.shared
        guard book.wantsRecipe(t) else { return nil }
        await book.ensure()
        // cooking (a recipe is the last answer): it's about that recipe, so the AI's, unless it names another book dish
        if let last = earlier.last, !last.me, str(last.result?["kind"]) == "recipe",
           !book.namesAnother(t, than: str(dict(last.result?["recipe"])["name"])) { return nil }
        let found = book.find(t, left: store.left)
        guard found.verdict != .ai, let best = found.top.first else { return nil }
        // (27 Dec) only when a standard recipe is what they mean: leftovers and their own recipes are the assistant's
        let mine: [String] = list(store.doc["meals"]).filter { $0["saved"] as? Bool == true }.prefix(30).map { str($0["name"]) }
        guard await Assistant.bookSuits(t, saved: mine) else { return nil }
        let made = book.card(best)
        let reply = book.reply(found, changes: made.changes)
        var r: JSON = ["kind": "recipe", "recipe": made.recipe, "reply": reply, "engine": "book"]
        if let m = Meals.named(in: t) { r["meal"] = m }
        return Assistant.Turn(me: false, text: reply, result: r)
    }

    private func lighterCard(_ l: JSON, turn: UUID, meal: String) -> some View {
        let k = num(l["kcal_per_serving"]) ?? 0
        return panel {
            Text(str(l["name"])).font(.headline)
            macros(k, num(l["protein_g"]) ?? 0, num(l["carbs_g"]) ?? 0, num(l["fat_g"]) ?? 0)
            ForEach((l["tips"] as? [String] ?? []), id: \.self) { t in Label(t, systemImage: "lightbulb.fill").font(.caption) }
            addButton("Add to \(meal.lowercased())", key: "lighter", turn: turn) {
                store.add(Assistant.basis(name: str(l["name"]), kcal: k, grams: nil, p: num(l["protein_g"]) ?? 0, c: num(l["carbs_g"]) ?? 0, f: num(l["fat_g"]) ?? 0), kcal: k, meal: meal)
            }
        }
    }

    /// A takeaway answer: the open combo with its lines (the dish, a shake, a dessert from home), one line saying where
    /// the numbers came from, and one button to add it; ✕ takes a line off (↺ puts it back), ⇄ swaps the dish for another
    /// from the menu, and when it's short of protein a shake from home is offered. The other combos are under it, a tap
    /// opening one instead.
    @ViewBuilder private func takeawayCard(_ ta: JSON, turn: UUID, meal: String) -> some View {
        let combos = list(ta["combos"]), at = min(openCombo[turn] ?? 0, max(0, combos.count - 1)), aim = num(ta["aim"]) ?? 0
        let place = str(ta["restaurant"]), key = "\(turn)-\(at)", edit = cardEdits[key] ?? CardEdit()
        if !combos.isEmpty {
            let c = Takeaway.edited(combos[at], off: edit.off, dish: edit.dish, tip: edit.tip, restaurant: place, kcal: num(ta["kcal"]) ?? 9999)
            panel {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        if !str(c["note"]).isEmpty { Text(str(c["note"]).uppercased()).font(.caption2.weight(.heavy)).foregroundStyle(Theme.accent) }
                        Text(str(c["title"])).font(.subheadline.weight(.bold))
                    }
                    Spacer()
                    comboTotal(c, aim: aim).font(.subheadline.weight(.bold))
                }
                // the rest of its macros, to track it (the PUBCHA chat's "give me the macros and cals to track")
                Text("\(Fmt.int(num(c["c"]) ?? 0)) g carbs · \(Fmt.int(num(c["f"]) ?? 0)) g fat").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                ForEach(list(c["lines"]).indices, id: \.self) { i in
                    let l = list(c["lines"])[i], off = l["off"] as? Bool == true
                    HStack(spacing: 11) {
                        FoodDot(name: str(l["name"]), size: 34)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(str(l["name"])).font(.subheadline.weight(.semibold)).strikethrough(off)
                            if !str(l["detail"]).isEmpty { Text(str(l["detail"])).font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer(minLength: 4)
                        (Text(Fmt.int(num(l["kcal"]) ?? 0)).bold().foregroundStyle(.primary) + Text(" · \(Int((num(l["p"]) ?? 0).rounded())) g"))
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        // the dish: swap it for another from the menu, closest in size first
                        if i == 0, !list(combos[at]["swaps"]).isEmpty {
                            Menu {
                                ForEach(list(combos[at]["swaps"]).indices, id: \.self) { j in
                                    let s = list(combos[at]["swaps"])[j]
                                    Button("\(str(s["name"]))  ·  \(Fmt.int(num(s["kcal"]) ?? 0)) kcal, \(Int((num(s["p"]) ?? 0).rounded())) g") {
                                        withAnimation(.snappy) { var e = edit; e.dish = s; e.off.remove(0); cardEdits[key] = e }
                                    }
                                }
                            } label: { lineButton("arrow.left.arrow.right") }
                            .accessibilityLabel("Swap \(str(l["name"]))")
                        }
                        Button {
                            withAnimation(.snappy) { var e = edit; if off { e.off.remove(i) } else { e.off.insert(i) }; cardEdits[key] = e }
                        } label: { lineButton(off ? "arrow.uturn.backward" : "xmark") }
                        .buttonStyle(.plain).accessibilityLabel(off ? "Put back \(str(l["name"]))" : "Take off \(str(l["name"]))")
                    }
                    .opacity(off ? 0.4 : 1)
                }
                // short of protein with nothing from home asked for: one shake offered, a tap puts it in
                if !edit.tip, let t = combos[at]["tip"] as? JSON {
                    Button { withAnimation(.snappy) { var e = edit; e.tip = true; cardEdits[key] = e } } label: {
                        HStack(spacing: 9) {
                            FoodDot(name: "Protein shake", size: 26)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(str(t["text"])).font(.caption.weight(.semibold)).multilineTextAlignment(.leading)
                                Text(str(t["more"])).font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                            Text("Add").font(.caption.weight(.bold)).foregroundStyle(Theme.accent)
                        }
                        .padding(9).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.accent.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                    }
                    .buttonStyle(.plain)
                }
                if (num(c["over"]) ?? 0) > 10 {
                    Text("\(Fmt.int(num(c["over"]) ?? 0)) kcal over what's left today").font(.caption).foregroundStyle(Theme.warn)
                }
                // where the numbers came from, said once; amber when the dish's kJ wasn't found
                if !str(c["source"]).isEmpty {
                    Text(str(c["source"])).font(.caption).foregroundStyle(c["warn"] as? Bool == true ? Theme.warn : .secondary)
                }
                let count = Int(num(c["count"]) ?? 0), all = count == list(c["lines"]).count
                addButton(all ? "Add all to \(meal.lowercased())" : "Add \(count) to \(meal.lowercased())", key: "ta\(at)", turn: turn) {
                    let foods = list(c["lines"]).filter { $0["off"] as? Bool != true }.flatMap { list($0["add"]) }.map { a -> JSON in
                        let g = pos(a["grams"])
                        var b = Assistant.basis(name: str(a["name"]), kcal: num(a["kcal"]) ?? 0, grams: g, unit: str(a["unit"]).isEmpty ? "g" : str(a["unit"]),
                                                p: num(a["p"]) ?? 0, c: num(a["c"]) ?? 0, f: num(a["f"]) ?? 0)
                        b["kcal"] = num(a["kcal"]) ?? 0
                        if let g { b["grams"] = g }
                        return b
                    }
                    store.addAll(foods, meal: meal, label: "Added \(str(c["title"]))")
                }
            }
            ForEach(combos.indices.filter { $0 != at }, id: \.self) { i in
                let o = combos[i]
                Button { withAnimation(.snappy) { openCombo[turn] = i } } label: {
                    HStack(spacing: 10) {
                        // its foods' icons, overlapping a little, then its name
                        HStack(spacing: -6) { ForEach(list(o["lines"]).indices, id: \.self) { j in FoodDot(name: str(list(o["lines"])[j]["name"]), size: 22) } }
                        Text(str(o["title"])).font(.subheadline.weight(.bold)).multilineTextAlignment(.leading)
                        Spacer()
                        comboTotal(o, aim: aim).font(.caption.weight(.bold))
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityHint("Shows this one")
            }
            orderingTips((ta["tips"] as? [String]) ?? [])
        }
    }

    /// A few tips for ordering at that place (its lightest flavour, what to skip, a deal), from the menu lookup.
    @ViewBuilder private func orderingTips(_ advice: [String]) -> some View {
        if !advice.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("ORDERING TIPS").font(.caption2.weight(.heavy)).foregroundStyle(.secondary)
                ForEach(advice.indices, id: \.self) { i in
                    Text("• " + advice[i]).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 6).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Foods typed with their numbers ("protein shake 250 cal 40p"), read on the phone: shown with Add, so nothing goes
    /// on Today until they choose to. A tap on a food (or Change, for one) opens How much for it instead.
    @ViewBuilder private func quickCard(_ foods: [JSON], turn: UUID, meal: String) -> some View {
        let lines = foods.map { QuickLog.Line(name: str($0["name"]), kcal: num($0["kcal"]) ?? 0, p: num($0["p"]), c: num($0["c"]), f: num($0["f"])) }
        panel {
            ForEach(lines.indices, id: \.self) { i in
                let l = lines[i]
                Button { amount = EditTarget(basis: QuickLog.basis(l), kcal: l.kcal, editId: nil, meal: meal) } label: {
                    HStack(spacing: 11) {
                        FoodDot(name: l.name, size: 34)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(l.name).font(.subheadline.weight(.semibold))
                            Text(([ "\(Fmt.int(l.kcal)) kcal"] + [l.p.map { "\(Fmt.int($0)) g protein" }, l.c.map { "\(Fmt.int($0)) g carbs" }, l.f.map { "\(Fmt.int($0)) g fat" }].compactMap { $0 }).joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityHint("Change the amount")
            }
            HStack(spacing: 8) {
                addButton(lines.count == 1 ? "Add to \(meal.lowercased())" : lines.count == 2 ? "Add both to \(meal.lowercased())" : "Add all to \(meal.lowercased())", key: "quick", turn: turn) {
                    let ids = lines.map { store.add(QuickLog.basis($0), kcal: $0.kcal, meal: meal) }
                    if ids.count > 1 { store.undo = Store.Undo(ids: ids, label: "Added \(ids.count) foods", at: Date()) }
                }
                if lines.count == 1, let l = lines.first {
                    Button("Change") { amount = EditTarget(basis: QuickLog.basis(l), kcal: l.kcal, editId: nil, meal: meal) }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small)
                }
            }
        }
    }

    /// Places found on the web: each with the dish that suits what's left, its numbers, and whether they're the place's
    /// own kJ or estimated. A tap plans that place like naming it (its name is sent).
    @ViewBuilder private func placesCard(_ pl: JSON) -> some View {
        let aim = num(pl["protein"]) ?? 0
        ForEach(list(pl["places"]).indices, id: \.self) { i in
            let p = list(pl["places"])[i], pr = num(p["protein_g"]) ?? 0, estimated = str(p["published"]) == "none"
            // Never drawn as switched off. They were while an answer was on its way, and stayed grey after it had
            // come until the chat was touched; a tap while it's still working is simply passed over.
            Button { if !busy { text = str(p["name"]); send() } } label: {
                HStack(spacing: 11) {
                    FoodDot(name: str(p["dish"]), size: 38)
                    VStack(alignment: .leading, spacing: 2) {
                        if p["pick"] as? Bool == true { Text("MY PICK").font(.caption2.weight(.heavy)).foregroundStyle(Theme.accent) }
                        Text(str(p["name"])).font(.subheadline.weight(.bold)).multilineTextAlignment(.leading)
                        Text(str(p["dish"])).font(.caption.weight(.medium)).multilineTextAlignment(.leading)
                        Text(str(p["foot"]).isEmpty ? [str(p["area"]), str(p["cuisine"])].filter { !$0.isEmpty }.joined(separator: " · ") : str(p["foot"])).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 2) {
                        (Text("\(Fmt.int(num(p["kcal"]) ?? 0)) · ") + Text("\(Int(pr.rounded())) g").foregroundStyle(pr >= aim - 0.5 ? Theme.walk : Theme.warn))
                            .font(.caption.weight(.bold)).monospacedDigit()
                        Text(estimated ? "estimated" : str(p["published"]) == "full" ? "their numbers" : "their kJ")
                            .font(.caption2).foregroundStyle(estimated ? Theme.warn : .secondary)
                    }
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.accent, lineWidth: p["pick"] as? Bool == true ? 2 : 0))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Plan \(str(p["name"]))")
        }
    }

    /// What a menu has of a kind of dish: a row each, its price when it was read where they'd order. A tap puts it on the order.
    @ViewBuilder private func optionsCard(_ op: JSON) -> some View {
        let rows: [JSON] = list(op["items"])
        ForEach(rows.indices, id: \.self) { (i: Int) in optionRow(rows[i]) }
        if op["guessed"] as? Bool == true {
            Text("Estimated from typical serves.").font(.caption).foregroundStyle(Theme.warn).padding(.horizontal, 6)
        }
    }

    private func optionRow(_ o: JSON) -> some View {
        let over: Double = num(o["over"]) ?? 0
        let foot: String = [str(o["price"]), over > 10 ? "\(Fmt.int(over)) kcal over" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
        return Button { if !busy { text = str(o["name"]); send() } } label: {
            HStack(spacing: 11) {
                FoodDot(name: str(o["name"]), size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(str(o["name"])).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                    if !foot.isEmpty { Text(foot).font(.caption2).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 4)
                (Text("\(Fmt.int(num(o["kcal"]) ?? 0)) · ") + Text("\(Int(num(o["p"]) ?? 0)) g").foregroundStyle(Theme.walk))
                    .font(.caption.weight(.bold)).monospacedDigit()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("Order \(str(o["name"]))")
    }

    /// What's been changed on a takeaway card: lines taken off, the dish swapped, the offered shake put in.
    struct CardEdit { var off: Set<Int> = []; var dish: JSON?; var tip = false }

    /// The small round ✕, ↺ and ⇄ on a takeaway card's lines.
    private func lineButton(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary)
            .frame(width: 26, height: 26).background(Color(.tertiarySystemFill), in: Circle())
    }

    /// "851 kcal · 66 g", the protein green when it reaches the aim.
    private func comboTotal(_ c: JSON, aim: Double) -> Text {
        let p = num(c["p"]) ?? 0
        // a guessed dish: the range, as the PUBCHA chat gave it (design/takeaway-combos-mockup.html)
        if let lo = num(c["kcalLo"]), let hi = num(c["kcalHi"]), let pl = num(c["pLo"]), let ph = num(c["pHi"]) {
            return Text("\(Fmt.int(lo))–\(Fmt.int(hi)) kcal · ") + Text("\(Int(pl))–\(Int(ph)) g").foregroundStyle(p >= aim - 0.5 ? Theme.walk : Theme.warn)
        }
        return Text("\(Fmt.int(num(c["kcal"]) ?? 0)) kcal · ") + Text("\(Int(p.rounded())) g").foregroundStyle(p >= aim - 0.5 ? Theme.walk : Theme.warn)
    }

    // MARK: composer

    /// The grey words in the empty box. With photos waiting it asks for the menu or a few words (19 Dec): what they tell it
    /// is the biggest help a photo estimate gets (ingredients said with the photo took calorie error from 30% to 14% in a
    /// 195-dish test), and testers won't know to.
    private var boxHint: String {
        if !packs.isEmpty { return "How much, and what with?" }
        return pending.isEmpty ? "Ask, or say what you ate" : "What is it? Add the menu or a few words"
    }

    /// One rounded box, like the Claude app's: waiting photos on top, the words under them (growing to 5 lines, then
    /// scrolling inside), and a row of buttons along the bottom: ＋ for a photo, the microphone, send.
    private var composer: some View {
        let empty = text.trimmingCharacters(in: .whitespaces).isEmpty && pending.isEmpty && packs.isEmpty
        // a short screen (Display Zoom's larger view, an SE): with a photo, the scale row and five lines of words the
        // box was taller than the room over the keyboard, and its foot, send with it, sat under the keys (21 Dec, the
        // owner: "can't send messages"). There, while the words are being typed, the scale row steps aside (it's back
        // when the keyboard goes) and the words grow to three lines
        let short: Bool = UIScreen.main.bounds.height < 740
        let tight: Bool = short && typing
        return VStack(alignment: .leading, spacing: 10) {
            if !packs.isEmpty { packsWaiting }
            if !pending.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        // each photo by itself, removed by itself: a quick double tap can't take the wrong one or run past the end;
                        // a tap on the photo opens it full screen before it's sent
                        ForEach(Array(pending.enumerated()), id: \.element) { i, img in
                            Button { viewing = Photos(images: pending, start: i) } label: {
                                Image(uiImage: img).resizable().scaledToFill().frame(width: 58, height: 58).clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain).accessibilityLabel("Photo \(i + 1), full screen")
                            .overlay(alignment: .topTrailing) {
                                Button { pending.removeAll { $0 === img } } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.white, .black) }
                                    .offset(x: 5, y: -5).accessibilityLabel("Remove photo \(i + 1)")
                            }
                        }
                    }
                    .padding(.top, 6).padding(.horizontal, 6)
                }
                .frame(height: 70)   // a set height: a sideways scroller takes whatever height it's offered
                // what their kitchen scale said, if they weighed it: the AI shares out a real total instead of guessing
                // every part. Optional; empty changes nothing
                if !tight {
                HStack(spacing: 10) {
                    Image(systemName: "scalemass.fill").foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Weighed it?").font(.subheadline.weight(.semibold))
                        Text("The food only: zero the scale with the plate on first").font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 6)
                    HStack(spacing: 2) {
                        TextField("", text: $plateGrams).keyboardType(.numberPad).multilineTextAlignment(.trailing).accessibilityIdentifier("plateGrams")
                        Text("g").foregroundStyle(.secondary)
                    }
                    .font(.subheadline.weight(.bold)).monospacedDigit()
                    .padding(.horizontal, 12).frame(width: 96, height: 36)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .padding(.horizontal, 8)
                }
            }
            // return is a new line, shown as the plain return key: it said "send" but only went down a line
            TextField(boxHint, text: $text, axis: .vertical).lineLimit(1...(short ? 3 : 5)).focused($typing)
                .accessibilityIdentifier("chatBox")
                .padding(.horizontal, 8).padding(.top, 4)
            HStack(spacing: 8) {
                // our own choices over the box, not a Menu (16 Dec, the owner: "the way you hit the button and the pop up
                // feels odd"): iOS 26 melted the ＋ into a blob that smeared and covered the words being typed, and it came
                // back low and drifted up. The ＋ stays where it is and turns into a ✕
                Button { showChoices(!adding) } label: {
                    Image(systemName: "plus").font(.system(size: 17, weight: .semibold)).foregroundStyle(.primary)
                        .rotationEffect(.degrees(adding ? 45 : 0))
                        .frame(width: 40, height: 40).background(Color.white.opacity(adding ? 0.18 : 0.1), in: Circle())
                }
                .buttonStyle(PressDown())
                .sensoryFeedback(.impact(weight: .light), trigger: adding) { _, now in now }
                .accessibilityLabel(adding ? "Close the choices" : "Add a photo or scan a barcode")
                if speech.listening {
                    SpeechBars(level: speech.level).frame(maxWidth: .infinity)
                    Button { speech.stop() } label: {
                        RoundedRectangle(cornerRadius: 3).fill(.white).frame(width: 13, height: 13).frame(width: 40, height: 40).background(Color.red, in: Circle())
                    }
                    .accessibilityLabel("Stop listening")
                } else {
                    Spacer()
                    Button { listen() } label: { roundButton("mic") }.accessibilityLabel("Speak")
                    Button { send() } label: {
                        Image(systemName: "arrow.up").font(.system(size: 18, weight: .bold)).frame(width: 40, height: 40)
                            .foregroundStyle(empty ? Theme.onAccent.opacity(0.45) : Theme.onAccent)
                            .background(Theme.accent.opacity(empty ? 0.4 : 1), in: Circle())
                    }
                    .disabled(busy || empty).accessibilityLabel("Send")
                }
            }
        }
        .padding(10)
        // its full height always (the photos and up to 5 lines): with a photo in, the chat above won the space and
        // the words were squashed to two lines under the photo
        .fixedSize(horizontal: false, vertical: true)
        // the whole box takes the tap (not just the line of text), so the keyboard comes up first time; behind the field,
        // so its own cursor and Paste menu still work
        .background { Color.clear.contentShape(Rectangle()).onTapGesture { typing = true } }
        .composerGlass(RoundedRectangle(cornerRadius: 26, style: .continuous))
        // (31 Dec) from the ＋ itself: over the box's top it went up under the title bar when the box was tall (a photo,
        // five lines and the keyboard), where its rows couldn't be pressed
        // (31 Dec, later) over the box only when there's no room above it: there they covered the words being typed, and
        // the text's selection handles showed through them
        .onGeometryChange(for: CGFloat.self) { (g: GeometryProxy) -> CGFloat in g.frame(in: .global).minY } action: { (y: CGFloat) in boxTop = y }
        // (one overlay, the guide on the menu itself: inside an `if` the guide was lost and the menu hung down over the box)
        .overlay(alignment: boxTop > 290 ? .topLeading : .bottomLeading) {
            addMenu.padding(.leading, boxTop > 290 ? 0 : 10).padding(.bottom, boxTop > 290 ? 0 : 50)
                .alignmentGuide(.top) { d in d[.bottom] }
        }
        .overlay(alignment: .top) {
            if let p = speech.problem { Text(p).font(.caption).foregroundStyle(Theme.warn).padding(8).offset(y: -34) }
        }
        .padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 8)
        .composerBar()
        .onChange(of: typing) { _, t in if t { showChoices(false) } }
        .onDisappear { speech.cancel() }
    }

    private func showChoices(_ on: Bool) {
        guard on != adding else { return }
        withAnimation(stillMotion ? .easeOut(duration: 0.12) : .snappy(duration: 0.22)) { adding = on }
    }

    /// A tap anywhere on the chat closes what the ＋ offers; the keyboard stays as it was.
    @ViewBuilder private var addChoices: some View {
        if adding { Color.clear.contentShape(Rectangle()).onTapGesture { showChoices(false) }.accessibilityHidden(true) }
    }

    /// What the ＋ offers: its foot 8 points above the box's top edge, or, when a tall box leaves no room there (31 Dec: it
    /// went up under the title bar), 8 points above the ＋, over the box. It grows from the ＋'s corner.
    private var addMenu: some View {
        ZStack(alignment: .bottomLeading) {
            if adding {
                VStack(alignment: .leading, spacing: 0) {
                    choice("Take a photo", "camera", off: pending.count >= Assistant.maxPhotos) { openPhotos(camera: true) }
                    choice(pending.count >= Assistant.maxPhotos ? "\(Assistant.maxPhotos) photos is the most" : "Choose photos", "photo.on.rectangle", off: pending.count >= Assistant.maxPhotos) { openPhotos(camera: false) }
                    choice("Scan a barcode", "barcode.viewfinder") { if lastRecipe != nil { scanChoice = true } else { scanning = true } }
                }
                // as wide as its longest row (31 Dec: at a fixed 236 points a third of it was empty on the right)
                .padding(.vertical, 6).fixedSize(horizontal: true, vertical: false)
                .choicesGlass(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .padding(.bottom, 8)
                .transition(choicesIn)
            }
        }
    }

    private var choicesIn: AnyTransition {
        if stillMotion { return AnyTransition.opacity }
        return AnyTransition.scale(scale: 0.9, anchor: .bottomLeading).combined(with: AnyTransition.opacity)
    }

    private func choice(_ title: String, _ symbol: String, off: Bool = false, _ go: @escaping () -> Void) -> some View {
        Button { showChoices(false); go() } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 18, weight: .medium)).foregroundStyle(Theme.accent).frame(width: 26)
                Text(title).font(.body).foregroundStyle(.primary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16).frame(height: 48).contentShape(Rectangle())
        }
        .buttonStyle(RowPress()).disabled(off).opacity(off ? 0.45 : 1)
    }

    /// The ＋ under a finger: a touch smaller at once, so it's felt before anything opens.
    private struct PressDown: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.scaleEffect(configuration.isPressed ? 0.9 : 1).animation(.snappy(duration: 0.15), value: configuration.isPressed)
        }
    }
    private struct RowPress: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.background(Color.primary.opacity(configuration.isPressed ? 0.1 : 0))
        }
    }

    // MARK: scanned packs

    /// The packs waiting over the words: one the width of the box, more side by side.
    @ViewBuilder private var packsWaiting: some View {
        if packs.count == 1 { packRow(packs[0]) { removePack(0) } }
        else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { ForEach(packs.indices, id: \.self) { i in packRow(packs[i]) { removePack(i) }.frame(width: 250) } }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Scanned: over the box, and straight back to their words.
    private func packFound(_ food: JSON) {
        scanning = false
        let known: Bool = packs.contains { (b: JSON) -> Bool in ChatScan.name(b) == ChatScan.name(food) && ChatScan.line(b) == ChatScan.line(food) }
        if !known { withAnimation(.snappy) { packs.append(food) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { typing = true }
    }

    private func removePack(_ i: Int) {
        guard packs.indices.contains(i) else { return }   // a quick double tap
        withAnimation(.snappy) { _ = packs.remove(at: i) }
    }

    /// A scanned pack: its name and the numbers on it, with ✕ while it's waiting.
    private func packRow(_ b: JSON, remove: (() -> Void)? = nil) -> some View {
        let warning: String? = remove == nil ? nil : Sanity.barcodeWarning(b)
        return HStack(spacing: 10) {
            FoodDot(name: ChatScan.name(b), size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(ChatScan.name(b)).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(ChatScan.line(b)).font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                if warning != nil {
                    Text("Check the pack: these numbers don't add up").font(.caption2).foregroundStyle(Theme.warn).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            if let remove {
                Button(action: remove) {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.secondary).frame(width: 32, height: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Remove \(ChatScan.name(b))")
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    /// For the UI test and its screenshot only.
    private static let samplePack: JSON = ["source": "barcode", "name": "Greek Yogurt Plain", "brand": "Chobani", "unit": "g", "kcalPer100": 56,
                                           "p100": 10, "c100": 3.9, "f100": 0.2, "servingSize": 170]

    /// The camera or the photo library, once the keyboard's down: opened while it was still sliding away, the first
    /// tap or two did nothing.
    private func openPhotos(camera cam: Bool) {
        let wasTyping = typing
        typing = false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + (wasTyping ? 0.35 : 0.05)) { if cam { camera = true } else { library = true } }
    }

    private func roundButton(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(.primary)
            .frame(width: 40, height: 40).background(Color.white.opacity(0.1), in: Circle())
    }

    /// Speaking: what's said goes after what's already typed, and keeps updating until they stop.
    private func listen() {
        let before = text.trimmingCharacters(in: .whitespaces)
        Task { await speech.start { words in text = before.isEmpty ? words : before + " " + words } }
    }

    /// A photo at most 2048 pixels on its longest side (still enough to read a label), made off the main thread.
    static func shrunk(_ img: UIImage) async -> UIImage {
        await Task.detached(priority: .userInitiated) {
            let side = max(img.size.width, img.size.height)
            guard side > 2048 else { return img }
            let f = 2048 / side, size = CGSize(width: img.size.width * f, height: img.size.height * f)
            let fmt = UIGraphicsImageRendererFormat.default(); fmt.scale = 1
            return UIGraphicsImageRenderer(size: size, format: fmt).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
        }.value
    }

    /// The quick notes under a waiting photo; a tap adds the words to the box, another takes them out.
    static let notes = ["Homemade", "Shared", "Had half", "No sauce"]
    private func hasNote(_ n: String) -> Bool { text.range(of: n, options: .caseInsensitive) != nil }
    private func toggleNote(_ n: String) {
        if let r = text.range(of: n, options: .caseInsensitive) {
            text.removeSubrange(r)
            text = text.replacingOccurrences(of: ", ,", with: ",").trimmingCharacters(in: CharacterSet(charactersIn: ", ").union(.whitespaces))
        } else {
            let t = text.trimmingCharacters(in: .whitespaces)
            text = t.isEmpty ? n : "\(t), \(n.lowercased())"
        }
    }

    private func load(_ items: [PhotosPickerItem]) async {
        for i in items where pending.count < Assistant.maxPhotos { if let d = try? await i.loadTransferable(type: Data.self), let img = UIImage(data: d) { pending.append(await Self.shrunk(img)) } }
        picked = []
    }

    private func send() {
        speech.cancel()   // (what's in the box is what's sent: no words after it)
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, !t.isEmpty || !pending.isEmpty || !packs.isEmpty else { return }
        showChoices(false)
        // packs on their own, nothing said: a serving of each, from their labels, worked out here
        if t.isEmpty, pending.isEmpty, let r = ChatScan.card(packs) {
            turns.append(Assistant.Turn(me: true, text: packs.count == 1 ? "A serving of this" : "A serving of each", scans: packs))
            withAnimation(.snappy) { turns.append(Assistant.Turn(me: false, text: str(r["reply"]), result: r)) }
            packs = []; problem = nil
            live.keep(store); keptKey = cardsKey
            return
        }
        // foods with their numbers typed in: read here, no waiting for the AI, and shown with Add (nothing goes on Today
        // until they tap it). Not in the middle of a conversation: after asking about 918 g of chicken, "Want around
        // 60g protein from it" means a portion of that chicken, so it goes to the AI with the chat. After one of these
        // cards it still reads the next one, so several can be typed in a row
        let talking = turns.last.map { !$0.me && $0.result != nil && str($0.result?["kind"]) != "quick" } ?? false
        if pending.isEmpty, packs.isEmpty, !talking, let lines = QuickLog.instant(t) {
            turns.append(Assistant.Turn(me: true, text: t))
            let foods: [JSON] = lines.map { ["name": $0.name, "kcal": $0.kcal, "p": $0.p ?? NSNull(), "c": $0.c ?? NSNull(), "f": $0.f ?? NSNull()] }
            let reply = lines.count == 1 ? "Here's what I read. Add it, or tell me if it's not right." : "Here's what I read. Add them, or tell me if they're not right."
            withAnimation(.snappy) { turns.append(Assistant.Turn(me: false, text: reply, result: ["kind": "quick", "meal": meal, "foods": foods])) }
            text = ""; problem = nil
            live.keep(store); keptKey = cardsKey
            return
        }
        let photos = pending.count, scanned = packs.count
        // the scale's weight goes with the words, so the AI and every follow-up see it
        let plate = Fmt.typed(plateGrams).flatMap { photos > 0 && $0 >= 10 ? " · weighed \(Int($0.rounded())) g in total" : nil } ?? ""
        turns.append(Assistant.Turn(me: true, text: (t.isEmpty ? (photos == 0 ? "A serving of this" : "What's this?") : t) + plate, images: pending, scans: packs))
        text = ""; pending = []; packs = []; plateGrams = ""; problem = nil; busy = true
        // what it's doing, ticked off as it goes. The careful model's own work is one request, so its two steps are paced
        // by time (sizing first, then the parts); reading, spotting and the checks are real
        stepsDone = [photos == 0 && scanned > 0 ? "Read your message and \(scanned) pack\(scanned == 1 ? "" : "s")" : photos > 0 ? "Read your message and \(photos) photo\(photos == 1 ? "" : "s")" : "Read your message"]
        stepNow = photos > 0 ? "Looking at what's in the photos…" : "Working it out…"
        let store = self.store, live = self.live
        Task {
            defer { live.busy = false; live.used = Date() }
            do {
                // the phone first (2 Dec): a typed change to the recipe on screen, or a recipe the book has. No AI, no wait
                if photos == 0, scanned == 0, let local = await bookAnswer(t) {
                    withAnimation(.snappy) { turns.append(local) }
                    busy = false
                    live.keep(store); keptKey = cardsKey
                    return
                }
                // the answer shows as soon as it's back; an estimate's parts are checked against the food database after
                let r = try await Assistant.ask(live.turns, store: store, ground: false) { seen in
                    stepsDone.append("Spotted \(seen.foods.prefix(4).joined(separator: ", "))\(seen.shop.isEmpty ? "" : " from \(seen.shop)")")
                    stepNow = "Sizing each food against what's around it…"
                    Task {
                        try? await Task.sleep(for: .seconds(6))
                        if busy, stepNow.hasPrefix("Sizing") { stepsDone.append("Sized each food"); stepNow = "Working out each part…" }
                    }
                } step: { did, now in stepsDone.append(did); stepNow = now }
                let turn = Assistant.Turn(me: false, text: str(r["reply"]), result: r)
                withAnimation(.snappy) { turns.append(turn) }
                busy = false   // the answer's in; the checks after it show on the card, not as "working"
                if str(r["kind"]) == "estimate", r["scaled"] == nil, let e = r["estimate"] as? JSON {
                    // what a follow-up didn't change keeps the numbers the last card had
                    let last: Assistant.Turn? = turns.last { (t: Assistant.Turn) -> Bool in !t.me && t.id != turn.id && t.result?["estimate"] != nil }
                    let before: JSON? = Assistant.roughCard(last?.result) ? nil : last?.result?["estimate"] as? JSON
                    // and a food already worked out in this chat, under another name or amount, keeps those numbers too
                    let others: [Assistant.Turn] = turns.filter { (t: Assistant.Turn) -> Bool in !t.me && t.id != turn.id && !Assistant.roughCard(t.result) }
                    let cards: [JSON] = others.compactMap { (t: Assistant.Turn) -> JSON? in t.result?["estimate"] as? JSON }
                    let checkedAsSaid = await Assistant.checkedCard(e, before: before, earlier: cards)
                    // "how much rice for 300 kcal?": the amount that gives those calories by the checked numbers (230 g),
                    // not the AI's guess at it (300 g, which the tables then made 390 kcal)
                    var fitted: JSON? = nil
                    if let target = Assistant.calorieTarget(t), let was = pos(checkedAsSaid["portion_g"]) {
                        let f = dict(Assistant.fitToCalories(["kind": "estimate", "estimate": checkedAsSaid, "reply": ""], target: target)["estimate"])
                        if let g = pos(f["portion_g"]), abs(g - was) >= 1 {
                            fitted = f
                            fitted?["shopNote"] = "\(Fmt.int(g)) g is what gives \(Fmt.int(target)) kcal by the food tables"
                        }
                    }
                    let checked: JSON = fitted ?? checkedAsSaid
                    // the parts no food table had (the sparkle): kept, so the tables can be filled where they're used
                    let gaps = CheatDays.list(checked["parts"]).filter { str($0["src"]) == "ai" }.map { str($0["name"]) }
                    if !gaps.isEmpty { store.perform(["type": "gaps", "names": gaps, "at": ISO.now()]) }
                    if let i = turns.firstIndex(where: { $0.id == turn.id }), var res = turns[i].result {
                        var checked = checked
                        checked["pctBase"] = checked["portion_g"]   // a new card is 100%, whatever an earlier one was
                        res["estimate"] = checked
                        withAnimation { turns[i].result = res }
                    }
                    // then the shop's own published numbers, if it has any: only over a card nobody has changed yet
                    let shop = await Assistant.fromShop(checked)
                    if let i = turns.firstIndex(where: { $0.id == turn.id }), var res = turns[i].result {
                        let untouched = dict(res["estimate"])["aiPortion"] == nil && !done[turn.id, default: ""].contains("est")
                        if let shop, untouched {
                            var card = Assistant.carried(checked, shop, "the shop's own numbers")
                            card["pctBase"] = card["portion_g"]   // the shop's card is 100%, not 144% of the one it replaced
                            res["estimate"] = card
                        }
                        res["trail"] = Assistant.trail(dict(res["estimate"]), shopFound: shop != nil && untouched)
                        withAnimation { turns[i].result = res }
                    }
                }
                live.keep(store); keptKey = cardsKey
            } catch { problem = error.localizedDescription }
        }
    }
}

/// Past chats: open one to carry on, swipe to delete.
struct ChatsList: View {
    var open: (JSON) -> Void
    @Environment(\.dismiss) private var dismiss
    private var store: Store { Store.shared }

    var body: some View {
        NavigationStack {
            List {
                let chats = list(store.doc["chats"])
                if chats.isEmpty { Text("No chats yet.").foregroundStyle(.secondary) }
                ForEach(keyed(chats)) { entry in
                    let c = entry.item
                    Button { open(c) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(str(c["title"])).font(.subheadline.weight(.semibold)).lineLimit(2)
                            Text(ISO.date(str(c["when"]))?.formatted(date: .abbreviated, time: .shortened) ?? "").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .swipeActions { Button(role: .destructive) { store.perform(["type": "deleteChat", "id": str(c["id"]), "at": nowMs()]) } label: { Label("Delete", systemImage: "trash") } }
                }
            }
            .navigationTitle("Past chats")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }
}

private struct Photos: Identifiable { let id = UUID(); let images: [UIImage]; let start: Int }

/// One ingredient of one recipe card, for its ⇄.
struct ChatSwapRef: Identifiable { let id = UUID(); let turn: UUID; let index: Int; let name: String; let grams: Double; let portions: Double }

/// One part of one turn's estimate, for Change.
private struct PartRef: Identifiable { let id = UUID(); let turn: UUID; let index: Int; let part: JSON }

/// Change: the entry a part was counted as, and the closest others of its kind, per 100 g.
private struct MatchPicker: View {
    let ref: PartRef
    let pick: (FoodTable.Food) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let options = FoodTable.current.alternatives(str(ref.part["name"]), tags: Assistant.tags(ref.part), matched: str(ref.part["match"]))
        NavigationStack {
            List {
                Section {
                    ForEach(options, id: \.name) { f in
                        Button { pick(f) } label: {
                            HStack {
                                if f.name == str(ref.part["match"]) { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                                Text(f.name).foregroundStyle(.primary).multilineTextAlignment(.leading)
                                Spacer()
                                Text("\(Fmt.int(f.kcal)) kcal").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: { Text("\(str(ref.part["name"])) · \(Fmt.int(num(ref.part["grams"]) ?? 0)) g") }
                  footer: { Text("Per 100 g, from the food table for \(Plan.country). Picking one redoes this part's numbers.") }
            }
            .navigationTitle("Which is it closest to?").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

/// − | value | + in one 40 pt control, the same as the Add button beside it: the plate's percentage, or a part's grams.
struct SizeStepper<V: View>: View {
    let less: () -> Void
    let more: () -> Void
    @ViewBuilder let value: V
    var body: some View {
        HStack(spacing: 0) {
            step("minus", "Smaller", less)
            Divider().frame(height: 18)
            value.font(.subheadline.weight(.bold)).monospacedDigit().padding(.horizontal, 10).frame(minWidth: 56)
            Divider().frame(height: 18)
            step("plus", "Bigger", more)
        }
        .frame(height: AssistantView.control)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
    private func step(_ icon: String, _ name: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: icon).font(.subheadline.weight(.semibold)).frame(width: 40, height: AssistantView.control).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(.primary).accessibilityLabel(name)
    }
}

extension SizeStepper where V == Text {
    init(value: String, less: @escaping () -> Void, more: @escaping () -> Void) {
        self.init(less: less, more: more) { Text(value) }
    }
}

/// The number in the middle of a − | + control, to type over (a part's grams, the plate's percentage): it looks like a
/// box so it reads as typeable, and saves when the keyboard goes (a tap on the chat).
struct NumberBox: View {
    let value: Double
    let unit: String
    let save: (Double) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 1) {
            TextField("–", text: $text).keyboardType(.numberPad).focused($focused).multilineTextAlignment(.trailing).fixedSize()
            Text(unit).foregroundStyle(.secondary)
        }
        .font(.subheadline.weight(.bold)).monospacedDigit()
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Color.white.opacity(focused ? 0.16 : 0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay { if focused { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.accent, lineWidth: 1.5) } }
        .contentShape(Rectangle()).onTapGesture { focused = true }
        .onAppear { text = Fmt.int(value) }
        .onChange(of: value) { _, v in if !focused { text = Fmt.int(v) } }
        .onChange(of: focused) { _, on in if !on, let v = Fmt.typed(text), v > 0 { save(v) } else if !on { text = Fmt.int(value) } }
    }
}

/// An amount to type, empty until it is: saved when the keyboard goes (the "Know how much?" box).
private struct AmountField: View {
    let unit: String
    let save: (Double) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 2) {
            TextField("", text: $text).keyboardType(.numberPad).focused($focused).multilineTextAlignment(.trailing)
            Text(unit).foregroundStyle(.secondary)
        }
        .font(.subheadline.weight(.bold)).monospacedDigit()
        .padding(.horizontal, 12).frame(width: 104, height: AssistantView.control)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay { if focused { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.accent, lineWidth: 1.5) } }
        .contentShape(Rectangle()).onTapGesture { focused = true }
        .onChange(of: focused) { _, on in if !on, let v = Fmt.typed(text), v > 0 { save(v) } }
    }
}

/// A chat photo tapped: full screen on black, swipe between them, pinch or double-tap to zoom, swipe down or ✕ to close.
private struct PhotoViewer: View {
    let photos: Photos
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0
    @State private var zoomed = false   // the photo showing is bigger than the screen (told when a pinch ends, not during)
    @State private var drop: CGFloat = 0

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.opacity(1 - min(abs(drop) / 400, 0.6)).ignoresSafeArea()
            TabView(selection: $page) {
                ForEach(photos.images.indices, id: \.self) { i in
                    ZoomablePhoto(image: photos.images[i], showing: i == page, zoomed: $zoomed).tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: photos.images.count > 1 ? .automatic : .never))
            .offset(y: drop)
            // swipe down to close, only when not zoomed in
            .simultaneousGesture(DragGesture().onChanged { v in if !zoomed, abs(v.translation.height) > abs(v.translation.width) { drop = v.translation.height } }
                .onEnded { _ in if drop > 120 { dismiss() } else { withAnimation(.spring) { drop = 0 } } })
            .onChange(of: page) { _, _ in zoomed = false }
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.headline).foregroundStyle(.white).frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .padding(.horizontal, 16).padding(.top, 8)
            .accessibilityLabel("Close photo")
        }
        .onAppear { page = photos.start }
        .statusBarHidden()
    }
}

/// One photo in the viewer, zoomed by the system's own scroll view: the pinch follows the fingers on the display's
/// own clock, with nothing of the app's redrawn as they move (as a SwiftUI gesture changing a scale it was never quite
/// smooth), and a zoomed photo can be dragged about to see the rest of it.
private struct ZoomablePhoto: UIViewRepresentable {
    let image: UIImage
    var showing: Bool
    @Binding var zoomed: Bool

    final class Scroll: UIScrollView {
        let photo = UIImageView()
        override func layoutSubviews() {
            super.layoutSubviews()
            // at rest the photo fills the page; once zoomed the scroll view sizes it
            if zoomScale == 1, photo.frame.size != bounds.size {
                photo.frame = CGRect(origin: .zero, size: bounds.size)
                contentSize = bounds.size
            }
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var parent: ZoomablePhoto
        init(_ parent: ZoomablePhoto) { self.parent = parent }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { (scrollView as? Scroll)?.photo }
        // dragging only while it's bigger than the screen: at rest a swipe is the pager's, or the swipe down to close
        func scrollViewDidZoom(_ scrollView: UIScrollView) { scrollView.panGestureRecognizer.isEnabled = scrollView.zoomScale > 1.01 }
        func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
            let big = scrollView.zoomScale > 1.01
            scrollView.panGestureRecognizer.isEnabled = big
            if parent.zoomed != big { parent.zoomed = big }
        }

        @objc func twice(_ tap: UITapGestureRecognizer) {
            guard let s = tap.view as? Scroll else { return }
            if s.zoomScale > 1.01 { s.setZoomScale(1, animated: true); return }
            // in on the spot that was tapped
            let at = tap.location(in: s.photo), w = s.bounds.width / 2.5, h = s.bounds.height / 2.5
            s.zoom(to: CGRect(x: at.x - w / 2, y: at.y - h / 2, width: w, height: h), animated: true)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> Scroll {
        let s = Scroll()
        s.minimumZoomScale = 1; s.maximumZoomScale = 4
        s.showsVerticalScrollIndicator = false; s.showsHorizontalScrollIndicator = false
        s.backgroundColor = .clear; s.contentInsetAdjustmentBehavior = .never
        s.delegate = context.coordinator
        s.panGestureRecognizer.isEnabled = false
        s.photo.image = image; s.photo.contentMode = .scaleAspectFit
        s.addSubview(s.photo)
        let twice = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.twice(_:)))
        twice.numberOfTapsRequired = 2
        s.addGestureRecognizer(twice)
        return s
    }

    func updateUIView(_ s: Scroll, context: Context) {
        context.coordinator.parent = self
        if s.photo.image !== image { s.photo.image = image }
        // swiped away to another photo: back to its whole self for next time
        if !showing, s.zoomScale != 1 { s.setZoomScale(1, animated: false); s.panGestureRecognizer.isEnabled = false }
    }
}

/// The chat box (the assistant's and Plan a meal's): on iOS 26 it floats in the same glass as the keyboard; before that, a material bar.
extension View {
    @ViewBuilder func composerGlass(_ shape: some Shape) -> some View {
        if #available(iOS 26, *) { glassEffect(.regular, in: shape) }
        else { background(Color(.secondarySystemBackground), in: shape) }
    }
    /// The ＋'s choices in the same glass as the ⋯ menu (31 Dec: "why doesn't it match the style of the glass??").
    @ViewBuilder func choicesGlass(_ shape: some Shape) -> some View {
        if #available(iOS 26, *) { glassEffect(.regular, in: shape) }
        else {
            background(.regularMaterial, in: shape).overlay { shape.stroke(Color.white.opacity(0.1), lineWidth: 1) }
                .shadow(color: .black.opacity(0.25), radius: 18, y: 6)
        }
    }
    @ViewBuilder func composerBar() -> some View {
        if #available(iOS 26, *) { self } else { background(.regularMaterial) }
    }
    /// The assistant's box where it floats over the chat (8 Dec): lower, in the room the home bar's margin left empty,
    /// and the chat behind and below it blurred and dimmed with a fall-off, as in the Claude app; sharp above the box. A bright bubble behind the bare
    /// glass washed half the box purple and hid "Ask, or say what you ate".
    func chatFoot() -> some View {
        padding(.bottom, 12)
            .background(alignment: .bottom) { ChatFootBlur() }
            .ignoresSafeArea(.container, edges: .bottom)
    }
}

/// The blur behind and below the floating chat box, none above it: nothing at the box's top edge, full a little way down.
struct ChatFootBlur: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            LinearGradient(colors: [Theme.bg.opacity(0), Theme.bg.opacity(0.7)], startPoint: .top, endPoint: .bottom)
        }
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.4), .init(color: .black, location: 1)],
                             startPoint: .top, endPoint: .bottom))
        .allowsHitTesting(false)
    }
}

/// "What looks wrong?": a reason, a note if they like, and Send. It goes to the team with the chat (ChatShare.flag);
/// their day isn't changed, since a fix is still just said in the chat (28 Nov mockup, design/share-chats-mockup.png).
struct WrongSheet: View {
    let send: (String, String) async -> Bool
    /// The chat as text to paste instead (it was the menu's Copy details for a report).
    var copy: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var reason = ""
    @State private var note = ""
    @State private var sending = false
    @State private var failed = false
    @State private var copied = false
    /// As tall as what's in it (31 Dec: at half the screen a third of it was empty under Copy details instead).
    @State private var high: CGFloat = 380

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Report a problem").font(.headline)
                Spacer()
                Button("Cancel") { dismiss() }.foregroundStyle(Theme.accent)
            }
            // sent only when they tap Send, even with chat sharing off: this one chat, then
            Text("This sends this chat to the Cheat Days team so we can fix it. Your day isn't changed.").font(.footnote).foregroundStyle(.secondary)
            Flow(spacing: 8) {
                ForEach(ChatShare.reasons, id: \.id) { r in
                    Button { reason = r.id } label: {
                        Text(r.name).font(.subheadline.weight(reason == r.id ? .semibold : .regular))
                            .padding(.horizontal, 13).padding(.vertical, 9)
                            .foregroundStyle(reason == r.id ? Theme.onAccent : .primary)
                            .background(reason == r.id ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color(.tertiarySystemFill)), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            TextField("Anything else? (optional)", text: $note, axis: .vertical).lineLimit(2...4)
                .font(.subheadline).padding(12)
                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            if failed { Text("Couldn't send it. Check your connection and try again.").font(.footnote).foregroundStyle(Theme.warn) }
            Button {
                sending = true; failed = false
                Task { let ok = await send(reason, note.trimmingCharacters(in: .whitespacesAndNewlines)); sending = false; if ok { dismiss() } else { failed = true } }
            } label: {
                Group { if sending { ProgressView() } else { Text("Send") } }
                    .font(.headline).frame(maxWidth: .infinity).frame(height: 44)
                    .foregroundStyle(Theme.onAccent).background(Theme.accent.opacity(reason.isEmpty ? 0.5 : 1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain).disabled(reason.isEmpty || sending)
            if let copy {
                Button {
                    copy(); copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { dismiss() }
                } label: {
                    Text(copied ? "Copied" : "Copy details instead").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 18).padding(.top, 22).padding(.bottom, 14)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { (g: GeometryProxy) -> CGFloat in g.size.height } action: { (h: CGFloat) in high = h }
        .frame(maxHeight: .infinity, alignment: .top)
        .presentationDetents([.height(high)])
    }
}
