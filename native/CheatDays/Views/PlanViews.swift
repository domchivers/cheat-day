import SwiftUI

/// Sets done this week against what the plan has, for each muscle, counted the plan's way (4 Dec): 1 for the
/// muscle a move mainly trains, half for each helper.
struct VolumeRows: View {
    let plan: WorkoutPlan
    private var store: Store { Store.shared }

    private func sets(_ v: Double) -> String { v.rounded() == v ? Fmt.int(v) : String(format: "%.1f", v) }

    var body: some View {
        let planned: [String: Double] = MuscleWork.volume(plan.sessions.map { store.moves(of: $0) })
        let done: [String: Double] = store.workThisWeek
        let groups: [String] = MuscleWork.shown.filter { (planned[$0] ?? 0) > 0 }
        VStack(alignment: .leading, spacing: 8) {
            Eyebrow(text: "Hard sets this week")
            ForEach(groups, id: \.self) { (g: String) in
                let p: Double = planned[g] ?? 0, d: Double = done[g] ?? 0
                VStack(spacing: 3) {
                    HStack {
                        Text(g).font(.footnote)
                        Spacer()
                        Text("\(sets(d)) / \(sets(p))").font(.footnote.weight(.bold)).monospacedDigit().foregroundStyle(d >= p ? Color.green : .secondary)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.track)
                            Capsule().fill(d >= p ? Color.green : Theme.accent).frame(width: geo.size.width * min(1, d / max(1, p)))
                        }
                    }
                    .frame(height: 5)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// Edit the week: drag days into a new order, open a day to swap moves, change sets and reps.
struct PlanEditor: View {
    @State private var plan: WorkoutPlan
    @State private var building = false
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss
    private var store: Store { Store.shared }

    init() {
        _plan = State(initialValue: Store.shared.workoutPlan ?? WorkoutPlan(goal: "muscle", experience: "some", kit: "gym", minutes: 60, focus: [], start: WorkoutPlan.monday(Store.shared.today), sessions: []))
    }

    var body: some View {
        List {
            if plan.inOrder { orderSection }
            if !plan.activities.isEmpty {
                // runs, classes and matches (25 Nov): their days and times are changed in the plan builder
                Section {
                    ForEach(plan.activities) { a in
                        HStack(spacing: 12) {
                            Image(systemName: a.symbol).font(.headline).foregroundStyle(Theme.accent).frame(width: 40, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(a.label).font(.headline)
                                Text(plan.inOrder ? a.line : "\(a.dayNames) · \(a.line)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { (idx: IndexSet) in
                        let ids: [String] = idx.map { plan.activities[$0].id }
                        plan.activities.remove(atOffsets: idx)
                        // in order, it comes out of the cycle too
                        if plan.inOrder {
                            plan.order.removeAll { ids.contains($0) }
                            plan.at = min(plan.at, max(0, plan.order.count - 1))
                        }
                    }
                } header: {
                    Text("Also in your week")
                }
            }
            if !plan.sessions.isEmpty { liftSections }
            Section {
                Button { building = true } label: { Label(ownRoutines ? "Change which routines, and when" : "Change what's in your week", systemImage: "wand.and.stars") }
                Button(role: .destructive) { confirmDelete = true } label: { Label("Stop using a plan", systemImage: "trash") }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.bg)
        .navigationTitle("Your week")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
        .onChange(of: plan) { _, now in if !now.sessions.isEmpty || !now.activities.isEmpty { store.saveWorkoutPlan(now) } }
        .sheet(isPresented: $building, onDismiss: { if let p = store.workoutPlan { plan = p } }) { PlanBuilder(start: ownRoutines ? .routines : .start) }
        .confirmationDialog("Stop using this plan? Your logged workouts stay.", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Stop using it", role: .destructive) { store.saveWorkoutPlan(nil); dismiss() }
        }
    }

    /// Their own routines on days or in order: nothing of the plan's own to progress, so no block.
    private var ownRoutines: Bool { !plan.sessions.isEmpty && plan.sessions.allSatisfy { $0.routineId != nil } }

    /// An in-order plan's cycle, the one up now marked; skipping on moves it along.
    private var orderSection: some View {
        let at: Int = ((plan.at % max(1, plan.order.count)) + plan.order.count) % max(1, plan.order.count)
        return Section {
            ForEach(plan.order.indices, id: \.self) { (i: Int) in
                HStack(spacing: 12) {
                    Text("\(i + 1)").font(.footnote.weight(.semibold)).foregroundStyle(i == at ? Theme.onAccent : .secondary)
                        .frame(width: 24, height: 24).background(i == at ? Theme.accent : Color(.tertiarySystemFill), in: Circle())
                    Text(plan.label(of: plan.order[i])).foregroundStyle(plan.order[i] == "rest" ? .secondary : .primary)
                    Spacer()
                    if i == at { Text("Up now").font(.footnote).foregroundStyle(Theme.accent) }
                }
            }
            .onMove { (from: IndexSet, to: Int) in
                let cur: String? = plan.current
                plan.order.move(fromOffsets: from, toOffset: to)
                if let cur, let k = plan.order.firstIndex(of: cur) { plan.at = k }
            }
        } header: {
            Text("In order")
        } footer: {
            Text("Train when you can. Today always shows the one up now, so a missed day never throws the order out. Tap Edit to drag them.")
        }
    }

    /// The weights (or Strong and steady) days, and the block they repeat in.
    @ViewBuilder private var liftSections: some View {
            Section {
                ForEach(plan.sessions) { s in
                    NavigationLink { PlanDayEditor(plan: $plan, id: s.id) } label: {
                        HStack(alignment: .top, spacing: 12) {
                            if !plan.inOrder {
                                Text(Calendar.current.shortWeekdaySymbols[s.weekday]).font(.subheadline.weight(.heavy)).foregroundStyle(Theme.accent).frame(width: 40, alignment: .leading)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.name).font(.headline)
                                Text(store.moves(of: s).map(\.exercise).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                    }
                }
                .onMove { from, to in
                    guard !plan.inOrder else { return }
                    let days = plan.sessions.map(\.weekday)
                    plan.sessions.move(fromOffsets: from, toOffset: to)
                    for i in plan.sessions.indices { plan.sessions[i].weekday = days[i] }   // the days stay put; the sessions swap
                }
            } header: {
                Text(plan.inOrder ? "The workouts" : "Tap Edit to drag sessions to other days")
            } footer: {
                if !ownRoutines { Text(plan.goal == "steady" ? Training.steadyNote : Training.note(plan.experience)) }
            }
            if !ownRoutines { blockSection }
    }

    private var blockSection: some View {
            Section {
                Stepper("Block: \(plan.weeks) weeks", value: $plan.weeks, in: 4...12)
                Button("Start again from week 1") { plan.start = WorkoutPlan.monday(store.today) }
            } footer: {
                Text("You're in week \(plan.week(on: store.today)). The last week of each block is easier: about half the sets at 90% of the weight, so you recover and come back stronger.")
            }
    }
}

/// One day of the plan: its name and weekday, and each move with a swap menu, sets and rep range.
struct PlanDayEditor: View {
    @Binding var plan: WorkoutPlan
    let id: String
    @State private var picking = false

    private var index: Int? { plan.sessions.firstIndex { $0.id == id } }
    private var store: Store { Store.shared }

    var body: some View {
        List {
            if let i = index, plan.sessions[i].routineId != nil {
                // one of their own routines: it's changed as the routine, when they train it, so the two never drift apart
                Section {
                    if !plan.inOrder {
                        Picker("Day", selection: Binding(get: { plan.sessions[i].weekday }, set: { setDay($0) })) {
                            ForEach([1, 2, 3, 4, 5, 6, 0], id: \.self) { d in Text(Calendar.current.weekdaySymbols[d]).tag(d) }
                        }
                    }
                    ForEach(store.moves(of: plan.sessions[i])) { (m: PlanMove) in
                        HStack { Text(m.exercise); Spacer(); Text("\(m.sets) × \(m.low)").foregroundStyle(.secondary).monospacedDigit() }
                    }
                } header: {
                    Text("Your routine")
                } footer: {
                    Text("This is your \(plan.sessions[i].name) routine, exactly as it is. Change it as you train: when you finish, the app offers to save the changes to it, and the plan follows.")
                }
            } else if let i = index {
                Section {
                    TextField("Name", text: $plan.sessions[i].name).font(.headline)
                    if !plan.inOrder {
                        Picker("Day", selection: Binding(get: { plan.sessions[i].weekday }, set: { setDay($0) })) {
                            ForEach([1, 2, 3, 4, 5, 6, 0], id: \.self) { d in Text(Calendar.current.weekdaySymbols[d]).tag(d) }
                        }
                    }
                }
                Section {
                    ForEach($plan.sessions[i].moves) { $m in moveRow($m) }
                        .onDelete { plan.sessions[i].moves.remove(atOffsets: $0) }
                        .onMove { plan.sessions[i].moves.move(fromOffsets: $0, toOffset: $1) }
                    Button { picking = true } label: { Label("Add an exercise", systemImage: "plus.circle.fill") }
                } header: {
                    Text("Exercises")
                } footer: {
                    Text("Work in the rep range at one weight. When every set reaches the top, the app moves the weight up next time.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.bg)
        .keyboardDone()
        .navigationTitle(index.map { plan.sessions[$0].name } ?? "Day")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
        .sheet(isPresented: $picking) {
            ExercisePicker(inSession: Set(index.map { plan.sessions[$0].moves.map { $0.exercise.lowercased() } } ?? [])) { picked in
                guard let i = index else { return }
                let r = WorkoutPlanner.ranges(goal: plan.goal, compound: false)
                plan.sessions[i].moves += picked.map { PlanMove(exercise: $0.name, sets: 3, low: r.0, high: r.1) }
            }
        }
    }

    private func moveRow(_ m: Binding<PlanMove>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(m.wrappedValue.exercise).font(.headline)
                Spacer()
                let alts = alternatives(m.wrappedValue.exercise)
                if !alts.isEmpty {
                    Menu {
                        ForEach(alts, id: \.self) { a in Button(a) { m.wrappedValue.exercise = a } }
                    } label: {
                        Label("Swap", systemImage: "arrow.left.arrow.right").font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.borderless)
                }
            }
            if plan.goal == "steady", let how = Training.how(m.wrappedValue.exercise, kit: plan.kit) {
                Text(how).font(.footnote).foregroundStyle(.secondary)
            }
            Stepper("\(m.wrappedValue.sets) sets", value: m.sets, in: 1...8).font(.subheadline)
            Stepper("\(m.wrappedValue.low)–\(m.wrappedValue.high) reps", onIncrement: {
                if m.wrappedValue.high < 30 { m.wrappedValue.low += 1; m.wrappedValue.high += 1 }
            }, onDecrement: {
                if m.wrappedValue.low > 1 { m.wrappedValue.low -= 1; m.wrappedValue.high -= 1 }
            }).font(.subheadline)
        }
        .padding(.vertical, 4)
    }

    /// Other moves for the same muscle.
    private func alternatives(_ name: String) -> [String] {
        guard let g = Muscles.group(name), let all = ExerciseLibrary.groups.first(where: { $0.0 == g })?.1 else { return [] }
        return all.filter { $0.lowercased() != name.lowercased() }
    }

    /// Moving a day onto one that's taken swaps the two.
    private func setDay(_ d: Int) {
        guard let i = index else { return }
        let old = plan.sessions[i].weekday
        if let j = plan.sessions.firstIndex(where: { $0.weekday == d && $0.id != id }) { plan.sessions[j].weekday = old }
        plan.sessions[i].weekday = d
        plan.sort()
    }
}
