import Charts
import SwiftUI

/// Workouts (4 Dec, design/workouts-home-redesign-mockup.html): this week Monday to Sunday, one Today card, Log a
/// workout and Something else, Coming up, then today's, your bests and routines, and the rest in a list.
struct WorkoutsView: View {
    @State private var showSession = false
    @State private var showActivity = false
    /// A planned run, class or match being logged from the plan card.
    @State private var planned: PlanActivity?
    /// Start running's timer, open (25 Nov).
    @State private var runTimer = false
    /// Start: what are you doing? (26 Nov, design/start-anything-mockup.html), and what was picked, opened once the
    /// picker has gone: a run, ride, walk or hike on the map, or Just time it.
    @State private var startPicking = false
    /// All their bests (26 Nov, design/bests-weekgoal-mockup.html).
    @State private var showBests = false
    @State private var picked: String?
    @State private var moving: MoveKind?
    @State private var timing = false
    /// A run's sheet handing over to Start running's timer: opened once the sheet has gone.
    @State private var toIntervals = false
    @State private var confirmRoutineDelete: JSON?
    // a routine being renamed from the list, without starting it; and a name another routine already has
    @State private var renaming: JSON?
    @State private var renameText = ""
    @State private var nameTaken: String?
    /// The plan builder, open at a step: the questions, your own routines, or the ready-made plans.
    @State private var buildFrom: PlanBuilder.Step?
    @State private var lookAlike: (keep: String, merge: String, keepCount: Int, mergeCount: Int)?
    @State private var askEasier = false
    /// The morning check's × (4 Dec): hidden for the rest of that day.
    @AppStorage("areaCardHidden") private var areaCardHidden = ""
    private var store: Store { Store.shared }

    /// Two names that look like one exercise: asks about the next pair, with the one used most as the name to keep.
    private func checkNames() {
        guard lookAlike == nil, !showSession, let (a, b) = ExerciseNames.firstPair(in: store.exerciseNames) else { return }
        let na = store.sessions(of: a).count, nb = store.sessions(of: b).count
        lookAlike = na >= nb ? (a, b, na, nb) : (b, a, nb, na)
    }

    /// A routine's name, changed where it's listed: its exercises, its id and its place stay as they are. Saving
    /// under a name another routine has would replace that one, so it's refused.
    private func rename(_ routine: JSON, to text: String) {
        let name = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !name.isEmpty, name != str(routine["name"]) else { return }
        if store.routines.contains(where: { str($0["id"]) != str(routine["id"]) && str($0["name"]).lowercased() == name.lowercased() }) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { nameTaken = name }
            return
        }
        var r = routine
        r["name"] = name
        store.perform(["type": "updateRoutine", "routine": r])
    }

    // a paid part of the app: the paywall in its place once the trial is over (Subscription, 28 Nov)
    var body: some View { Paid { unlocked } }

    @ViewBuilder private var unlocked: some View {
        NavigationStack {
            List {
                // The slim title Friends and Progress have, as the list's first row so it scrolls with the page, as
                // Progress's does. Pinned above the list (24 Nov) it covered the pull-to-refresh spinner: a flick back
                // to the top left an empty gap under the title until the refresh was done, as if the page had stuck.
                Section {
                    HStack { Text("Workouts").font(.system(size: 30, weight: .heavy)).accessibilityAddTraits(.isHeader); Spacer() }
                        .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 0, trailing: 16))
                }
                if let s = store.session {
                    Section {
                        Button { showSession = true } label: { liveCard(s) }.buttonStyle(.plain)
                    }
                    .listRowBackground(Theme.hero)
                }
                // this week, Monday to Sunday, and its bars; planned days to come as dashed outlines (4 Dec)
                Section {
                    WeekHero(plan: store.workoutPlan)
                        .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 10, leading: 24, bottom: 6, trailing: 20))
                }
                if store.workoutPlan != nil, let back = store.backAfterGap {
                    Section {
                        (Text("Good to see you back. ").fontWeight(.semibold).foregroundColor(Theme.walk)
                         + Text("\(back.day == "Today" ? "Today's" : back.day + " was") your first workout in \(back.gap) days. The plan carries on from here, nothing to catch up."))
                            .font(.subheadline)
                    }
                    .listRowBackground(Theme.walk.opacity(0.12))
                }
                // the morning after a day that used a sore spot (4 Dec, design/plan-injury-mockup-v2.html H)
                if let m = morningArea, areaCardHidden != store.today {
                    Section { areaCard(m.area, answered: m.answered) }
                }
                // one Today card: today's workout and one Start, a rest day, done, or the invitation to a plan
                Section {
                    TodayCard(plan: store.workoutPlan, start: { ps in
                        if store.session == nil, let p = store.workoutPlan { store.startPlanSession(ps, plan: p) }
                        showSession = true
                    }, log: { a in planned = a }, run: { _ in runTimer = true }, move: { k in moving = k }, build: { s in buildFrom = s })
                }
                .listRowBackground(Theme.hero)
                Section {
                    HStack(spacing: 10) {
                        Button { showActivity = true } label: { pill("plus", "Log a workout") }
                            .buttonStyle(.borderless).accessibilityLabel("Log a workout you've done")
                        Menu {
                            Button { weights() } label: { Label(store.session == nil ? "Weights session" : "Back to your session", systemImage: "dumbbell.fill") }
                            Button { StartPanel.present(true, $startPicking) } label: { Label("Run, ride, walk or time it", systemImage: "figure.run") }
                        } label: { pill("play.fill", store.workoutPlan == nil ? "Start a workout" : "Something else") }
                        .accessibilityLabel("Start a weights session, run, ride or walk")
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                }
                if let plan = store.workoutPlan {
                    // what goes up today, and why (design/plan-injury-mockup-v2.html I)
                    let rising: [(name: String, why: String, from: Double, to: Double)] = goingUpToday(plan)
                    if !rising.isEmpty {
                        Section {
                            ForEach(rising.indices, id: \.self) { (i: Int) in risingRow(rising[i]) }
                        } header: { head("Going up today") }
                    }
                    if let why = store.easierWeekReason(plan) {
                        Section {
                            Button { askEasier = true } label: { easierRow(why) }.buttonStyle(.plain)
                        } header: { head("Suggested") }
                    }
                    let up: [UpNext] = UpNext.list(plan, store: store)
                    Section {
                        ForEach(up) { (u: UpNext) in upRow(u) }
                        if !plan.sessions.isEmpty && plan.sessions.allSatisfy({ $0.routineId == nil }) { VolumeRows(plan: plan) }
                        NavigationLink { PlanEditor() } label: { Label("Edit your week", systemImage: "slider.horizontal.3") }
                    } header: { head("Coming up") }
                }
                let walked = Steps.shared.today
                if !store.todayWorkouts.isEmpty || walked != nil {
                    Section {
                        if let walked { walkingRow(walked) }
                        ForEach(keyed(store.todayWorkouts)) { entry in
                            let w = entry.item
                            NavigationLink { WorkoutDetail(workout: w, date: store.today) } label: { WorkoutRow(workout: w, date: nil) }
                                .swipeActions { Button(role: .destructive) { store.deleteWorkout(str(w["id"])) } label: { Label("Delete", systemImage: "trash") } }
                        }
                    } header: { head("Today") } footer: {
                        if walked != nil { Text("Walking is counted from your steps and weight. It isn't a workout, so it doesn't add to your workout count, badges or budget. A walk you start or log is a workout.") }
                    }
                }
                bestsSection
                if !store.routines.isEmpty {
                    Section {
                        ForEach(keyed(store.routines)) { entry in
                            let r = entry.item
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(str(r["name"])).font(.body.weight(.semibold))
                                    Text("\(list(r["exercises"]).count) exercises").font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button {
                                    guard store.session == nil else { showSession = true; return }
                                    store.startSession(r); showSession = true
                                } label: {
                                    Image(systemName: "play.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.accent)
                                        .frame(width: 38, height: 38).background(Color(.tertiarySystemFill), in: Circle())
                                }
                                .buttonStyle(.borderless).accessibilityLabel("Start \(str(r["name"]))")
                            }
                            .swipeActions {
                                Button(role: .destructive) { store.deleteRoutine(str(r["id"])) } label: { Label("Delete", systemImage: "trash") }
                                Button { renameText = str(r["name"]); renaming = r } label: { Label("Rename", systemImage: "pencil") }.tint(Theme.accent)
                            }
                            .contextMenu {
                                Button { renameText = str(r["name"]); renaming = r } label: { Label("Rename", systemImage: "pencil") }
                                Button(role: .destructive) { store.deleteRoutine(str(r["id"])) } label: { Label("Delete", systemImage: "trash") }
                            }
                        }
                    } header: { head("Your routines") }
                }
                Section {
                    if let last = store.pastWorkouts.max(by: { $0.date < $1.date }) {
                        NavigationLink { PastWorkoutsView() } label: {
                            moreRow("clock.arrow.circlepath", "Past workouts", "Last: \(Store.when(last.date).capitalizedFirst) · \(str(last.workout["name"]))")
                        }
                    }
                    NavigationLink { ExerciseBrowser() } label: { moreRow("list.bullet", "All exercises", "Your bests and the library") }
                    NavigationLink { HeartSettingsView() } label: { moreRow("heart.fill", "Heart rate", "From Apple Health, a heart strap, your zones") }
                } header: { head("More") }
            }
            .listSectionSpacing(14)
            .navigationTitle("Workouts")
            // (the slim title is the list's first row, in place of the large navigation title)
            .toolbar(.hidden, for: .navigationBar)
            .contentMargins(.top, 0, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            // (25 Nov, "weird hanging in place": the page was held down, with no spinner, until all four were done, the
            // Apple Health ones slow. 4 Dec, the owner's recording: even 0.8 s held down still read as stuck, so now it
            // springs straight back and the page updates as they land)
            .refreshable { Task { @MainActor in await store.sync(); await Steps.shared.refresh(); await HealthSync.tickPlan(); await HealthSync.matchWatch() } }
            // (planned runs and classes a watch saved to Apple Health, ticked off: 25 Nov)
            .task { await Steps.shared.refresh(); await HealthSync.tickPlan(); await HealthSync.matchWatch(); store.moveCycleOn() }
            // an in-order plan moves on past what's been done
            .onAppear { checkNames(); store.moveCycleOn() }
            .confirmationDialog("Are these the same exercise?", isPresented: Binding(get: { lookAlike != nil }, set: { if !$0 { lookAlike = nil } }), titleVisibility: .visible, presenting: lookAlike) { pair in
                Button("Merge into \(pair.keep)") { store.mergeExercise(pair.merge, into: pair.keep); lookAlike = nil; checkNames() }
                Button("Keep them separate") { ExerciseNames.keepApart(pair.keep, pair.merge); lookAlike = nil }
            } message: { pair in
                Text("\(pair.keep) (\(pair.keepCount) workout\(pair.keepCount == 1 ? "" : "s")) and \(pair.merge) (\(pair.mergeCount) workout\(pair.mergeCount == 1 ? "" : "s")). Merging keeps all the history and your best sets under one name.")
            }
            .navigationDestination(isPresented: $showSession) { SessionView() }
            .navigationDestination(isPresented: $showBests) { BestsView() }
            .sheet(item: $buildFrom) { s in PlanBuilder(start: s) }
            .alert("Rename routine", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Routine name", text: $renameText)
                Button("Save") { if let r = renaming { rename(r, to: renameText) }; renaming = nil }
                Button("Cancel", role: .cancel) { renaming = nil }
            }
            .alert("That name's taken", isPresented: Binding(get: { nameTaken != nil }, set: { if !$0 { nameTaken = nil } })) {
                Button("OK", role: .cancel) { nameTaken = nil }
            } message: { Text("You already have a routine called \(nameTaken ?? ""). Pick another name.") }
            .alert("An easier week?", isPresented: $askEasier) {
                Button("Start it this week") { store.takeEasierWeek(true) }
                Button("Not yet", role: .cancel) { store.takeEasierWeek(false) }
            } message: { Text(easierMessage) }
            .sheet(isPresented: $showActivity) { ActivitySheet().presentationDetents([.medium, .large]) }
            .fullScreenCover(isPresented: $runTimer) {
                let p: (week: Int, run: Int, finished: Bool) = store.startRun
                RunTimerView(week: p.week, run: p.run)
            }
            .fullScreenCover(isPresented: $startPicking, onDismiss: {
                guard let p = picked else { return }
                picked = nil
                if p == "time" { timing = true } else { moving = MoveKind(rawValue: p) }
            }) {
                StartPanel { p in picked = p; StartPanel.present(false, $startPicking) }
            }
            .sheet(item: $moving, onDismiss: {
                if toIntervals { toIntervals = false; runTimer = true }
            }) { k in
                MoveView(kind: k, following: k == .run ? followingStart : nil) { toIntervals = true; moving = nil }
                    .presentationDetents([.large]).presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $timing) { TimeItView().presentationDetents([.large]).presentationDragIndicator(.visible) }
            .sheet(item: $planned) { a in
                ActivitySheet(type: a.type, minutes: Double(a.minutes), effort: a.effort, name: a.name).presentationDetents([.medium, .large])
            }
        }
    }

    // MARK: the plan's rules on the page (4 Dec, design/plan-injury-mockup-v2.html H and I)

    /// The sore spot to ask about this morning (yesterday used it), or the one just answered as still sore.
    private var morningArea: (area: SoreArea, answered: Bool)? {
        if let a = store.areaToCheck { return (a, false) }
        guard store.areaChecks[store.today] == "sore", let p = store.workoutPlan else { return nil }
        let y: String = DayKey.shift(store.today, days: -1)
        return p.areas.first { store.usedArea(on: y, $0) }.map { (area: $0, answered: true) }
    }

    private func areaCard(_ area: SoreArea, answered: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(answered ? "Got it: \(area.name) still sore" : "Is your \(area.name) back to usual?").font(.headline)
                    Text(answered ? "Here's what changes" : "After yesterday's workout").font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Button { areaCardHidden = store.today } label: { Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(.secondary).padding(6) }
                    .buttonStyle(.borderless).accessibilityLabel("Hide for today")
            }
            if answered {
                areaStep("1", "Next time, its moves are one set fewer with no weight going up.")
                if store.soreTwice {
                    areaStep("2", "Sore two times running: swap those moves for ones that spare it.")
                    Button("Swap those moves") { store.swapAreaMoves(area); areaCardHidden = store.today }
                        .buttonStyle(.bordered).font(.subheadline.weight(.semibold))
                }
                if store.soreOften { areaStep("!", "Sore a lot these two weeks. Worth getting it looked at by a physio or doctor.") }
            } else {
                HStack(spacing: 10) {
                    Button("Still sore") { store.checkArea(store.today, "sore") }.buttonStyle(.bordered).frame(maxWidth: .infinity)
                    Button("Back to usual") { store.checkArea(store.today, "fine") }.buttonStyle(.borderedProminent).foregroundStyle(Theme.onAccent).frame(maxWidth: .infinity)
                }
                .font(.subheadline.weight(.semibold))
            }
        }
        .padding(.vertical, 4)
    }

    private func areaStep(_ n: String, _ t: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(n).font(.caption.weight(.bold)).foregroundStyle(Theme.accent)
                .frame(width: 20, height: 20).background(Theme.accent.opacity(0.14), in: Circle())
            Text(t).font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Today's plan weights session, not done yet: its moves whose weight goes up.
    private func goingUpToday(_ plan: WorkoutPlan) -> [(name: String, why: String, from: Double, to: Double)] {
        guard store.session == nil, !store.liftedOn(store.today), let ps = plan.session(on: store.today) else { return [] }
        return store.goingUp(ps, plan: plan)
    }

    private func risingRow(_ r: (name: String, why: String, from: Double, to: Double)) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(r.name).font(.body.weight(.medium))
                Text(r.why).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(Fmt.kg(r.from)) → \(Fmt.kg(r.to)) kg").font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.accent)
        }
        .accessibilityElement(children: .combine)
    }

    private func easierRow(_ why: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "leaf.fill").foregroundStyle(Theme.accent)
                .frame(width: 32, height: 32).background(Theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text("An easier week").font(.body.weight(.medium)).foregroundStyle(.primary)
                Text(why).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }

    private var easierMessage: String {
        "This week: half the sets, a little lighter, the same moves. Your body catches up and you come back stronger. Next week it's back to normal."
    }

    /// Your bests, newest first, in a row of tiles; All opens them by kind (26 Nov, design/bests-weekgoal-mockup.html).
    @ViewBuilder private var bestsSection: some View {
        let bests: [BestEntry] = store.bests().values.sorted { (a: BestEntry, b: BestEntry) -> Bool in a.date > b.date }
        if !bests.isEmpty {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(bests) { (b: BestEntry) in
                            NavigationLink { WorkoutDetail(workout: b.workout, date: b.date) } label: { BestTile(entry: b) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            } header: {
                HStack {
                    head("Your bests")
                    Spacer()
                    Button { showBests = true } label: { Text("All").font(.subheadline.weight(.bold)) + Text(" ›").font(.subheadline.weight(.bold)) }
                        .foregroundStyle(Theme.accent).textCase(nil).accessibilityLabel("All your bests")
                }
            }
        }
    }

    /// Start running's next run, when it's in their plan and not finished: the free run offers it.
    private var followingStart: (week: Int, run: Int)? {
        guard store.workoutPlan?.activities.contains(where: { $0.startRunning }) == true else { return nil }
        let p: (week: Int, run: Int, finished: Bool) = store.startRun
        return p.finished ? nil : (p.week, p.run)
    }

    private func head(_ t: String) -> some View {
        Text(t).font(.headline.weight(.heavy)).foregroundStyle(.secondary).textCase(nil)
    }

    /// Log a workout and Something else, side by side: an icon beside its words.
    private func pill(_ symbol: String, _ title: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 13, weight: .bold))
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(Color.primary)
        .frame(maxWidth: .infinity).frame(height: 50)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    /// With a session going, Weights goes back to it rather than starting another.
    private func weights() {
        if store.session == nil { store.startSession(nil) }
        showSession = true
    }

    private func upRow(_ u: UpNext) -> some View {
        HStack(spacing: 12) {
            Image(systemName: u.symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.accent)
                .frame(width: 34, height: 34).background(Theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(u.title).font(.body.weight(.semibold))
                Text(u.sub).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            Text(u.when).font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func moreRow(_ symbol: String, _ title: String, _ sub: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.accent)
                .frame(width: 38, height: 38).background(Color(.tertiarySystemFill), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                Text(sub).font(.footnote).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
            }
        }
    }

    private func liveCard(_ s: LiveSession) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "dumbbell.fill").font(.title2).foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(s.name.isEmpty ? "Gym session" : s.name).font(.headline)
                Text(s.looksForgotten && s.setsDone > 0 ? "Forgot to finish? Tap to wrap it up" : "\(s.setsDone) set\(s.setsDone == 1 ? "" : "s") done · tap to carry on")
                    .font(.footnote).foregroundStyle(s.looksForgotten && s.setsDone > 0 ? Theme.warn : .secondary)
            }
            Spacer()
            Text(Date(timeIntervalSince1970: s.startedAt / 1000), style: .timer)
                .font(.title2.weight(.heavy)).monospacedDigit().foregroundStyle(Theme.accent)
        }
        .padding(.vertical, 6)
    }

    /// Today's walking: the steps Apple Health counted, as calories. Not a workout.
    private func walkingRow(_ steps: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "figure.walk")
                .font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.walk)
                .frame(width: 34, height: 34).background(Theme.walk.opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text("Walking").font(.body.weight(.semibold))
                Text("\(steps.formatted()) steps · from Apple Health").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            Text(Fmt.int(Steps.shared.kcal(on: DayKey.string(Date())))).font(.body.weight(.bold)).monospacedDigit().foregroundStyle(Theme.walk)
        }
    }
}

/// Every past workout, newest first, by the month.
struct PastWorkoutsView: View {
    private var store: Store { Store.shared }

    var body: some View {
        List {
            ForEach(PastMonth.grouped(store.allPastWorkouts)) { m in
                Section {
                    ForEach(m.rows) { p in
                        NavigationLink { WorkoutDetail(workout: p.workout, date: p.date) } label: {
                            WorkoutRow(workout: p.workout, date: p.date, day: DayKey.date(p.date).formatted(.dateTime.weekday(.abbreviated).day()))
                        }
                    }
                } header: {
                    HStack {
                        Text(m.title).textCase(nil)
                        Spacer()
                        Text("\(m.rows.count) workout\(m.rows.count == 1 ? "" : "s") · \(Fmt.int(m.kcal)) kcal").textCase(nil).monospacedDigit()
                    }
                }
            }
        }
        .navigationTitle("Past workouts")
        .navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden)
        .background(Theme.bg)
    }
}

struct PastMonth: Identifiable {
    struct Row: Identifiable { let id: String; let date: String; let workout: JSON }
    let id: String   // 2026-10
    let rows: [Row]
    var kcal: Double { rows.reduce(0) { $0 + (num($1.workout["kcal"]) ?? 0) } }
    /// The month's name, with the year once it isn't this year's.
    var title: String {
        let thisYear = id.prefix(4) == DayKey.string(Date()).prefix(4), date = DayKey.date(id + "-01")
        return thisYear ? date.formatted(.dateTime.month(.wide)) : date.formatted(.dateTime.month(.wide).year())
    }

    static func grouped(_ past: [(date: String, index: Int, workout: JSON)]) -> [PastMonth] {
        let rows = past.sorted { $0.date > $1.date }.map { Row(id: "\($0.date)-\($0.index)", date: $0.date, workout: $0.workout) }
        return Dictionary(grouping: rows) { String($0.date.prefix(7)) }
            .map { PastMonth(id: $0.key, rows: $0.value) }
            .sorted { $0.id > $1.id }
    }
}

struct WorkoutRow: View {
    /// "7:56 /km", or for a ride "20.9 km/h".
    static func pace(km: Double?, minutes: Double, ride: Bool) -> String? {
        guard let k = km, k > 0, minutes > 0 else { return nil }
        return ride ? String(format: "%.1f km/h", k / (minutes / 60)) : RouteMath.pace(minutes * 60 / k) + " /km"
    }

    let workout: JSON
    let date: String?
    var day: String? = nil   // how to show the date, where the month's already said
    var body: some View {
        let lifts = list(workout["lifts"])
        let sets = lifts.reduce(0) { $0 + max(list($1["detail"]).count, Int(num($1["sets"]) ?? 0)) }
        // a mapped run (25 Nov): its route's shape in place of the icon, and its distance and pace
        let route: [RoutePoint]? = RouteStore.has(str(workout["id"])) ? RouteStore.load(str(workout["id"])) : nil
        let km: Double? = num(workout["km"])
        let ride: Bool = str(workout["type"]) == "Cycle"
        let mins: Double = num(workout["minutes"]) ?? 0
        // (one expression: a deferred let assigned in an if is read as view content in a builder; 1.4.57 failed)
        let pace: String? = WorkoutRow.pace(km: km, minutes: mins, ride: ride)
        let when: String? = day ?? date.map { Store.when($0).capitalizedFirst }
        let heart: String? = num(workout["hrAvg"]).map { (b: Double) -> String in "♥ " + String(Int(b)) + " avg" }
        let lifted: String? = lifts.isEmpty ? nil : "\(lifts.count) exercise\(lifts.count == 1 ? "" : "s") · \(sets) sets"
        let parts: [String?] = [when, km.map { String(format: "%.2f km", $0) }, "\(Int(mins)) min", pace, heart,
                                workout["watch"] != nil ? "from your watch" : nil, lifted]
        HStack(spacing: 12) {
            if let route, route.count > 1 {
                RouteThumb(points: route, size: 40)
            } else {
                Image(systemName: Activities.symbol(lifts.isEmpty ? str(workout["type"]) : "Gym weights"))
                    .font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.accent)
                    .frame(width: 34, height: 34).background(Theme.hero, in: Circle())
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(str(workout["name"])).font(.body.weight(.semibold))
                Text(parts.compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            // holding a personal best (26 Nov)
            if Bests.holders.contains(str(workout["id"])) {
                Image(systemName: "medal.fill").font(.subheadline).foregroundStyle(.yellow).accessibilityLabel("A personal best")
            }
            Text(Fmt.int(num(workout["kcal"]) ?? 0)).font(.body.weight(.bold)).monospacedDigit().foregroundStyle(Theme.accent)
        }
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

/// One finished workout: every exercise and set.
struct WorkoutDetail: View {
    let workout: JSON
    let date: String
    @State private var savedRoutine = false
    @State private var sharing = false
    private var store: Store { Store.shared }

    var body: some View {
        let lifts = list(workout["lifts"])
        let route: [RoutePoint] = RouteStore.load(str(workout["id"])) ?? []
        List {
            if route.count > 1 {
                // a mapped run (25 Nov, design/run-route-mockup.html)
                Section { RunRouteCard(workout: workout, points: route) }
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                // done the same way before: every time on it (26 Nov, design/matched-routes-mockup.html)
                if let g = store.routeGroup(for: str(workout["id"])) {
                    Section { RouteHistoryCard(group: g, id: str(workout["id"])) }
                        .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                }
            } else {
                Section {
                    HStack {
                        stat("\(Int(num(workout["minutes"]) ?? 0))", "minutes")
                        stat(Fmt.int(num(workout["kcal"]) ?? 0), "kcal")
                        if lifts.isEmpty, let km = num(workout["km"]) { stat(String(format: "%.2f", km), "km") }
                        else { stat("\(lifts.count)", "exercises") }
                    }
                }
            }
            if lifts.isEmpty && (Overlap.window(workout) != nil || HeartStore.load(str(workout["id"])) != nil) {
                Section { HeartPanel(workout: workout) }
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            if str(workout["kcalFrom"]) == "watch" { Section { WatchKcalNote(workout: workout) } }
            ForEach(keyed(lifts)) { entry in
                let l = entry.item
                Section {
                    let detail = list(l["detail"])
                    if detail.isEmpty {
                        Text("\(Fmt.one(num(l["sets"]) ?? 0)) × \(Fmt.one(num(l["reps"]) ?? 0))\((num(l["kg"]) ?? 0) > 0 ? " @ \(Fmt.one(num(l["kg"]) ?? 0)) kg" : "")")
                    } else {
                        ForEach(detail.indices, id: \.self) { j in
                            HStack {
                                Text("Set \(j + 1)").foregroundStyle(.secondary)
                                Spacer()
                                Text("\(Fmt.one(num(detail[j]["reps"]) ?? 0)) reps").monospacedDigit()
                                if (num(detail[j]["kg"]) ?? 0) > 0 { Text("\(Fmt.one(num(detail[j]["kg"]) ?? 0)) kg").monospacedDigit().frame(width: 70, alignment: .trailing) }
                            }
                        }
                    }
                } header: {
                    NavigationLink { ExerciseDetail(name: str(l["exercise"])) } label: {
                        Text(str(l["exercise"])).font(.headline).foregroundStyle(.primary).textCase(nil)
                    }
                }
            }
            if !lifts.isEmpty {
                Section {
                    Button(savedRoutine ? "Saved as a routine" : "Save as a routine") {
                        store.saveRoutine(name: str(workout["name"]), exercises: lifts.map { ["exercise": $0["exercise"] ?? "", "sets": $0["sets"] ?? 3, "reps": $0["reps"] ?? 8, "kg": $0["kg"] ?? 0] as JSON })
                        savedRoutine = true
                    }
                    .disabled(savedRoutine)
                }
            }
        }
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { sharing = true } label: { Label("Share", systemImage: "square.and.arrow.up") } } }
        .sheet(isPresented: $sharing) { ComposeSheet(preset: ComposeSheet.workoutPost(workout)) }
        .navigationTitle(str(workout["name"]))
        .navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden)
        .background(Theme.bg)
    }

    private func stat(_ v: String, _ label: String) -> some View {
        VStack(spacing: 2) { Text(v).font(.title2.weight(.heavy)).monospacedDigit(); Text(label).font(.caption).foregroundStyle(.secondary) }.frame(maxWidth: .infinity)
    }
}

/// A walk, run or class: type, minutes, effort.
struct ActivitySheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var type: String
    @State private var minutes: Double
    @State private var effort: String
    @State private var name: String
    private var store: Store { Store.shared }

    /// Filled in from the plan when it's a planned run, class or match (25 Nov).
    init(type: String = "Walk", minutes: Double = 30, effort: String = "moderate", name: String = "") {
        _type = State(initialValue: type); _minutes = State(initialValue: minutes)
        _effort = State(initialValue: effort); _name = State(initialValue: name)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ScrollViewReader { (proxy: ScrollViewProxy) in
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Activities.all.filter { !$0.lifting }, id: \.name) { a in
                                    Button { type = a.name } label: {
                                        Label(a.name, systemImage: Activities.symbol(a.name)).font(.subheadline.weight(.bold))
                                            .padding(.horizontal, 12).padding(.vertical, 9)
                                            .background(type == a.name ? Theme.accent : Color(.tertiarySystemFill), in: Capsule())
                                            .foregroundStyle(type == a.name ? Theme.onAccent : Color.primary)
                                    }
                                    .buttonStyle(.plain)
                                    .id(a.name)
                                }
                            }
                            .padding(.vertical, 10)
                        }
                        // 24 Nov: inside the row's own insets the chips were cut off at both sides, Walk's icon gone. The
                        // strip now runs the card's full width, starting and ending 16 points in.
                        .contentMargins(.horizontal, 16, for: .scrollContent)
                        // a planned swim or class, filled in, is brought into view rather than left off the side
                        .onAppear { if type != "Walk" { proxy.scrollTo(type, anchor: .center) } }
                    }
                    .listRowInsets(EdgeInsets())
                }
                Section("How long") {
                    Stepper("\(Int(minutes)) minutes", value: $minutes, in: 5...300, step: 5)
                    Picker("Effort", selection: $effort) {
                        Text("Easy").tag("easy"); Text("Moderate").tag("moderate"); Text("Hard").tag("hard")
                    }
                    .pickerStyle(.segmented)
                }
                Section { TextField("Name it (optional)", text: $name) } footer: {
                    Text("About \(Fmt.int(store.burn(type, minutes: minutes, effort: effort))) kcal. An estimate, like every tracker's.")
                }
            }
            .keyboardDone()
            .navigationTitle("Log an activity")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add") { store.logActivity(type: type, name: name.trimmingCharacters(in: .whitespaces), minutes: minutes, effort: effort); dismiss() }
                        .fontWeight(.bold)
                }
            }
        }
    }
}

/// A pull to refresh's work, waited for at most this long: then the page goes back up, and the work carries on
/// behind it. Waited for in full, a slow Apple Health read left the page hanging pulled down.
@MainActor func briefly(upTo seconds: Double = 0.8, _ work: @escaping @MainActor () async -> Void) async {
    let job = Task { @MainActor in await work() }
    await withTaskGroup(of: Void.self) { group in
        group.addTask { await job.value }
        group.addTask { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
        _ = await group.next()
        group.cancelAll()
    }
}
