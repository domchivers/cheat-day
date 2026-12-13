import StoreKit
import SwiftUI
import UserNotifications

/// Settings: one short list, like the iPhone's own; each row opens its own page (reminders, sharing, portions, the assistant, data, account).
struct SettingsView: View {
    @Environment(\.colorScheme) private var scheme
    @State private var lunch = true
    /// Food to Apple Health, and why it didn't turn on.
    @State private var healthFood = HealthSync.foodOn
    @State private var healthNote: String?
    @State private var weighOn = true
    @State private var weighTime = Calendar.current.date(from: DateComponents(hour: 7, minute: 30)) ?? Date()
    @State private var days: Set<Int> = [0]
    @State private var share = true
    @AppStorage("region") private var region = ""   // the same setting Region reads; this way the picker shows the change
    @State private var allowed = true
    @State private var loaded = false
    @State private var notes = ""
    @AppStorage("share.chats") private var shareChats = false   // ChatShare.onKey: Ask chats to the team, off until they say
    @AppStorage("share.chatPhotos") private var shareChatPhotos = false   // ChatShare.photosKey
    @State private var deletingShared = false
    @State private var showPaywall = false   // Settings › Subscription › Start my free week
    @State private var sharedNote = ""
    @State private var newPassword = ""
    @State private var passwordNote: String?
    @State private var confirmSignOut = false
    @State private var confirmSignOutAll = false
    @State private var confirmDelete = false
    @State private var deleting = false
    @State private var deleteNote: String?
    @State private var deletePassword = ""
    @State private var search = ""
    private var store: Store { Store.shared }
    private let order = [1, 2, 3, 4, 5, 6, 0]
    /// The policy App Store Connect links to too (privacy.html in the repo, served by GitHub Pages).
    static let privacyPolicy = URL(string: "https://domchivers.github.io/cheat-day/privacy.html")!
    @AppStorage("dailyTips") private var dailyTips = true
    @AppStorage(Appearance.key) private var appearance = "dark"
    @AppStorage(TextSize.key) private var textSize = "system"

    var body: some View {
        let helpers = Family.shared.helpers.count
        Form {
            if search.isEmpty || shows("Account password email") {
            Section {
                NavigationLink { page("Account") { accountPage } } label: {
                    // your photo and name, then the email: the email alone left a blank line when there wasn't one
                    let me = Profiles.shared.me, email = Supabase.shared.email
                    let name = Profiles.shared.mine?.name ?? (Friends.shared.myName.isEmpty ? "You" : Friends.shared.myName)
                    HStack(spacing: 12) {
                        Avatar(id: me, size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name).font(.body.weight(.semibold)).lineLimit(1)
                            Text(email.isEmpty ? "Account and password" : email).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .padding(.vertical, 4)
                }
            } header: { if search.isEmpty { Text("Your account") } }
            }
            // the subscription (28 Nov, design/paywall-mockup.png): the plan and when it renews, Manage (Apple's own
            // page, to change or cancel), Restore. Only once the App Store has the plans.
            if (search.isEmpty || shows("Subscription plan restore cancel")), !Subscription.shared.products.isEmpty {
                let subs = Subscription.shared
                Section {
                    if subs.active {
                        HStack { Text(subs.planName); Spacer(); Text(subs.status).foregroundStyle(.secondary) }
                        Button("Manage subscription") { Task { if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene { try? await AppStore.showManageSubscriptions(in: scene) } } }
                    } else {
                        Button("Start my free week") { showPaywall = true }
                    }
                    Button("Restore purchases") { Task { await subs.restore() } }.disabled(subs.buying)
                } header: { if search.isEmpty { Text("Subscription") } } footer: {
                    if let p = subs.problem { Text(p).foregroundStyle(Theme.warn) }
                    else if subs.active, subs.inTrial, let y = subs.currentID == Subscription.yearlyID ? subs.yearly : subs.monthly {
                        Text("Then \(y.displayPrice) \(subs.currentID == Subscription.yearlyID ? "a year" : "a month"). Manage takes you to your Apple subscriptions to change or cancel it.")
                    }
                }
            }
            // grouped as Instagram groups its settings, with a search over them all
            Section {
                if shows("Reminders") {
                    NavigationLink { page("Reminders") { remindersPage } } label: {
                        row("🔔", "Reminders", value: "\([lunch, dailyTips, weighOn].filter { $0 }.count) on")
                    }
                }
                if shows("Portion sizes") {
                    NavigationLink { page("Portion sizes") { portionsPage } } label: {
                        row("🍽️", "Portion sizes", value: Region(rawValue: region)?.label ?? "Automatic")
                    }
                }
                if shows("Assistant") { NavigationLink { page("Assistant") { assistantPage } } label: { row("✨", "Assistant") } }
                if shows("Colour") { NavigationLink { page("Colour") { colourPage } } label: { row("🎨", "Colour", value: Palette.current.name) } }
                if shows("Text size bigger larger font") {
                    NavigationLink { page("Text size") { textSizePage } } label: { row("🔠", "Text size", value: TextSize.name(textSize)) }
                }
            } header: { if search.isEmpty { Text("How you use Cheat Days") } }
            Section {
                if shows("Account privacy private public") {
                    NavigationLink { PrivacyPage() } label: { row("🔒", "Account privacy", value: (Profiles.shared.mine?.isPrivate ?? true) ? "Private" : "Public") }
                }
                if shows("Friends and sharing") { NavigationLink { page("Friends and sharing") { friendsPage } } label: { row("👥", "Friends and sharing") } }
                if shows("Blocked") { NavigationLink { BlockedPage() } label: { row("🚫", "Blocked", value: "\(Follows.shared.blocked.count)") } }
                // reviewers only (the owner): reports the AI couldn't settle, and disputes
                if Moderation.shared.isModerator, shows("Review reports") {
                    NavigationLink { ModerationQueueView() } label: { row("🚩", "Review reports", value: "\(Moderation.shared.waiting)") }
                }
            } header: { if search.isEmpty { Text("Who can see your content") } }
            Section {
                if helpers > 0, shows("Family") {
                    NavigationLink { page("Family") { familyPage } } label: { row("🏡", "Family", value: "\(helpers) helper\(helpers == 1 ? "" : "s")") }
                }
                if shows("Your data and backups") { NavigationLink { page("Your data") { dataPage } } label: { row("💾", "Your data and backups") } }
            } header: { if search.isEmpty { Text("Family and data") } }
            if search.isEmpty {
            Section {
                Button { Tour.shared.pending = true } label: { row("📖", "Show me around") }.foregroundStyle(.primary)
                Link(destination: Self.privacyPolicy) { row("📄", "Privacy policy") }.foregroundStyle(.primary)
            }
            // every account on this phone, as Instagram lists them (26 Nov, account switcher)
            Section {
                ForEach(Accounts.shared.accounts) { a in
                    Button { if a.id != Accounts.shared.current { Task { await Accounts.shared.switchTo(a.id) } } } label: {
                        HStack(spacing: 12) {
                            Avatar(id: a.id, size: 32)
                            Text(a.title).foregroundStyle(.primary).lineLimit(1)
                            Spacer(minLength: 0)
                            if a.id == Accounts.shared.current { Label("This one", systemImage: "checkmark").labelStyle(.titleAndIcon).font(.subheadline).foregroundStyle(Theme.accent) }
                            else { Text("Switch").font(.subheadline).foregroundStyle(.secondary) }
                        }
                    }
                    .disabled(Accounts.shared.busy)
                }
                Button { Task { await Accounts.shared.add() } } label: { Label("Add account", systemImage: "plus") }
                    .foregroundStyle(Theme.accent).disabled(Accounts.shared.busy)
                if let p = Accounts.shared.problem { Text(p).font(.footnote).foregroundStyle(Theme.warn) }
            } header: { Text("Accounts") }
            Section {
                let others = Accounts.shared.accounts.count > 1
                Button(others ? "Log out of \(Accounts.shared.accounts.first?.title ?? "this account")" : "Log out", role: .destructive) { confirmSignOut = true }.frame(maxWidth: .infinity)
                if others { Button("Log out of all accounts", role: .destructive) { confirmSignOutAll = true }.frame(maxWidth: .infinity) }
            } footer: {
                Text("Cheat Days \(Bundle.main.shortVersion)\(store.lastSynced.map { " · synced \($0.formatted(date: .omitted, time: .shortened))" } ?? "")")
                    .frame(maxWidth: .infinity).padding(.top, 6)
            }
            }
        }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search")
        .task { await Family.shared.load() }
        .confirmationDialog(Accounts.shared.accounts.count > 1 ? "Log out of \(Accounts.shared.accounts.first?.title ?? "this account")?" : "Sign out of Cheat Days on this phone?",
                            isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button(Accounts.shared.accounts.count > 1 ? "Log out" : "Sign out", role: .destructive) { Task { await Accounts.shared.logOutHere() } }
        } message: {
            Text(Accounts.shared.accounts.count > 1 ? "Your other account stays signed in. Everything stays in this account: sign in again to get it back."
                                                    : "Everything stays in your account. Sign in again to get it back.")
        }
        .confirmationDialog("Log out of every account on this phone?", isPresented: $confirmSignOutAll, titleVisibility: .visible) {
            Button("Log out of all", role: .destructive) { Task { await Accounts.shared.logOutAll() } }
        } message: { Text("Everything stays in each account. Sign in again to get it back.") }
        .navigationTitle("Settings")
        .fullScreenCover(isPresented: $showPaywall) { PaywallView() }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)   // like Instagram: Settings has the screen to itself
        .task {
            let p = store.reminderPrefs
            lunch = p.lunch; weighOn = p.weigh != nil
            if let w = p.weigh { let parts = w.split(separator: ":").compactMap { Int($0) }; weighTime = Calendar.current.date(from: DateComponents(hour: parts.first ?? 7, minute: parts.count > 1 ? parts[1] : 30)) ?? weighTime }
            days = Set(store.weighDays); share = (store.doc["shareDay"] as? Bool) ?? true
            notes = str(store.doc["notes"])
            let s = await UNUserNotificationCenter.current().notificationSettings()
            allowed = s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
            loaded = true
        }
        .onChange(of: lunch) { _, _ in saveAsking() }
        .onChange(of: weighOn) { _, _ in saveAsking() }
        .onChange(of: weighTime) { _, _ in save() }
        .onChange(of: days) { _, now in if loaded { store.setWeighDays(Array(now)) } }
        .onChange(of: share) { _, now in if loaded { store.setShareDay(now) } }
        .onChange(of: notes) { _, now in if loaded { store.perform(["type": "set", "key": "notes", "value": String(now.prefix(1000))], syncAfter: 3) } }
    }

    /// Whether a row is in the search (every row when there's none).
    private func shows(_ words: String) -> Bool {
        let q = search.trimmingCharacters(in: .whitespaces)
        return q.isEmpty || words.localizedCaseInsensitiveContains(q)
    }

    /// A row on the main list: the Fluent icon, the name, and what it's set to.
    private func row(_ emoji: String, _ title: String, value: String? = nil) -> some View {
        HStack(spacing: 12) {
            FluentIcon(emoji: emoji, size: 26)
            Text(title)
            Spacer()
            if let value { Text(value).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7).layoutPriority(1) }   // "Automat- / ic"
        }
    }

    /// Each row opens one of these: its own short page.
    private func page<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        Form { content() }
            .keyboardDone()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }

    private func previewStat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.headline.weight(.heavy)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }

    /// The logo in the panel's corner, as Today has it: navy in light mode, silver in dark.
    private var previewLogo: some View {
        let light = LinearGradient(colors: [Color(red: 0.094, green: 0.137, blue: 0.227), Color(red: 0.039, green: 0.059, blue: 0.110)], startPoint: .top, endPoint: .bottom)
        let dark = LinearGradient(colors: [Color(red: 0.957, green: 0.965, blue: 0.984), Color(red: 0.788, green: 0.816, blue: 0.886)], startPoint: .top, endPoint: .bottom)
        return LogoMark().fill(scheme == .light ? light : dark).frame(width: 41, height: 22).accessibilityHidden(true)
    }

    /// The app's text size (design/text-size-mockup.png): a food row to see it on, then the four sizes. Changes straight away.
    @ViewBuilder private var textSizePage: some View {
        Section {
            HStack(spacing: 12) {
                FluentIcon(emoji: "🥣", size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Greek Style Light Natural Yogurt")
                    Text("2.5 pots").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text("225").fontWeight(.bold)
            }
            .accessibilityElement(children: .combine)
        }
        Section {
            ForEach(TextSize.choices, id: \.id) { c in
                Button { textSize = c.id } label: {
                    HStack {
                        Text(c.name).foregroundStyle(.primary)
                        Spacer()
                        if textSize == c.id { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Theme.accent) }
                    }
                }
                .accessibilityIdentifier("textsize-" + c.id)
                .accessibilityAddTraits(textSize == c.id ? .isSelected : [])
            }
        } header: { Text("Size") } footer: {
            Text("Changes Cheat Days only. Match phone follows your iPhone's own text size, up to Extra large.")
        }
    }

    /// The app's colour: a preview of Left to eat, then every colour to pick from. Changes straight away.
    @ViewBuilder private var colourPage: some View {
        let p = Palette.current
        Section {
            Picker("Look", selection: $appearance) { ForEach(Appearance.choices, id: \.id) { Text($0.name).tag($0.id) } }
                .pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
        }
        Section {
            // drawn as Today's Left to eat panel is now (21 Nov: this was the old one, its Plan pill and Ideas for
            // dinner long gone from Today, so the two didn't look alike)
            VStack(alignment: .leading, spacing: 14) {
                Eyebrow(text: "Left to eat", color: p.heroLabel)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("1,394").font(.system(size: 54, weight: .heavy, design: .rounded))
                    Text("kcal").font(.headline).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 8) {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            p.track
                            HStack(spacing: 2) {
                                Theme.meal("Breakfast").frame(width: g.size.width * 0.2 - 2)
                                Theme.meal("Lunch").frame(width: g.size.width * 0.21 - 2)
                            }
                        }
                    }
                    .frame(height: 12).clipShape(Capsule())
                    HStack(spacing: 12) {
                        ForEach(["Breakfast", "Lunch"], id: \.self) { m in
                            HStack(spacing: 4) {
                                Circle().fill(Theme.meal(m)).frame(width: 7, height: 7)
                                Text(m).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                HStack {
                    previewStat("956", "eaten"); Spacer(); previewStat("86 / 180g", "protein"); Spacer(); previewStat("2,350", "budget")
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(p.heroFill, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(alignment: .topTrailing) { previewLogo.padding(.top, 16).padding(.trailing, 20) }
            .accessibilityElement(children: .combine)
            .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
        }
        Section {
            ForEach(Palette.all) { c in
                Button { withAnimation { ThemeChoice.shared.id = c.id } } label: {
                    HStack(spacing: 12) {
                        Circle().fill(c.accentFill).frame(width: 26, height: 26)
                            .overlay(Circle().strokeBorder(.white.opacity(0.15), lineWidth: 1))
                        Text(c.name).foregroundStyle(Color.primary)   // the plain colour: .primary inside a button took the tint
                        Spacer()
                        if c.id == p.id { Image(systemName: "checkmark").font(.body.weight(.bold)).foregroundStyle(c.accent) }
                    }
                }
                .accessibilityLabel(c.name + (c.id == p.id ? ", chosen" : ""))
            }
        } footer: { Text("Changes the buttons, links and the Left to eat panel. Only on this phone.") }
    }

    @ViewBuilder private var remindersPage: some View {
        Section {
            Toggle("Plan each meal (7am, 12pm, 5pm)", isOn: $lunch)
            Toggle("Pop-ups each morning, and before and after meals", isOn: $dailyTips)
            Toggle("Weigh-in reminder", isOn: $weighOn)
            if weighOn { DatePicker("At", selection: $weighTime, displayedComponents: .hourAndMinute) }
            if !allowed {
                Button("Allow notifications") { Task { allowed = await Reminders.ask(); save() } }
            }
        } footer: {
            Text(allowed ? "They're skipped on days you've already logged or weighed." : "Notifications are off for Cheat Days. Allow them to get reminders.")
        }
        Section {
            HStack(spacing: 6) {
                ForEach(order, id: \.self) { d in
                    let on = days.contains(d)
                    Button { if on { if days.count > 1 { days.remove(d) } } else { days.insert(d) } } label: {
                        Text(Calendar.current.veryShortWeekdaySymbols[d]).font(.subheadline.weight(.bold)).frame(maxWidth: .infinity, minHeight: 36)
                            .background(on ? Theme.accent : Color(.tertiarySystemFill), in: Circle())
                            .foregroundStyle(on ? Theme.onAccent : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        } header: { Text("Weigh-in days") } footer: { Text("Once a week is plenty. Your plan's check-in uses these too.") }
    }

    @ViewBuilder private var friendsPage: some View {
        Section {
            Toggle("Share my day with friends", isOn: $share)
            Toggle("Notifications from friends", isOn: Binding(get: { Push.on }, set: { v in Task { await Push.setOn(v) } }))
            Toggle("Show my workouts in my day", isOn: Binding(get: { store.workoutsInDay }, set: { store.perform(["type": "set", "key": "workoutsInDay", "value": $0]) }))
                .disabled(!share)
            Picker("Post workouts to the feed", selection: Binding(get: { store.postWorkouts }, set: {
                store.perform(["type": "set", "key": "postWorkouts", "value": $0]); store.perform(["type": "set", "key": "postSkips", "value": 0])
            })) {
                Text("Ask each time").tag("ask"); Text("Always").tag("always"); Text("Never").tag("never")
            }
        } footer: { Text("Friends see your calories and what you had today, and your workouts if you show them: they can start one or save it as a routine. The feed is separate, for posts with a photo and a caption.") }
    }

    @ViewBuilder private var portionsPage: some View {
        Section {
            Picker("Portion sizes", selection: $region) {
                Text("Automatic (\(Region.detected.label))").tag("")
                ForEach(Region.allCases) { Text($0.label).tag($0.rawValue) }
            }
            .onChange(of: region) { _, _ in Store.shared.clearCaches() }   // lists worked out with the old sizes
        } footer: { Text("A chicken thigh or a glass of wine isn't the same size everywhere. This sets the usual portions in the food list and for the assistant.") }
    }

    @ViewBuilder private var assistantPage: some View {
        Section {
            Toggle("Use Apple Intelligence for quick jobs", isOn: Binding(get: { OnDevice.allowed }, set: { OnDevice.allowed = $0 }))
                .disabled(!OnDevice.ready)
        } header: { Text("Assistant") } footer: { Text(OnDevice.status + " The assistant always uses the online AI, which checks its numbers against food data.") }
        Section {
            TextField("Vegetarian, no dairy, I train in the mornings…", text: $notes, axis: .vertical).lineLimit(3...6)
        } header: { Text("About you") } footer: { Text("The assistant reads this before every answer.") }
        // for the test (28 Nov): what's shared is only ever seen by the team, and can be deleted here at any time
        Section {
            Toggle("Share my chats", isOn: $shareChats)
            Toggle("Include photos", isOn: $shareChatPhotos).disabled(!shareChats)
            Button("Delete what I've shared", role: .destructive) { deletingShared = true }
        } header: { Text("Help improve Ask") } footer: {
            Text("What you type, Ask's replies and the numbers on its cards go to the Cheat Days team, so we can find and fix mistakes. Only the team sees them. Photos go only if you turn them on." + sharedNote)
        }
        .confirmationDialog("Delete everything you've shared?", isPresented: $deletingShared, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                Task { sharedNote = await ChatShare.deleteAll() ? "\n\nDeleted." : "\n\nCouldn't delete all of it. Try again in a minute." }
            }
        }
    }

    @ViewBuilder private var dataPage: some View {
        Section {
            ShareLink(item: exportText, preview: SharePreview("Cheat Days data")) { Label("Export my data", systemImage: "square.and.arrow.up") }
            NavigationLink { WebScreen(view: "settings", pushed: true).navigationTitle("Backups").navigationBarTitleDisplayMode(.inline) } label: { Label("Backups and restore", systemImage: "clock.arrow.circlepath") }
            // how smooth it's been on this phone: Apple's daily reports (Performance)
            NavigationLink { PerformanceView() } label: { Label("Performance reports", systemImage: "gauge.with.dots.needle.33percent") }
        } header: { Text("Your data") } footer: { Text("Everything syncs to your account. Export gives you a copy of it all as a file. Daily backups and restoring stay on the website's page for now.") }
        if HealthSync.available {
            // what's eaten, to Apple Health (25 Nov, design/health-food-mockup.html)
            Section {
                Toggle("Save food to Apple Health", isOn: Binding(get: { healthFood }, set: { (v: Bool) in
                    healthFood = v; healthNote = nil
                    if v {
                        Task { @MainActor in
                            let ok: Bool = await HealthSync.startFood()
                            healthFood = ok
                            if !ok { healthNote = "Health didn't allow it. Turn on Cheat Days under Health › Sharing › Apps, then try again." }
                        }
                    } else { HealthSync.stopFood() }
                }))
            } header: { Text("Apple Health") } footer: {
                Text(healthNote ?? "Each meal's calories, protein, carbs and fat go to Health as you log them, and change if you edit or delete. Your watch and other apps can then see what you've eaten. Turning it on adds the last two weeks.")
            }
        }
        Section {
            NavigationLink { FoodSourcesView() } label: { Label("Food data sources", systemImage: "books.vertical") }
        } header: { Text("Credits") } footer: { Text("Food icons: Fluent Emoji by Microsoft, MIT licence.") }
    }

    @ViewBuilder private var familyPage: some View {
        Section {
            ForEach(Family.shared.helpers) { l in
                HStack {
                    Text("\(Family.shared.name(l.helper)) can set your budget")
                    Spacer()
                    Button("Stop", role: .destructive) { Task { await Family.shared.remove(l) } }.buttonStyle(.borderless)
                }
            }
        } footer: { Text("They can set your daily budget and fix foods on your day. Stop it and they can't any more.") }
    }

    @ViewBuilder private var accountPage: some View {
        Section {
            LabeledContent("Signed in as", value: Supabase.shared.email)
        }
        Section {
            SecureField("New password (8 or more characters)", text: $newPassword).textContentType(.newPassword)
            if !newPassword.isEmpty {
                Button("Change password") { Task { await changePassword() } }.disabled(newPassword.count < 8)
            }
            if let passwordNote { Text(passwordNote).font(.footnote).foregroundStyle(.secondary) }
        } header: { Text("Change password") }
        // App Store guideline 5.1.1(v): an account made in the app can be deleted in the app
        Section {
            Button(role: .destructive) { confirmDelete = true } label: {
                HStack { Text(deleting ? "Deleting…" : "Delete account"); if deleting { Spacer(); ProgressView() } }
            }
            .disabled(deleting)
            if let deleteNote { Text(deleteNote).font(.footnote).foregroundStyle(Theme.warn) }
        } footer: {
            Text("Hides your account from everyone now, then deletes it and everything in it 30 days later: your food log, workouts, weigh-ins, posts, stories, messages, photos and friends. Sign in again before then and it won't be deleted.")
        }
        .alert("Delete your account?", isPresented: $confirmDelete) {
            // the password first (27 Nov): a wrong one deletes nothing, and the server checks it again
            SecureField("Password", text: $deletePassword).textContentType(.password)
            Button("Delete for good", role: .destructive) {
                deleting = true; deleteNote = nil
                let pw = deletePassword; deletePassword = ""
                Task { deleteNote = await Accounts.shared.deleteHere(password: pw); deleting = false }
            }
            Button("Cancel", role: .cancel) { deletePassword = "" }
        } message: {
            Text("Everything in \(Supabase.shared.email.isEmpty ? "this account" : Supabase.shared.email) is hidden now and deleted in 30 days. Sign in again before then to keep it. Type your password to delete it.")
        }
    }

    /// The whole record as a file to keep.
    private var exportText: String {
        guard let d = try? JSONSerialization.data(withJSONObject: store.doc, options: [.prettyPrinted, .sortedKeys]) else { return "{}" }
        return String(data: d, encoding: .utf8) ?? "{}"
    }

    private func changePassword() async {
        do {
            _ = try await Supabase.shared.rest("/auth/v1/user", method: "PUT", body: ["password": newPassword])
            newPassword = ""; passwordNote = "Password changed. Use the new one on the website too."
        } catch { passwordNote = "Couldn't change it: \(error.localizedDescription)" }
    }

    private var timeText: String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: weighTime)
        return String(format: "%02d:%02d", c.hour ?? 7, c.minute ?? 30)
    }

    private func saveAsking() {
        guard loaded else { return }
        Task {
            if (lunch || weighOn) && !allowed { allowed = await Reminders.ask() }
            save()
        }
    }

    private func save() {
        guard loaded else { return }
        store.setReminders(lunch: lunch, weigh: weighOn ? timeText : nil)
    }
}

/// Private or public, the same switch as in Edit profile, with what each means.
struct PrivacyPage: View {
    @State private var isPrivate = Profiles.shared.mine?.isPrivate ?? true
    @State private var loaded = false
    var body: some View {
        Form {
            Section {
                Toggle("Private profile", isOn: $isPrivate)
            } footer: {
                Text(isPrivate ? "People ask to follow you, and you say yes or no. Friends see your day and posts either way."
                     : "Anyone can follow you and see your posts and badges, and they can show on Explore. Your day, week and food log stay friends only.")
            }
        }
        .navigationTitle("Account privacy").navigationBarTitleDisplayMode(.inline)
        .onAppear { loaded = true }
        .onChange(of: isPrivate) { _, v in if loaded { Task { _ = await Profiles.shared.save(["private": v, "privacy_chosen": true]) } } }
    }
}

/// Everyone you've blocked, each with Unblock.
struct BlockedPage: View {
    private var follows: Follows { Follows.shared }
    private var profiles: Profiles { Profiles.shared }
    var body: some View {
        List {
            if follows.blocked.isEmpty { Text("You haven't blocked anyone.").foregroundStyle(.secondary) }
            ForEach(Array(follows.blocked).sorted(), id: \.self) { u in
                HStack(spacing: 12) {
                    Avatar(id: u, size: 40)
                    Text(profiles.all[u]?.name ?? "Someone").font(.subheadline.weight(.semibold))
                    Spacer()
                    Button("Unblock") { Task { await follows.unblock(u) } }.buttonStyle(.bordered).controlSize(.small)
                }
            }
        }
        .navigationTitle("Blocked").navigationBarTitleDisplayMode(.inline)
        .task { await follows.load(); await profiles.load(Array(follows.blocked)) }
    }
}
