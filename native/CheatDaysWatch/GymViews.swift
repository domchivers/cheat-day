import SwiftUI
import WatchKit

/// Gym (4 Dec, design/watch-app-v5-mockup.html screen 2): today's routine from the plan first, the routines, the
/// plan's other days, and an empty session. The session itself is the phone's: the watch shows it and sends each tap.
struct GymView: View {
    @EnvironmentObject var model: WatchModel
    @State private var problem: String?
    @State private var loading = false
    @State private var starting: String?

    var body: some View {
        let theme = WatchTheme(c: model.today.colours)
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if let live = model.gym?.live {
                    Button { model.path.append(.gymLive) } label: {
                        GymRow(symbol: "dumbbell.fill", name: live.name, line: "Going · \(live.setsDone) set\(live.setsDone == 1 ? "" : "s") done", lead: true, theme: theme)
                            .padding(.horizontal, 9)
                            .background(theme.hero, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                } else {
                    VStack(spacing: 0) {
                        ForEach(model.gym?.starts ?? []) { (st: WatchGym.Start) in
                            Button { start(st.id) } label: {
                                GymRow(symbol: "dumbbell.fill", name: st.name, line: st.line, lead: st.today, theme: theme)
                            }
                            .buttonStyle(.plain).disabled(starting != nil)
                            Divider().opacity(0.4)
                        }
                        Button { start("empty") } label: {
                            GymRow(symbol: "plus", name: "Empty session", line: "Add as you go", lead: false, theme: theme)
                        }
                        .buttonStyle(.plain).disabled(starting != nil)
                    }
                    .padding(.horizontal, 9)
                    .background(WatchTheme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                if loading && model.gym == nil { ProgressView().frame(maxWidth: .infinity) }
                if starting != nil { Text("Starting…").font(.footnote).foregroundStyle(.secondary) }
                if let problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("Gym")
        .task {
            loading = true
            problem = await model.loadGym()
            loading = false
        }
    }

    private func start(_ id: String) {
        starting = id
        problem = nil
        Task {
            if let why = await model.gymDo(WatchGymAction(kind: .start, start: id)) {
                problem = why
            } else if model.gym?.live != nil {
                model.path.append(.gymLive)
            }
            starting = nil
        }
    }
}

/// A way to start: the icon in a circle, its name, a line under it, and an arrow on today's.
struct GymRow: View {
    let symbol: String, name: String, line: String
    let lead: Bool
    let theme: WatchTheme
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                .frame(width: 28, height: 28).background(Color.white.opacity(0.1), in: Circle())
            VStack(alignment: .leading, spacing: 0) {
                Text(name).font(.footnote.weight(.heavy)).lineLimit(1)
                Text(line).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 2)
            if lead {
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .heavy)).foregroundStyle(theme.onAccent)
                    .frame(width: 22, height: 22).background(theme.accent, in: Circle())
            }
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
    }
}

/// The session under way: the next set (screen 3), the rest between sets (screen 4), and Finish.
struct LiveGymView: View {
    @EnvironmentObject var model: WatchModel
    @ObservedObject private var engine: WorkoutEngine = WorkoutEngine.shared
    @State private var problem: String?
    @State private var note: String?
    @State private var busy = false
    @State private var asking = false
    @State private var saved: String?
    /// A rest ended here, early: the set shows without waiting for the phone.
    @State private var skipped: Double?

    var body: some View {
        let theme = WatchTheme(c: model.today.colours)
        Group {
            if let saved {
                SavedView(symbol: "dumbbell.fill", text: saved, theme: theme) { model.path = [] }
            } else if let live = model.gym?.live {
                TimelineView(.periodic(from: .now, by: 1)) { (ctx: TimelineViewDefaultContext) in
                    page(live, now: ctx.date, theme: theme)
                }
                .navigationTitle(live.name)
                .task(id: live.restUntil) { await restTaps(live.restUntil) }
            } else {
                VStack(spacing: 8) {
                    Text("No session going.").font(.footnote).foregroundStyle(.secondary)
                    Button("Back") { model.path = [.gym] }
                }
            }
        }
        .overlay(alignment: .top) {
            if let note {
                Text(note).font(.system(size: 12, weight: .heavy)).foregroundStyle(theme.onAccent)
                    .padding(.horizontal, 10).padding(.vertical, 5).background(theme.accent, in: Capsule())
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .confirmationDialog("Finish the workout?", isPresented: $asking) {
            Button("Finish and save") { if let l = model.gym?.live { finish(l) } }
            Button("Discard", role: .destructive) { if let l = model.gym?.live { discard(l) } }
            Button("Keep going", role: .cancel) {}
        }
        .task {
            // the watch's own workout: heart rate and calories, and the app stays up with the wrist down
            if !engine.running { if let why = await engine.begin("gym") { problem = why } }
        }
    }

    @ViewBuilder
    private func page(_ live: WatchGym.Live, now: Date, theme: WatchTheme) -> some View {
        let ms: Double = now.timeIntervalSince1970 * 1000
        let resting: Bool = (live.restUntil ?? 0) > ms && skipped != live.restUntil
        if resting, let until = live.restUntil {
            RestView(until: until, total: Double(model.gym?.restSeconds ?? 90), next: nextLine(live), now: now, theme: theme, busy: busy,
                     change: { (d: Double) in act(WatchGymAction(kind: .rest, startedAt: live.startedAt, seconds: d)) },
                     skip: { skipped = until; act(WatchGymAction(kind: .skipRest, startedAt: live.startedAt)) })
        } else if let n = live.next {
            SetView(live: live, lift: n.lift, set: n.set, theme: theme, busy: busy, problem: problem,
                    done: { (kg: Double, reps: Double) in
                        WKInterfaceDevice.current().play(.success)
                        act(WatchGymAction(kind: .tick, startedAt: live.startedAt, lift: n.lift, set: n.set, kg: kg, reps: reps))
                    },
                    add: { model.path.append(.addExercise) },
                    finish: { asking = true })
        } else {
            AllDoneView(live: live, theme: theme, busy: busy, problem: problem,
                        add: { model.path.append(.addExercise) }, finish: { finish(live) }, discard: { asking = true })
        }
    }

    /// "bench press 60 × 8": the set after the rest.
    private func nextLine(_ live: WatchGym.Live) -> String {
        guard let n = live.next else { return "finish" }
        let l: WatchGym.Lift = live.lifts[n.lift], s: WatchGym.LiftSet = l.sets[n.set]
        return "\(l.name.lowercased()) " + (s.kg > 0 ? "\(Weight.text(s.kg)) × \(Int(s.reps))" : "\(Int(s.reps)) reps")
    }

    /// A tap on the wrist at 10 seconds left and at the end.
    private func restTaps(_ until: Double?) async {
        guard let until else { return }
        let left: Double = until / 1000 - Date().timeIntervalSince1970
        if left > 10 {
            try? await Task.sleep(for: .seconds(left - 10))
            if Task.isCancelled { return }
            WKInterfaceDevice.current().play(.directionUp)
        }
        let end: Double = until / 1000 - Date().timeIntervalSince1970
        if end > 0 { try? await Task.sleep(for: .seconds(end)) }
        if Task.isCancelled || skipped == until { return }
        WKInterfaceDevice.current().play(.notification)
    }

    private func act(_ a: WatchGymAction) {
        busy = true
        Task {
            problem = await model.gymDo(a)
            if problem == nil, let n = model.gym?.note {
                model.gym?.note = nil
                withAnimation { note = n }
                Task { try? await Task.sleep(for: .seconds(3)); withAnimation { note = nil } }
            }
            busy = false
        }
    }

    /// Saved on the phone first, with what the watch measured; then the watch's workout goes to Health.
    private func finish(_ live: WatchGym.Live) {
        busy = true
        Task {
            let mine: Bool = engine.running && engine.kind == "gym"
            let a = WatchGymAction(kind: .finish, startedAt: live.startedAt, kcal: mine ? engine.kcal : nil, heart: mine ? engine.beats : nil)
            if let why = await model.gymDo(a) { problem = why; busy = false; return }
            if mine { _ = await engine.finish() }
            WKInterfaceDevice.current().play(.success)
            saved = model.gym?.note ?? "Saved to Workouts"
            model.gym?.note = nil
            busy = false
        }
    }

    private func discard(_ live: WatchGym.Live) {
        busy = true
        Task {
            if let why = await model.gymDo(WatchGymAction(kind: .discard, startedAt: live.startedAt)) { problem = why; busy = false; return }
            if engine.kind == "gym" { engine.discard() }
            busy = false
            model.path = []
        }
    }
}

/// A set (screen 3): last time's weight and reps filled in; tap one and the crown changes it. Done logs it.
struct SetView: View {
    let live: WatchGym.Live
    let lift: Int, set: Int
    let theme: WatchTheme
    let busy: Bool
    let problem: String?
    let done: (Double, Double) -> Void
    let add: () -> Void
    let finish: () -> Void
    @State private var kg: Double = 0
    @State private var reps: Double = 0
    @State private var editing: Field = .kg
    @FocusState private var focused: Bool
    enum Field { case kg, reps }

    var body: some View {
        let l: WatchGym.Lift = live.lifts[lift]
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(l.name.uppercased()) · SET \(set + 1) OF \(l.sets.count)")
                    .font(.system(size: 11, weight: .heavy)).foregroundStyle(theme.accent).lineLimit(2)
                HStack(spacing: 6) {
                    box(Weight.text(kg), "kg", .kg)
                    box("\(Int(reps.rounded()))", "reps", .reps)
                }
                .focusable(true)
                .focused($focused)
                .digitalCrownRotation(editing == .kg ? $kg : $reps, from: 0, through: editing == .kg ? 500 : 100,
                                      by: editing == .kg ? l.step : 1, sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
                if let aim = l.aim {
                    Text(aim).font(.system(size: 10, weight: .bold)).foregroundStyle(.green).lineLimit(2)
                } else {
                    Text(lastLine(l)).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary).lineLimit(2)
                }
                Button { done(Weight.snap(kg), max(1, reps.rounded())) } label: {
                    Text("Done").font(.headline.weight(.heavy)).foregroundStyle(theme.onAccent)
                        .frame(maxWidth: .infinity).frame(height: 40)
                        .background(theme.accent.opacity(busy ? 0.5 : 1), in: Capsule())
                }
                .buttonStyle(.plain).disabled(busy)
                if let problem { Text(problem).font(.system(size: 11)).foregroundStyle(.secondary) }
                HStack(spacing: 6) {
                    small("plus", "Add", action: add)
                    small("flag.checkered", "Finish", action: finish)
                }
                .padding(.top, 2)
            }
        }
        .onAppear { fill(); focused = true }
        .onChange(of: "\(live.startedAt)-\(lift)-\(set)") { _, _ in fill() }
    }

    private func fill() {
        let s: WatchGym.LiftSet = live.lifts[lift].sets[set]
        kg = s.kg; reps = s.reps > 0 ? s.reps : 8
        editing = .kg
    }

    /// "Last time 57.5 × 8 · best 62.5 × 6"
    private func lastLine(_ l: WatchGym.Lift) -> String {
        var parts: [String] = []
        if set < l.last.count, !l.last[set].isEmpty { parts.append("Last time \(l.last[set])") }
        if !l.best.isEmpty { parts.append("best \(l.best)") }
        return parts.isEmpty ? "New exercise" : parts.joined(separator: " · ")
    }

    private func box(_ value: String, _ label: String, _ field: Field) -> some View {
        VStack(spacing: 0) {
            Text(value).font(.system(size: 30, weight: .heavy, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).frame(height: 62)
        .background(WatchTheme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(editing == field ? theme.accent : .clear, lineWidth: 2))
        .contentShape(Rectangle())
        .onTapGesture { editing = field; focused = true }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func small(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(label, systemImage: symbol).font(.system(size: 12, weight: .semibold))
                .frame(maxWidth: .infinity).frame(height: 32)
                .background(WatchTheme.card, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// The rest (screen 4): the ring counting down, what's next, and −15, +15, Skip.
struct RestView: View {
    let until: Double
    let total: Double
    let next: String
    let now: Date
    let theme: WatchTheme
    let busy: Bool
    let change: (Double) -> Void
    let skip: () -> Void

    var body: some View {
        let left: Double = max(0, until / 1000 - now.timeIntervalSince1970)
        let whole: Double = max(total, left, 1)
        // (4 Dec) the ring as big as the screen leaves room for, so the buttons fit on a 40 mm too
        GeometryReader { (g: GeometryProxy) in
        let ring: CGFloat = max(70, min(104, g.size.height - 64))
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(theme.track, lineWidth: 9)
                Circle().trim(from: 0, to: min(1, left / whole))
                    .stroke(theme.accent, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text(Clock.text(left.rounded(.up))).font(.system(size: ring * 0.29, weight: .heavy, design: .rounded)).monospacedDigit()
                    Text("of \(Clock.text(total))").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                }
            }
            .frame(width: ring, height: ring)
            Text("Next: \(next)").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: 5) {
                pill("−15") { change(-15) }
                pill("+15") { change(15) }
                pill("Skip", action: skip)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Rest, \(Int(left.rounded(.up))) seconds left")
    }

    private func pill(_ text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(.system(size: 13, weight: .heavy)).frame(maxWidth: .infinity).frame(height: 32)
                .background(WatchTheme.card, in: Capsule())
        }
        .buttonStyle(.plain).disabled(busy)
    }
}

/// Every set done: what it came to, Finish, or one more exercise.
struct AllDoneView: View {
    let live: WatchGym.Live
    let theme: WatchTheme
    let busy: Bool
    let problem: String?
    let add: () -> Void
    let finish: () -> Void
    let discard: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("ALL SETS DONE").font(.system(size: 11, weight: .heavy)).foregroundStyle(theme.accent)
                HStack {
                    stat("\(live.setsDone)", "sets")
                    Spacer()
                    stat(Num.int(live.volume), "kg lifted")
                }
                .padding(10)
                .background(theme.hero, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                Button(action: finish) {
                    Text("Finish and save").font(.headline.weight(.heavy)).foregroundStyle(theme.onAccent)
                        .frame(maxWidth: .infinity).frame(height: 40)
                        .background(theme.accent.opacity(busy ? 0.5 : 1), in: Capsule())
                }
                .buttonStyle(.plain).disabled(busy)
                if let problem { Text(problem).font(.system(size: 11)).foregroundStyle(.secondary) }
                Button(action: add) {
                    Label("Add an exercise", systemImage: "plus").font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity).frame(height: 34).background(WatchTheme.card, in: Capsule())
                }
                .buttonStyle(.plain)
                Button("Discard", role: .destructive, action: discard).font(.footnote).buttonStyle(.plain).frame(maxWidth: .infinity)
            }
        }
    }

    private func stat(_ v: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(v).font(.system(size: 22, weight: .heavy, design: .rounded)).monospacedDigit()
            Text(label).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
        }
    }
}

/// An exercise for the session, from the ones done lately.
struct AddExerciseView: View {
    @EnvironmentObject var model: WatchModel
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        List {
            if let problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
            ForEach(model.gym?.recent ?? [], id: \.self) { (name: String) in
                Button { add(name) } label: { Text(name).font(.footnote.weight(.semibold)) }.disabled(busy)
            }
        }
        .navigationTitle("Add")
        .task { if (model.gym?.recent ?? []).isEmpty { problem = await model.loadGym() } }
    }

    private func add(_ name: String) {
        guard let live = model.gym?.live else { return }
        busy = true
        Task {
            problem = await model.gymDo(WatchGymAction(kind: .add, startedAt: live.startedAt, exercise: name))
            busy = false
            if problem == nil, !model.path.isEmpty { model.path.removeLast() }
        }
    }
}

/// Done: a tick, what was saved, and back to Today.
struct SavedView: View {
    let symbol: String
    let text: String
    let theme: WatchTheme
    let close: () -> Void
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark").font(.system(size: 20, weight: .heavy)).foregroundStyle(theme.onAccent)
                .frame(width: 44, height: 44).background(theme.accent, in: Circle())
            Text(text).font(.footnote.weight(.semibold)).multilineTextAlignment(.center)
            Button("Done", action: close).buttonStyle(.borderedProminent).tint(theme.accent).foregroundStyle(theme.onAccent)
        }
        .navigationBarBackButtonHidden(true)
        .accessibilityLabel(text)
    }
}

/// Weights as the phone writes them: 60, 57.5, 22.25.
enum Weight {
    static func snap(_ kg: Double) -> Double { max(0, (kg * 4).rounded() / 4) }
    static func text(_ kg: Double) -> String {
        let v: Double = snap(kg)
        if v == v.rounded() { return String(Int(v)) }
        return String(format: v * 2 == (v * 2).rounded() ? "%.1f" : "%.2f", v)
    }
}
