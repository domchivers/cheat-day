import SwiftUI

/// How far Friends' header has gone up over the feed (5 Dec, option A of design/friends-header-scroll-mockup.html).
/// It moves with the finger: scrolling down takes it up out of sight, scrolling up brings it straight back, and near
/// the top it's locked to the stories, never further gone than the feed has moved (5 Dec: it was left half gone
/// with the feed at the top).
@Observable @MainActor
final class HeaderSlide {
    var hide: CGFloat = 0
    var height: CGFloat = 0
    /// How far below the screen's top it sits (the clock's strip): it goes up this much more to be out of sight.
    /// Gone by its own height only, its tabs were left stuck behind the clock (6 Dec).
    var lift: CGFloat = 0
    private var reach: CGFloat { height + lift }
    @ObservationIgnored private var lastY: CGFloat = 0

    /// How far down the feed is, each time it moves.
    func follow(_ y: CGFloat) {
        let d: CGFloat = y - lastY
        lastY = y
        guard height > 0 else { return }
        if y <= 0 { if hide != 0 { hide = 0 }; return }
        let h: CGFloat = min(reach, max(0, hide + d), y)   // near the top it goes no further than the feed has
        if abs(h - hide) > 0.01 { hide = h }
    }

    /// Left part way when the scrolling stopped: all the way gone if it was mostly gone, else all the way back. Near
    /// the top it stays where it is, with the stories.
    func settle() {
        guard hide > 0, hide < reach, lastY >= reach else { return }
        let gone: Bool = hide > reach / 2
        withAnimation(.snappy(duration: 0.25)) { hide = gone ? reach : 0 }
    }

    func reset() { hide = 0 }
}

/// The header over the feed, on the app's background, moved up by however far it's gone. Its own view, so only it
/// redraws as the feed scrolls, not the screen around it.
private struct Sliding<C: View>: View {
    let slide: HeaderSlide
    let content: C
    init(slide: HeaderSlide, @ViewBuilder content: () -> C) { self.slide = slide; self.content = content() }
    var body: some View {
        content
            // its background goes on up behind the clock and slides away with it, so the feed shows under the clock
            // once it's gone, as on Instagram (5 Dec)
            .background(Theme.bg.ignoresSafeArea(edges: .top))
            .onGeometryChange(for: CGFloat.self) { g in g.size.height } action: { h in if abs(h - slide.height) > 0.5 { slide.height = h } }
            // where it sits on the screen, read only while it's all there: the offset below moves it too, so read as it
            // went up its reach shrank with it and it stopped about half way, behind the clock (6 Dec, 1.5.20)
            .onGeometryChange(for: CGFloat.self) { g in g.frame(in: .global).minY } action: { t in
                if slide.hide == 0, abs(t - slide.lift) > 0.5 { slide.lift = max(0, t) }
            }
            .offset(y: -slide.hide)
    }
}

/// Friends: each friend's day as a card (tap for what they had), the week as dots, requests, and the feed.
struct FriendsView: View {
    @Bindable private var nav = Nav.shared
    @State private var open: Set<String> = []
    @State private var adding = false
    @State private var showActivity = false
    @State private var viewing: FriendWorkout?
    @State private var showMessages = false
    @State private var profileOf: String?
    @State private var slide = HeaderSlide()
    private var model: Friends { Friends.shared }
    private struct FriendWorkout: Identifiable { let id = UUID(); let post: JSON; let by: String }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if nav.friendsSeg != 0 && nav.friendsSeg != 2 {
                    // the feed runs under the header, which goes up with the finger scrolling down and comes back
                    // scrolling up (5 Dec, option A): the whole screen for posts while you're reading down them
                    FeedView(showPerson: { id in open.insert(id); withAnimation { nav.friendsSeg = 0 } },
                             topInset: slide.height, scrolled: { y in slide.follow(y) }, settled: { slide.settle() })
                        .overlay(alignment: .top) { Sliding(slide: slide) { header } }
                } else {
                    header
                    if nav.friendsSeg == 0 { people } else { ExploreView() }
                }
            }
            .background(Theme.bg)
            .onChange(of: nav.friendsSeg) { _, _ in slide.reset() }
            .keyboardDone()
            .toolbar(.hidden, for: .navigationBar)   // its own slim top: the title and icons in one row, then text tabs
            .navigationDestination(isPresented: $showMessages) { MessagesView() }
            .navigationDestination(item: $profileOf) { id in ProfileView(id: id) }
            .navigationDestination(item: $nav.chatWith) { id in ChatView(friend: id) }
            .onChange(of: nav.addCode) { _, c in if c != nil { adding = true } }
            .onAppear { if nav.addCode != nil { adding = true } }
            .sheet(isPresented: $adding) { AddFriendSheet().presentationDetents([.medium, .large]) }
            .sheet(isPresented: $showActivity) { ActivityView() }
            .sheet(item: $viewing) { v in PostRecipeSheet(post: v.post, by: v.by) }
            .task { await model.load(); await Profiles.shared.load(model.people.map(\.id)); await Messages.shared.load(); await Follows.shared.load() }
        }
    }

    /// "Friends" and the icons in one row, then Feed · Explore · People as text tabs: a third of the height the big
    /// title, the toolbar row and the segmented picker took.
    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("Friends").font(.system(size: 30, weight: .heavy))
                Spacer()
                round("bell.fill", count: FriendActivity.shared.unread) { showActivity = true }
                    .accessibilityLabel("Activity, \(FriendActivity.shared.unread) new")
                round("paperplane", count: Messages.shared.unread) { showMessages = true }
                    .accessibilityLabel("Messages, \(Messages.shared.unread) unread")
                round("person.badge.plus", count: 0) { adding = true }.accessibilityLabel("Add a friend")
                Button { NotificationCenter.default.post(name: .openTab, object: 3) } label: { Avatar(id: Profiles.shared.me, size: 36) }   // your profile is the Me tab, not a second copy here
                    .buttonStyle(.plain).accessibilityLabel("Your profile")
            }
            .padding(.horizontal, 16).padding(.top, 6)
            HStack(spacing: 24) {
                tab("Feed", 1); tab("Explore", 2); tab("People", 0)
                Spacer()
            }
            .padding(.horizontal, 18).padding(.top, 10)
            Divider().opacity(0.6)
        }
    }

    private func round(_ symbol: String, count: Int, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.accent)
                .frame(width: 38, height: 38).background(Color(.tertiarySystemFill), in: Circle())
                .overlay(alignment: .topTrailing) {
                    if count > 0 {
                        Text("\(min(count, 99))").font(.system(size: 10, weight: .heavy)).foregroundStyle(.white)
                            .padding(.horizontal, 4).frame(minWidth: 17, minHeight: 17).background(Color.red, in: Capsule()).offset(x: 4, y: -3)
                    }
                }
        }
        .buttonStyle(.plain)
    }

    private func tab(_ title: String, _ tag: Int) -> some View {
        let on = nav.friendsSeg == tag
        return Button { withAnimation(.snappy) { nav.friendsSeg = tag } } label: {
            VStack(spacing: 7) {
                Text(title).font(.headline).foregroundStyle(on ? .primary : .secondary)
                Capsule().fill(on ? Color.primary : .clear).frame(height: 2.5)
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Cards in a scroll view rather than a list: an opened card grows downwards with its corners intact, and the ones below slide down.
    private var people: some View {
        ScrollView {
            VStack(spacing: 14) {
                if !model.requests.isEmpty {
                    box {
                        Eyebrow(text: "Requests")
                        ForEach(model.requests) { r in
                            HStack {
                                Text("\(r.name) wants to be friends").font(.subheadline)
                                Spacer()
                                Button("Accept") { Task { await model.accept(r) } }.buttonStyle(.borderedProminent).controlSize(.small).foregroundStyle(Theme.onAccent)
                            }
                        }
                    }
                }
                if model.people.isEmpty && !model.loading {
                    box {
                        Text("No friends yet").font(.title3.bold())
                        Text("Swap friend codes with someone and you'll see each other's day. Tap the person icon at the top.").foregroundStyle(.secondary)
                    }
                }
                ForEach(model.people) { p in friendCard(p) }
                let leaders = model.people.filter { $0.streak > 0 }.sorted { $0.streak > $1.streak }.prefix(5)
                if !leaders.isEmpty {
                    box {
                        Eyebrow(text: "Streaks")
                        ForEach(Array(leaders.enumerated()), id: \.element.id) { pair in
                            let i = pair.offset, p = pair.element
                            HStack {
                                Text("\(i + 1)").font(.headline).foregroundStyle(i == 0 ? Theme.accent : .secondary).frame(width: 22)
                                Text(p.name)
                                Spacer()
                                HStack(spacing: 4) { FluentIcon(emoji: "🔥", size: 18); Text("\(p.streak) days").font(.subheadline.weight(.semibold)).foregroundStyle(.orange) }
                            }
                        }
                    }
                }
                NavigationLink {
                    FriendsMore()
                } label: {
                    HStack {
                        Label("Shared meals, sending food and more", systemImage: "ellipsis.circle")
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
                    }
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                .buttonStyle(.plain)
                Group {
                    if let e = model.error { Text("Couldn't load friends: \(e)") }
                    else { Text("Your code is \(model.myCode). Friends see what you choose to share.") }
                }
                .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6)
            }
            .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 100)
        }
        .refreshable { await model.load() }
    }

    private func box<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) { content() }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func friendCard(_ p: Friends.Person) -> some View {
        let isOpen = open.contains(p.id)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.snappy(duration: 0.35)) { if isOpen { open.remove(p.id) } else { open.insert(p.id) } }
            } label: { card(p) }
            .buttonStyle(.plain)
            if isOpen {
                VStack(alignment: .leading, spacing: 10) {
                    Divider().padding(.vertical, 4)
                    let food = p.food
                    let wos = p.workouts
                    if food.isEmpty && wos.isEmpty { Text("Nothing shared today yet.").font(.footnote).foregroundStyle(.secondary) }
                    ForEach(Meals.all, id: \.self) { meal in
                        let its = food.filter { (str($0["meal"]).isEmpty ? Meals.of($0) : str($0["meal"])) == meal }
                        if !its.isEmpty {
                            Text(meal.uppercased()).font(.caption.weight(.bold)).foregroundStyle(.secondary).padding(.top, 4)
                            ForEach(its.indices, id: \.self) { i in
                                HStack {
                                    FoodDot(name: str(its[i]["name"]), size: 28)
                                    Text(str(its[i]["name"])).font(.subheadline)
                                    Spacer()
                                    Text(Fmt.int(num(its[i]["kcal"]) ?? 0)).font(.subheadline.weight(.semibold)).monospacedDigit()
                                }
                            }
                        }
                    }
                    if !wos.isEmpty {
                        Text(wos.count == 1 ? "WORKOUT" : "WORKOUTS").font(.caption.weight(.bold)).foregroundStyle(.secondary).padding(.top, 4)
                        ForEach(wos.indices, id: \.self) { i in workoutRow(wos[i], by: p.name) }
                    }
                }
                .padding(.top, 8)
                .transition(.opacity.combined(with: .offset(y: -10)))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    /// A workout they showed in their day: tap for the exercises, to start it or save it as a routine.
    private func workoutRow(_ w: JSON, by name: String) -> some View {
        let lifts = list(w["lifts"])
        return Button {
            viewing = FriendWorkout(post: ["kind": "workout", "name": w["workout"] ?? "", "kcal": abs(num(w["kcal"]) ?? 0),
                                           "payload": ["minutes": w["minutes"] ?? 0, "lifts": lifts] as JSON], by: name)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(str(w["workout"])).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(Int(num(w["minutes"]) ?? 0)) min\(lifts.isEmpty ? "" : " · \(lifts.count) exercise\(lifts.count == 1 ? "" : "s")")").font(.caption).foregroundStyle(.secondary)
                    if !lifts.isEmpty { Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(.tertiary) }
                }
                if !lifts.isEmpty { Text(lifts.map { str($0["exercise"]) }.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.hero, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain).disabled(lifts.isEmpty)
    }

    private func card(_ p: Friends.Person) -> some View {
        let day = p.current
        let kcal = num(day?["kcal"]) ?? 0, budget = pos(day?["budget"]) ?? 0
        let over = budget > 0 && kcal > budget * 1.1, near = budget > 0 && !over && kcal > budget
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Avatar(id: p.id, size: 42, dot: true)
                    .onTapGesture { profileOf = p.id }
                    .accessibilityAddTraits(.isButton).accessibilityLabel("\(p.name)'s profile")
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name).font(.headline)
                    Text(p.isActive ? (open.contains(p.id) ? "Their day so far" : "Tap to see what they had") : "Nothing logged today yet")
                        .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if p.isActive {
                    (Text(Fmt.int(kcal)).foregroundStyle(over || near ? Theme.warn : Theme.accent) + Text(" / \(Fmt.int(budget))").foregroundStyle(.secondary))
                        .font(.subheadline.weight(.bold)).monospacedDigit()
                }
                Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(open.contains(p.id) ? 180 : 0))
            }
            if p.isActive && budget > 0 {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.track)
                        Capsule().fill(over || near ? Theme.warn : Theme.accent).frame(width: g.size.width * min(1, kcal / budget))
                    }
                }
                .frame(height: 7)
            }
            HStack {
                HStack(spacing: 5) {
                    ForEach(Array(p.week.enumerated()), id: \.offset) { pair in
                        let v = pair.element
                        Circle().fill(v == 1 ? Theme.accent : v == 2 ? Theme.warn : v == 3 ? Color.red.opacity(0.75) : Theme.track).frame(width: 10, height: 10)
                    }
                }
                if p.streak > 1 { HStack(spacing: 3) { FluentIcon(emoji: "🔥", size: 15); Text("\(p.streak)").font(.caption.weight(.bold)).foregroundStyle(.orange) } }
                Spacer()
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

struct AddFriendSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var code = Nav.shared.addCode ?? ""
    @State private var message: String?
    @State private var busy = false
    @State private var scanning = false
    private var model: Friends { Friends.shared }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text(model.myCode.isEmpty ? "…" : model.myCode).font(.title2.weight(.heavy)).monospaced()
                        Spacer()
                        ShareLink(item: "Add me on Cheat Days: my friend code is \(model.myCode)") { Image(systemName: "square.and.arrow.up") }
                    }
                } header: { Text("Your code") } footer: { Text("Send it to a friend, or type theirs below.") }
                Section {
                    TextField("Their code, like DOM-1234", text: $code).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    Button(busy ? "Sending…" : "Send request") {
                        busy = true
                        Task { message = await model.add(code: code); busy = false }
                    }
                    .disabled(busy || code.trimmingCharacters(in: .whitespaces).count < 4)
                    Button { scanning = true } label: { Label("Scan their QR code", systemImage: "qrcode.viewfinder") }
                    NavigationLink { FindPeopleView() } label: { Label("Find people by @name", systemImage: "magnifyingglass") }
                } footer: { if let message { Text(message) } }
            }
            .keyboardDone()
            .navigationTitle("Add a friend")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
            .onAppear { Nav.shared.addCode = nil }
            .fullScreenCover(isPresented: $scanning) {
                QRScanView { found in
                    scanning = false
                    code = found
                    busy = true
                    Task { message = await model.add(code: found); busy = false }
                }
            }
        }
    }
}

