import SwiftUI

/// New plan (4 Dec, design/new-plan-flow-mockup.html and own-routines-plan-mockup.html): how to start (made for
/// you, your own routines, or a ready one), then one question a screen (what it's for, what you enjoy, which days,
/// how long, how active now; where you lift, only with weights), then the whole week to change before you start.
/// Your own routines go on days, or in the order you do them, with no questions.
struct PlanBuilder: View {
    enum Step: Int { case start, goal, enjoy, days, time, level, kit, week, routines, ready, sore, area, flags, checked }

    @Environment(\.dismiss) private var dismiss
    @State private var step: Step
    @State private var trail: [Step] = []
    @State private var how: String = "make"            // make, own, ready
    @State private var a = PlanAnswers()
    @State private var draft: WorkoutPlan?
    @State private var editing: PlanDayEdit?
    @State private var naming = false
    @State private var ownText = ""
    @State private var more = false
    // your own routines: on days (routine id → days) or in order (routine ids, "rest" for a rest day)
    @State private var ownMode = "days"
    @State private var placed: [String: Set<Int>] = [:]
    @State private var cycle: [String] = []
    @State private var loaded = false
    // sore spots (4 Dec, design/plan-injury-mockup-v2.html): which one is being asked about, and the warning signs ticked
    @State private var areaIdx = 0
    @State private var idxTrail: [Int] = []
    @State private var ticks: [String: Set<String>] = [:]
    @State private var showAdjusted = false
    private var store: Store { Store.shared }

    init(start: Step = .start) { _step = State(initialValue: start) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    stepView
                }
                .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 30)
            }
            .background(Theme.bg.ignoresSafeArea())
            .safeAreaInset(edge: .top, spacing: 0) { progress }
            .safeAreaInset(edge: .bottom) { bottom }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .sheet(item: $editing) { e in daySheet(e) }
            .sheet(isPresented: $more) { moreSheet }
            .alert("What is it?", isPresented: $naming) {
                TextField("Football, gardening, boxing…", text: $ownText)
                Button("Add") { addOwn() }
                Button("Cancel", role: .cancel) { }
            }
            .onAppear { if !loaded { prefill(); loaded = true } }
        }
    }

    @ViewBuilder private var stepView: some View {
        switch step {
        case .start: startStep
        case .goal: goalStep
        case .enjoy: enjoyStep
        case .days: daysStep
        case .time: timeStep
        case .level: levelStep
        case .kit: kitStep
        case .week: weekStep
        case .routines: routinesStep
        case .ready: readyStep
        case .sore: soreStep
        case .area: areaStep
        case .flags: flagsStep
        case .checked: checkedStep
        }
    }

    private var title: String {
        switch step {
        case .week: return "Your week"
        case .routines: return "Your routines"
        default: return "New plan"
        }
    }

    /// Which of the five questions this is, or nil off them.
    private var questionNumber: Int? {
        switch step {
        case .goal: return 1
        case .enjoy: return 2
        case .days: return 3
        case .time: return 4
        case .level, .kit: return 5
        case .sore, .area, .flags, .checked: return 6
        default: return nil
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            if trail.isEmpty { Button("Cancel") { dismiss() } }
            else { Button { back() } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Back") }
        }
        ToolbarItem(placement: .primaryAction) {
            if let n = questionNumber { Text(step == .kit ? "Weights" : "\(n) of 6").font(.subheadline).foregroundStyle(.secondary) }
        }
    }

    @ViewBuilder private var progress: some View {
        if let n = questionNumber {
            HStack(spacing: 4) {
                ForEach(1...6, id: \.self) { i in
                    Capsule().fill(i <= n ? Theme.accent : Color(.tertiarySystemFill)).frame(height: 3)
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 6)
            .background(Theme.bg)
            .accessibilityElement(children: .ignore).accessibilityLabel("Question \(n) of 6")
        }
    }

    private func go(_ s: Step) { withAnimation(.snappy) { trail.append(step); idxTrail.append(areaIdx); step = s } }
    private func back() { withAnimation(.snappy) { if let s = trail.popLast() { step = s; if let i = idxTrail.popLast() { areaIdx = i } } } }

    // MARK: the pieces each screen is made of

    private func head(_ t: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(t).font(.title.weight(.bold)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Text(sub).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 20)
    }

    private func label(_ t: String, trailing: String = "") -> some View {
        HStack {
            Text(t.uppercased()).font(.footnote.weight(.medium)).foregroundStyle(.secondary)
            Spacer()
            if !trailing.isEmpty { Text(trailing).font(.footnote).foregroundStyle(Theme.accent) }
        }
        .padding(.horizontal, 16).padding(.top, 22).padding(.bottom, 8)
    }

    /// A tinted square with a symbol, as a row's icon.
    private func icon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.accent)
            .frame(width: 32, height: 32).background(Theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    /// One row of a grouped list, with a checkmark when it's the one (Apple's Settings).
    private func row(_ title: String, _ sub: String = "", symbol: String? = nil, meter: Int? = nil, on: Bool, last: Bool = false, tap: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            Button(action: tap) {
                HStack(spacing: 12) {
                    if let symbol { icon(symbol) }
                    if let meter { Meter(level: meter) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.body.weight(.medium)).foregroundStyle(.primary)
                        if !sub.isEmpty { Text(sub).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading) }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Theme.accent).opacity(on ? 1 : 0)
                }
                .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 56)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on ? .isSelected : [])
            .sensoryFeedback(.selection, trigger: on)
            if !last { Divider().padding(.leading, symbol == nil && meter == nil ? 16 : 60) }
        }
    }

    private func group<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(spacing: 0) { c() }
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: how to start

    private var startStep: some View {
        let mine: Int = store.routines.filter { !list($0["exercises"]).isEmpty }.count
        let names: [String] = store.routines.prefix(3).map { str($0["name"]) }
        let own: String = mine == 0 ? "Save a routine first, from a workout" : names.joined(separator: ", ") + (mine > 3 ? " and \(mine - 3) more" : "")
        return VStack(alignment: .leading, spacing: 0) {
            head("How do you want to start?", "You can change anything afterwards.")
            group {
                row("Make a plan for me", "Six quick questions, about a minute", symbol: "wand.and.stars", on: how == "make") { how = "make" }
                row("Use my own routines", own, symbol: "dumbbell.fill", on: how == "own") { if mine > 0 { how = "own" } }
                    .opacity(mine == 0 ? 0.45 : 1)
                row("Pick a ready-made plan", "Start running, Strong and steady…", symbol: "calendar", on: how == "ready", last: true) { how = "ready" }
            }
        }
    }

    // MARK: 1 what it's for

    private var goalStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            head("What do you want from it?", "Pick the one that matters most.")
            group {
                ForEach(PlanMaker.goals, id: \.id) { g in
                    row(g.title, g.sub, on: a.goal == g.id, last: g.id == PlanMaker.goals.last?.id) { setGoal(g.id) }
                }
            }
        }
    }

    private func setGoal(_ g: String) {
        let changed: Bool = a.goal != g
        a.goal = g
        // the first suggestion starts picked; their own picks stay if they've made some
        if changed || a.picks.isEmpty {
            let first: String = PlanMaker.suggested(g)[0]
            a.picks = [first]
            if g == "steady" { a.kit = "none"; a.minutes = 30 }
            if ["stronger", "muscle"].contains(g) && a.kit == "none" { a.kit = "gym" }
        }
    }

    // MARK: 2 what you enjoy

    private var enjoyStep: some View {
        let top: [String] = PlanMaker.suggested(a.goal)
        let rest: [String] = PlanKinds.all.map(\.id).filter { !top.contains($0) && ($0 != PlanKinds.steady || a.goal == "steady") }
        return VStack(alignment: .leading, spacing: 0) {
            head("What do you enjoy?", "Up to 3. Your week is built around them.")
            label("Suggested", trailing: "\(a.picks.count) of 3")
            group {
                ForEach(top, id: \.self) { id in
                    row(id, symbol: PlanKinds.kind(id)?.symbol ?? "figure.mixed.cardio", on: a.picks.contains(id), last: id == top.last) { pick(id) }
                }
            }
            label("More")
            Flow(spacing: 8) {
                ForEach(rest, id: \.self) { id in Chip(text: id, on: a.picks.contains(id)) { pick(id) } }
                if a.picks.contains("Other") {
                    Chip(text: a.own, on: true) { pick("Other") }
                } else {
                    Button { ownText = ""; naming = true } label: {
                        Label("Your own", systemImage: "plus").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                            .padding(.horizontal, 13).padding(.vertical, 8)
                            .overlay(Capsule().stroke(Theme.accent.opacity(0.4), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func pick(_ id: String) {
        withAnimation(.snappy) {
            if let i = a.picks.firstIndex(of: id) { a.picks.remove(at: i); return }
            guard a.picks.count < 3 else { return }
            // weights or Strong and steady, not both
            if id == PlanKinds.weights { a.picks.removeAll { $0 == PlanKinds.steady } }
            if id == PlanKinds.steady { a.picks.removeAll { $0 == PlanKinds.weights } }
            a.picks.append(id)
        }
    }

    private func addOwn() {
        let t: String = ownText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, a.picks.count < 3 else { return }
        a.own = String(t.prefix(30)); a.picks.append("Other")
    }

    // MARK: 3 which days

    private var daysStep: some View {
        let n: Int = a.anyDays ? a.perWeek : a.days.count
        let hint: String = n <= 2 ? "\(n == 1 ? "One day" : "Two days") is a fine start." : n == 3 ? "3 days is a great start." : n >= 6 ? "Plenty. Keep at least one day easy." : "\(n) days. Good going."
        return VStack(alignment: .leading, spacing: 0) {
            head("Which days suit you?", a.anyDays ? "How many days a week, roughly?" : "Tap the days you could usually do something.")
            if a.anyDays {
                Stepper(value: $a.perWeek, in: 1...6) {
                    Text("\(a.perWeek) a week").font(.title3.weight(.semibold)).monospacedDigit()
                }
                .padding(16).background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                BigDayChips(days: $a.days)
            }
            (Text(hint).fontWeight(.semibold) + Text(" The rest are rest days, and walking still counts on any of them."))
                .font(.subheadline).foregroundStyle(.secondary)
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.hero, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.top, 16)
            label("Days change week to week?")
            group {
                row("No set days", "Just \(n) a week, in order, whenever suits", symbol: "calendar", on: a.anyDays, last: true) {
                    withAnimation(.snappy) {
                        a.anyDays.toggle()
                        if a.anyDays { a.perWeek = max(1, min(6, a.days.count)) }
                    }
                }
            }
        }
    }

    // MARK: 4 how long

    private var timeStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            head("How long have you got?", "On a usual day. Any day can be shorter later.")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach([20, 30, 45, 75], id: \.self) { m in timeTile(m) }
            }
        }
    }

    private func timeTile(_ m: Int) -> some View {
        let on: Bool = a.minutes == m
        return Button { a.minutes = m } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(m == 75 ? "60+" : "\(m)").font(.system(size: 40, weight: .bold, design: .rounded)).foregroundStyle(on ? Theme.accent : Color.primary)
                Text("min").font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(18)
            .background(on ? Theme.hero : Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(on ? Theme.accent : .clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(m == 75 ? "An hour or more" : "About \(m) minutes")
        .accessibilityAddTraits(on ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: on)
    }

    // MARK: 5 how active now

    private var levelStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            head("How active are you right now?", "So the first week feels right, not too much.")
            group {
                ForEach(0..<4, id: \.self) { i in
                    row(PlanMaker.levels[i].title, PlanMaker.levels[i].sub, meter: i + 1, on: a.level == i, last: i == 3) { a.level = i }
                }
            }
        }
    }

    // MARK: weights only: where

    private var kitStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            head("Where will you lift?", "Only asked because you picked Weights.")
            group {
                row("A gym", "Machines, barbells, the lot", symbol: "dumbbell.fill", on: a.kit == "gym") { a.kit = "gym" }
                row("At home with dumbbells", symbol: "house.fill", on: a.kit == "dumbbells") { a.kit = "dumbbells" }
                row("No kit", "Bodyweight moves", symbol: "figure.cooldown", on: a.kit == "none", last: true) { a.kit = "none" }
            }
            // how long they've lifted, apart from how active they are: a runner new to weights starts as new (4 Dec)
            label("How long have you been lifting?")
            group {
                row("New to it", "Or back after a long break", meter: 1, on: a.lifting == "new") { a.lifting = "new" }
                row("Under a couple of years", meter: 2, on: a.lifting == "some") { a.lifting = "some" }
                row("Years", "Comfortable with the big lifts", meter: 4, on: a.lifting == "lots", last: true) { a.lifting = "lots" }
            }
            label("Optional")
            group {
                Button { more = true } label: {
                    HStack(spacing: 12) {
                        icon("scope")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Want more of anything?").font(.body.weight(.medium)).foregroundStyle(.primary)
                            Text(a.focus.isEmpty && a.keep.isEmpty ? "Arms, glutes, back, or keep your routines" : moreSummary).font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var moreSummary: String {
        var parts: [String] = a.focus
        if !a.keep.isEmpty { parts.append("\(a.keep.count) routine\(a.keep.count == 1 ? "" : "s") kept") }
        return parts.joined(separator: ", ")
    }

    private var moreSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Want more of").font(.headline).padding(.top, 10)
                    Flow {
                        ForEach(WorkoutPlanner.focusOptions, id: \.self) { f in
                            Chip(text: f, on: a.focus.contains(f)) { if let i = a.focus.firstIndex(of: f) { a.focus.remove(at: i) } else { a.focus.append(f) } }
                        }
                    }
                    keepList
                }
                .padding(.horizontal, 20).padding(.bottom, 30)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Weights")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { more = false }.fontWeight(.bold) } }
        }
    }

    @ViewBuilder private var keepList: some View {
        let mine: [JSON] = store.routines.filter { !list($0["exercises"]).isEmpty }
        if !mine.isEmpty {
            Text("Start from what you already do").font(.headline).padding(.top, 14)
            VStack(spacing: 0) {
                ForEach(mine.indices, id: \.self) { i in
                    let r: JSON = mine[i], id: String = str(r["id"])
                    Toggle(isOn: Binding(get: { a.keep.contains { str($0["id"]) == id } },
                                         set: { if $0 { a.keep.append(r) } else { a.keep.removeAll { str($0["id"]) == id } } })) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(str(r["name"]))
                            Text("\(list(r["exercises"]).count) exercises").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 8)
                    if i < mine.count - 1 { Divider() }
                }
            }
            .padding(.horizontal, 16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    // MARK: 6 anything to work around (4 Dec, design/plan-injury-mockup-v2.html)

    /// On every injury screen.
    private var notAdvice: some View {
        Text("This isn't medical advice. If you're unsure, check with a physio or doctor.")
            .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 14)
    }

    private func cap(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    private var soreStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            head("Anything to work around?", "Your plan avoids loading a sore spot and still trains everything else.")
            group {
                ForEach(SoreArea.all.indices, id: \.self) { (i: Int) in
                    let x: (id: String, title: String, symbol: String) = SoreArea.all[i]
                    let on: Bool = a.areas.contains { $0.area == x.id }
                    let side: String = a.areas.first { $0.area == x.id }.map { (y: SoreArea) -> String in y.side.isEmpty ? "" : cap(y.side) } ?? ""
                    row(x.title, side, symbol: x.symbol, on: on, last: i == SoreArea.all.count - 1) { toggleArea(x.id) }
                }
            }
            Text("Pick any that apply. You can change this later in your plan.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 8)
            notAdvice
        }
    }

    private func toggleArea(_ id: String) {
        withAnimation(.snappy) {
            if let i = a.areas.firstIndex(where: { $0.area == id }) { a.areas.remove(at: i) } else { a.areas.append(SoreArea(area: id)) }
        }
    }

    /// The area being asked about, read and written.
    private var cur: Binding<SoreArea> {
        Binding(get: { a.areas.indices.contains(areaIdx) ? a.areas[areaIdx] : SoreArea(area: "knee") },
                set: { if a.areas.indices.contains(areaIdx) { a.areas[areaIdx] = $0 } })
    }

    private var areaStep: some View {
        let x: SoreArea = cur.wrappedValue
        return VStack(alignment: .leading, spacing: 0) {
            head(cap(x.name), "So the plan knows what to change.")
            if x.area != "back" {
                Picker("Side", selection: cur.side) {
                    Text("Left").tag("left"); Text("Right").tag("right"); Text("Both").tag("both")
                }
                .pickerStyle(.segmented)
            }
            label("When you train, it's")
            Picker("When you train", selection: cur.feel) {
                Text("Mostly fine").tag("fine"); Text("Sore on some").tag("some"); Text("Hard to train").tag("hard")
            }
            .pickerStyle(.segmented).padding(.horizontal, 2)
            label("Moves that bother it")
            group {
                let opts: [String] = SoreArea.options(for: x.area)
                ForEach(opts, id: \.self) { o in
                    row(o, on: x.bother.contains(o), last: o == opts.last) {
                        var y: SoreArea = cur.wrappedValue
                        if let i = y.bother.firstIndex(of: o) { y.bother.remove(at: i) } else { y.bother.append(o) }
                        cur.wrappedValue = y
                    }
                }
            }
            label("Limits you've been given")
            TextField("e.g. no deep bending", text: cur.limits, axis: .vertical)
                .lineLimit(1...3).submitLabel(.done)
                .padding(.horizontal, 16).padding(.vertical, 14)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            Text("Shown on every workout that uses your \(x.area == "back" ? "back" : x.area == "wrist" ? "elbow or wrist" : x.area).")
                .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 8)
            notAdvice
        }
    }

    private var flagsStep: some View {
        let x: SoreArea = cur.wrappedValue
        let f = SoreArea.flags(for: x.area)
        let all: [String] = f.check + f.urgent
        let on: Set<String> = ticks[x.area] ?? []
        return VStack(alignment: .leading, spacing: 0) {
            head("Does any of this apply?", "These are worth having looked at before you train it.")
            group {
                ForEach(all, id: \.self) { t in
                    Button { tick(t, area: x.area) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: on.contains(t) ? "checkmark.circle.fill" : "circle").font(.title3)
                                .foregroundStyle(on.contains(t) ? Theme.accent : Color(.tertiaryLabel))
                            Text(t).font(.body).foregroundStyle(.primary).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 50).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on.contains(t) ? .isSelected : [])
                    if t != all.last { Divider().padding(.leading, 52) }
                }
            }
            notAdvice
        }
    }

    private func tick(_ t: String, area: String) {
        var s: Set<String> = ticks[area] ?? []
        if s.contains(t) { s.remove(t) } else { s.insert(t) }
        ticks[area] = s
    }

    private var checkedStep: some View {
        let x: SoreArea = cur.wrappedValue
        let part: String = x.area == "back" ? "back" : x.area == "wrist" ? "elbow or wrist" : x.area
        return VStack(alignment: .center, spacing: 0) {
            Image(systemName: x.urgent ? "cross.case.fill" : "stethoscope").font(.system(size: 40, weight: .medium)).foregroundStyle(Theme.accent)
                .frame(width: 76, height: 76).background(Theme.accent.opacity(0.14), in: Circle())
                .padding(.top, 10).padding(.bottom, 16)
            Text(x.urgent ? "Please get seen today" : "Get your \(part) checked first").font(.title.weight(.bold)).multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(x.urgent ? "These need a doctor quickly. Call your doctor today, or your local emergency number if it's sudden or severe. Your plan leaves your \(part) out."
                          : "A physio or doctor should look at it before you load it. Until then, your plan leaves it out.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.top, 8).padding(.bottom, 6)
            VStack(alignment: .leading, spacing: 0) {
                label("Your plan meanwhile")
                group {
                    meanwhile("Everything else", "As normal", last: false)
                    meanwhile(cap(part) + " moves", "Left out", last: !["knee", "hip", "ankle"].contains(x.area))
                    if ["knee", "hip", "ankle"].contains(x.area) { meanwhile("Runs", "Rides", last: true) }
                }
                if !x.urgent {
                    group {
                        Button {
                            var y: SoreArea = cur.wrappedValue; y.cleared = true; cur.wrappedValue = y; nextArea()
                        } label: {
                            HStack {
                                Text("I've been cleared to train it").foregroundStyle(Theme.accent)
                                Spacer()
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 16).padding(.vertical, 14).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 14)
                    Text("Once cleared, it starts gently and builds up, with your limits kept.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 8)
                }
                notAdvice
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func meanwhile(_ t: String, _ v: String, last: Bool) -> some View {
        VStack(spacing: 0) {
            HStack { Text(t); Spacer(); Text(v).foregroundStyle(.secondary) }.padding(.horizontal, 16).padding(.vertical, 13)
            if !last { Divider().padding(.leading, 16) }
        }
    }

    /// After the warning signs: the next area, or the week.
    private func nextArea() {
        if areaIdx + 1 < a.areas.count {
            // Back from the next one returns to this one
            withAnimation(.snappy) { trail.append(step); idxTrail.append(areaIdx); areaIdx += 1; step = .area }
        } else { makeDraft(); go(.week) }
    }

    /// Their answer to the warning signs: none, a check first, or urgent.
    private func answerFlags() {
        var y: SoreArea = cur.wrappedValue
        let on: Set<String> = ticks[y.area] ?? []
        let f = SoreArea.flags(for: y.area)
        y.flagged = !on.isEmpty
        y.urgent = f.urgent.contains { on.contains($0) }
        if on.isEmpty { y.cleared = false }
        cur.wrappedValue = y
        if on.isEmpty { nextArea() } else { go(.checked) }
    }

    // MARK: a ready-made plan

    private var readyStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            head("Pick a ready-made plan", "Each one is a starting point. Change any day once it's made.")
            group {
                row("Start running", "Walk-run 3 times a week, to 30 minutes in 8 weeks", symbol: "figure.run", on: false) { ready("run") }
                row("Strong and steady", "Two gentle strength and balance days at home", symbol: "figure.cooldown", on: false) { ready("steady") }
                row("Full body weights", "3 days in the gym, new to it", symbol: "dumbbell.fill", on: false) { ready("weights") }
                row("Walk more", "A brisk 30-minute walk, 3 times a week", symbol: "figure.walk", on: false, last: true) { ready("walk") }
            }
        }
    }

    private func ready(_ kind: String) {
        var r = PlanAnswers()
        r.level = 0
        switch kind {
        case "run": r.goal = "run"; r.picks = ["Running"]; r.days = [2, 4, 6]
        case "steady": r.goal = "steady"; r.picks = [PlanKinds.steady]; r.days = [1, 4]; r.kit = "none"; r.minutes = 30
        case "weights": r.goal = "muscle"; r.picks = [PlanKinds.weights]; r.days = [1, 3, 5]; r.kit = "gym"; r.minutes = 45
        default: r.goal = "move"; r.picks = ["Walking / hiking"]; r.days = [1, 3, 6]; r.minutes = 30
        }
        a = r
        draft = PlanMaker.make(r, start: store.today)
        go(.week)
    }

    // MARK: your own routines

    private var routinesStep: some View {
        let mine: [JSON] = store.routines.filter { !list($0["exercises"]).isEmpty }
        return VStack(alignment: .leading, spacing: 0) {
            head("Put them on days", ownMode == "days" ? "Tap the days each one goes on." : "Tap them in the order you do them.")
            Picker("How", selection: $ownMode) {
                Text("Same days each week").tag("days")
                Text("In order").tag("order")
            }
            .pickerStyle(.segmented).padding(.bottom, 18)
            if ownMode == "days" {
                ForEach(mine.indices, id: \.self) { i in routineDays(mine[i]) }
                Text("Leave one off and it stays in your list as it is.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 4)
            } else {
                orderPicker(mine)
            }
        }
    }

    private func routineDays(_ r: JSON) -> some View {
        let id: String = str(r["id"])
        let mine: Set<Int> = placed[id] ?? []
        let taken: Set<Int> = Set(placed.filter { $0.key != id }.values.flatMap { $0 })
        let n: Int = list(r["exercises"]).count
        return VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 12) {
                icon("dumbbell.fill")
                VStack(alignment: .leading, spacing: 1) {
                    Text(str(r["name"])).font(.body.weight(.semibold))
                    Text("\(n) exercise\(n == 1 ? "" : "s") · about \(PlanSession(weekday: 1, name: "", moves: PlanMaker.movesOf(r)).minutes) min").font(.footnote).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 5) {
                ForEach([1, 2, 3, 4, 5, 6, 0], id: \.self) { d in
                    let on: Bool = mine.contains(d), other: Bool = taken.contains(d)
                    Button { placeRoutine(id, day: d) } label: {
                        Text(Calendar.current.veryShortWeekdaySymbols[d]).font(.footnote.weight(.semibold))
                            .frame(maxWidth: .infinity).padding(.vertical, 9)
                            .background(on ? Theme.accent : Color(.tertiarySystemFill).opacity(other ? 0.4 : 1), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .foregroundStyle(on ? Theme.onAccent : other ? Color.secondary.opacity(0.6) : Color.primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(str(r["name"])) on \(Calendar.current.weekdaySymbols[d])")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.bottom, 10)
    }

    /// A day on or off for a routine; a day another routine has moves over to this one (one routine a day).
    private func placeRoutine(_ id: String, day d: Int) {
        withAnimation(.snappy) {
            if placed[id]?.contains(d) == true { placed[id]?.remove(d); return }
            for k in placed.keys { placed[k]?.remove(d) }
            placed[id, default: []].insert(d)
        }
    }

    private func orderPicker(_ mine: [JSON]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !cycle.isEmpty {
                group {
                    ForEach(cycle.indices, id: \.self) { i in
                        let id: String = cycle[i]
                        HStack(spacing: 12) {
                            Text("\(i + 1)").font(.footnote.weight(.semibold)).foregroundStyle(i == 0 ? Theme.onAccent : .secondary)
                                .frame(width: 24, height: 24).background(i == 0 ? Theme.accent : Color(.tertiarySystemFill), in: Circle())
                            Text(id == "rest" ? "Rest day" : str(mine.first { str($0["id"]) == id }?["name"])).font(.body.weight(.medium))
                            Spacer()
                            Button { withAnimation(.snappy) { _ = cycle.remove(at: i) } } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                                .buttonStyle(.plain).accessibilityLabel("Take it out")
                        }
                        .padding(.horizontal, 16).padding(.vertical, 11)
                        if i < cycle.count - 1 { Divider().padding(.leading, 52) }
                    }
                }
                Text(cycleLine).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 8)
            }
            label(cycle.isEmpty ? "Tap to add, in order" : "Add next")
            Flow(spacing: 8) {
                ForEach(mine.indices, id: \.self) { i in
                    let r: JSON = mine[i]
                    Chip(text: str(r["name"]), on: false) { withAnimation(.snappy) { cycle.append(str(r["id"])) } }
                }
                Chip(text: "Rest day", on: false, quiet: true) { withAnimation(.snappy) { cycle.append("rest") } }
            }
        }
    }

    private var cycleLine: String {
        "Train when you can. Today always shows the next one, so a missed day never throws the order out."
    }

    // MARK: your week

    @ViewBuilder private var weekStep: some View {
        if let p = draft {
            VStack(alignment: .leading, spacing: 0) {
                Text(p.sessions.contains { $0.routineId != nil } ? "Your routines, exactly as they are. Tap a day to change it." : "Tap any day to move, swap or remove it.")
                    .font(.callout).foregroundStyle(.secondary).padding(.bottom, 12)
                if p.inOrder { orderWeek(p) } else { dayWeek(p) }
                if !p.areas.isEmpty { adjustedRow(p) }
                setsTable(p)
                weekStats(p)
                ForEach(PlanKinds.tips(sessions: p.sessions, activities: p.activities), id: \.self) { t in
                    Label(t, systemImage: "lightbulb.fill").font(.footnote).foregroundStyle(Theme.warn)
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.warn.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .padding(.top, 10)
                }
                if store.workoutPlan != nil {
                    Text("This replaces your current plan. Your logged workouts stay.").font(.footnote).foregroundStyle(Theme.warn).padding(.top, 10).padding(.horizontal, 2)
                }
            }
        }
    }

    private func dayWeek(_ p: WorkoutPlan) -> some View {
        group {
            ForEach([1, 2, 3, 4, 5, 6, 0], id: \.self) { wd in
                dayRow(wd, p)
                if wd != 0 { Divider().padding(.leading, 62) }
            }
        }
    }

    @ViewBuilder private func dayRow(_ wd: Int, _ p: WorkoutPlan) -> some View {
        let s: [PlanSession] = p.sessions.filter { $0.weekday == wd }
        let acts: [PlanActivity] = p.activities.filter { $0.days.contains(wd) }
        if s.isEmpty && acts.isEmpty {
            HStack(spacing: 12) {
                Text(Calendar.current.shortWeekdaySymbols[wd]).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).frame(width: 36, alignment: .leading)
                Text("Rest").foregroundStyle(.tertiary)
                Spacer()
                addMenu(wd)
            }
            .padding(.horizontal, 14).padding(.vertical, 14)
        } else {
            VStack(spacing: 0) {
                ForEach(s) { x in item(wd, symbol: p.goal == "steady" ? "figure.cooldown" : "dumbbell.fill", title: x.name,
                                       sub: "\(store.moves(of: x).count) exercises · \(x.minutes) min") { editing = PlanDayEdit(session: x.id, weekday: wd) } }
                ForEach(acts) { x in item(wd, symbol: x.symbol, title: x.label, sub: "\(x.minutes) min · \(x.effort)") { editing = PlanDayEdit(activity: x.id, weekday: wd) } }
            }
        }
    }

    private func item(_ wd: Int, symbol: String, title: String, sub: String, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 12) {
                Text(Calendar.current.shortWeekdaySymbols[wd]).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).frame(width: 36, alignment: .leading)
                icon(symbol)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.body.weight(.medium)).foregroundStyle(.primary)
                    Text(sub).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14).padding(.vertical, 10).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// On a rest day: something to put on it.
    private func addMenu(_ wd: Int) -> some View {
        Menu {
            ForEach(PlanKinds.all.filter { $0.type != nil }, id: \.id) { k in
                Button { addActivity(k, on: wd) } label: { Label(k.id, systemImage: k.symbol) }
            }
        } label: {
            Label("Add", systemImage: "plus").font(.subheadline.weight(.medium)).foregroundStyle(Theme.accent)
        }
        .accessibilityLabel("Add something on \(Calendar.current.weekdaySymbols[wd])")
    }

    private func addActivity(_ k: PlanKinds.Kind, on wd: Int) {
        guard var p = draft, let t = k.type else { return }
        if let i = p.activities.firstIndex(where: { $0.type == t && $0.name.isEmpty && !$0.startRunning }) {
            p.activities[i].days.append(wd)
        } else {
            p.activities.append(PlanActivity(type: t, days: [wd], minutes: k.minutes, effort: PlanMaker.effort(a.level, kind: k)))
            if p.inOrder, let last = p.activities.last { p.order.append(last.id) }
        }
        withAnimation(.snappy) { draft = p }
    }

    private func orderWeek(_ p: WorkoutPlan) -> some View {
        group {
            ForEach(p.order.indices, id: \.self) { i in
                let id: String = p.order[i]
                HStack(spacing: 12) {
                    Text("\(i + 1)").font(.footnote.weight(.semibold)).foregroundStyle(i == 0 ? Theme.onAccent : .secondary)
                        .frame(width: 24, height: 24).background(i == 0 ? Theme.accent : Color(.tertiarySystemFill), in: Circle())
                    Text(p.label(of: id)).font(.body.weight(.medium)).foregroundStyle(id == "rest" ? .secondary : .primary)
                    Spacer()
                    if i == 0 { Text("Up first").font(.footnote).foregroundStyle(Theme.accent) }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                if i < p.order.count - 1 { Divider().padding(.leading, 52) }
            }
        }
    }

    /// "Adjusted for your left knee": the swaps folded into one row that opens their list.
    private func adjustedRow(_ p: WorkoutPlan) -> some View {
        let names: String = p.areas.map(\.name).joined(separator: " and ")
        let swaps: Int = p.adjusted.filter { $0.contains("→") && !$0.hasPrefix("Runs") }.count
        let out: Int = p.adjusted.filter { $0.hasSuffix("left out for now") }.count
        var bits: [String] = []
        if swaps > 0 { bits.append("\(swaps) move\(swaps == 1 ? "" : "s") swapped") }
        if out > 0 { bits.append("\(out) left out") }
        if p.adjusted.contains("Runs → rides") { bits.append("runs are rides") }
        if p.adjusted.contains("Runs → walks") { bits.append("runs are walks") }
        let sub: String = bits.isEmpty ? "Nothing needed changing" : cap(bits.joined(separator: ", "))
        return group {
            Button { showAdjusted = true } label: {
                HStack(spacing: 12) {
                    icon("bandage.fill")
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Adjusted for your \(names)").font(.body.weight(.medium)).foregroundStyle(.primary)
                        Text(sub).font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 16).padding(.vertical, 12).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 14)
        .sheet(isPresented: $showAdjusted) { adjustedSheet(p) }
    }

    private func adjustedSheet(_ p: WorkoutPlan) -> some View {
        NavigationStack {
            List {
                Section {
                    if p.adjusted.isEmpty { Text("Nothing in this week needed changing.").foregroundStyle(.secondary) }
                    ForEach(p.adjusted, id: \.self) { l in Text(l) }
                } footer: {
                    Text("This isn't medical advice. If you're unsure, check with a physio or doctor.")
                }
                ForEach(p.areas) { x in
                    Section(cap(x.name)) { Text(x.note.replacingOccurrences(of: x.your + ": ", with: "")).foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("Adjusted for you")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showAdjusted = false }.fontWeight(.bold) } }
        }
        .presentationDetents([.medium, .large])
    }

    /// Hard sets a week for each muscle against the aim for how long they've lifted (rule sheet): weights plans only.
    @ViewBuilder private func setsTable(_ p: WorkoutPlan) -> some View {
        let days: [[PlanMove]] = p.sessions.map { store.moves(of: $0) }
        let v: [String: Double] = MuscleWork.volume(days)
        let aim: ClosedRange<Double> = MuscleWork.aim(p.experience)
        if !p.sessions.isEmpty && p.goal != "steady" && v.values.contains(where: { $0 > 0 }) {
            VStack(alignment: .leading, spacing: 0) {
                label("Hard sets a week", trailing: "Aim \(Fmt.int(aim.lowerBound))–\(Fmt.int(aim.upperBound))")
                group {
                    ForEach(MuscleWork.shown, id: \.self) { m in
                        setsRow(m, have: v[m] ?? 0, aim: aim, last: m == MuscleWork.shown.last)
                    }
                }
                if !p.areas.isEmpty && MuscleWork.shown.contains(where: { (v[$0] ?? 0) < aim.lowerBound }) {
                    Text("Lower while your \(p.areas.map(\.name).joined(separator: " and ")) settle\(p.areas.count == 1 && !p.areas[0].name.hasSuffix("s") ? "s" : "").")
                        .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 8)
                }
            }
        }
    }

    private func setsRow(_ m: String, have: Double, aim: ClosedRange<Double>, last: Bool) -> some View {
        let top: Double = aim.upperBound + 6
        let low: Bool = have < aim.lowerBound
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(m).font(.subheadline).frame(width: 92, alignment: .leading)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color(.tertiarySystemFill))
                        // the aim, shaded behind the bar
                        Rectangle().fill(Theme.accent.opacity(0.16))
                            .frame(width: g.size.width * CGFloat((aim.upperBound - aim.lowerBound) / top))
                            .offset(x: g.size.width * CGFloat(aim.lowerBound / top))
                        Capsule().fill(low ? Theme.warn : Theme.accent).frame(width: max(4, g.size.width * CGFloat(min(have, top) / top)))
                    }
                }
                .frame(height: 8)
                Text(have.rounded() == have ? Fmt.int(have) : String(format: "%.1f", have)).font(.subheadline.weight(.semibold)).monospacedDigit()
                    .frame(width: 36, alignment: .trailing)
            }
            .padding(.horizontal, 16).padding(.vertical, 11)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(m): \(Fmt.int(have)) sets a week\(low ? ", under the aim" : "")")
            if !last { Divider().padding(.leading, 16) }
        }
    }

    private func weekStats(_ p: WorkoutPlan) -> some View {
        let busy: Int = p.inOrder ? p.order.filter { $0 != "rest" }.count : p.activeDays.count
        let fromActs: Double = p.activities.reduce(0) { (t: Double, x: PlanActivity) -> Double in t + store.burn(x.type, minutes: Double(x.minutes), effort: x.effort) * Double(max(1, p.inOrder ? p.order.filter { $0 == x.id }.count : x.days.count)) }
        let fromLifts: Double = p.sessions.reduce(0) { (t: Double, s: PlanSession) -> Double in t + store.burn("Gym weights", minutes: Double(s.minutes), effort: "moderate") * Double(p.inOrder ? max(1, p.order.filter { $0 == s.id }.count) : 1) }
        return VStack(spacing: 10) {
            HStack {
                stat("\(busy)", p.inOrder ? "in the cycle" : "active days")
                stat(p.inOrder ? "\(p.order.filter { $0 == "rest" }.count)" : "\(7 - busy)", "rest days")
                stat("~" + Fmt.int(fromActs + fromLifts), p.inOrder ? "kcal a round" : "kcal a week")
            }
            Text("Miss a day and the plan carries on. It never starts over.").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(.top, 18)
    }

    private func stat(_ v: String, _ l: String) -> some View {
        VStack(spacing: 1) {
            Text(v).font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit()
            Text(l).font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: changing a day

    private func daySheet(_ e: PlanDayEdit) -> some View {
        PlanDaySheet(plan: Binding(get: { draft ?? WorkoutPlan(goal: "fitness", experience: "new", kit: "none", minutes: 30, focus: [], start: store.today, sessions: []) },
                                   set: { draft = $0 }), edit: e)
            .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }

    // MARK: the button

    private var bottom: some View {
        VStack(spacing: 10) {
            if step == .sore {
                Button("Nothing to work around") { a.areas = []; makeDraft(); go(.week) }.font(.body.weight(.medium))
            }
            if step == .week && how == "make" {
                Button("Change my answers") { withAnimation(.snappy) { trail = [.start]; idxTrail = [0]; areaIdx = 0; step = .goal } }.font(.body.weight(.medium))
            }
            Button(action: next) {
                Text(buttonTitle).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: 14)).foregroundStyle(Theme.onAccent)
            .disabled(!ready)
        }
        .padding(.horizontal, 18).padding(.vertical, 8)
        .background(Theme.bg)
        .opacity(step == .ready ? 0 : 1)
    }

    private var buttonTitle: String {
        switch step {
        case .routines: return "Show my week"
        case .week: return "Start this plan"
        case .flags: return (ticks[cur.wrappedValue.area] ?? []).isEmpty ? "None of these" : "One of these applies"
        case .checked: return "Continue without my " + (cur.wrappedValue.area == "back" ? "back" : cur.wrappedValue.area == "wrist" ? "elbow or wrist" : cur.wrappedValue.area)
        default: return "Continue"
        }
    }

    private var ready: Bool {
        switch step {
        case .enjoy: return !a.picks.isEmpty
        case .days: return a.anyDays || !a.days.isEmpty
        case .sore: return !a.areas.isEmpty
        case .routines: return ownMode == "days" ? placed.values.contains { !$0.isEmpty } : cycle.contains { $0 != "rest" }
        case .week: return draft.map { !$0.sessions.isEmpty || !$0.activities.isEmpty } ?? false
        default: return true
        }
    }

    private func next() {
        switch step {
        case .start: go(how == "own" ? .routines : how == "ready" ? .ready : .goal)
        case .goal: go(.enjoy)
        case .enjoy: go(.days)
        case .days: go(.time)
        case .time: go(.level)
        case .level:
            if a.picks.contains(PlanKinds.weights) { go(.kit) } else { go(.sore) }
        case .kit: go(.sore)
        case .sore: areaIdx = 0; go(.area)
        case .area: go(.flags)
        case .flags: answerFlags()
        case .checked:
            var y: SoreArea = cur.wrappedValue; y.cleared = false; cur.wrappedValue = y
            nextArea()
        case .routines: makeOwn(); go(.week)
        case .week: save()
        case .ready: break
        }
    }

    private func makeDraft() { draft = PlanMaker.make(a, start: store.today) }

    private func makeOwn() {
        let mine: [JSON] = store.routines
        if ownMode == "days" {
            let list: [(routine: JSON, days: [Int])] = mine.compactMap { (r: JSON) -> (routine: JSON, days: [Int])? in
                guard let d = placed[str(r["id"])], !d.isEmpty else { return nil }
                return (r, Array(d))
            }
            draft = PlanMaker.fromRoutines(list, start: store.today)
        } else {
            let steps: [JSON?] = cycle.map { (id: String) -> JSON? in id == "rest" ? nil : mine.first { str($0["id"]) == id } }
            draft = PlanMaker.inOrder(steps, start: store.today)
        }
    }

    private func save() {
        guard let p = draft else { return }
        store.saveWorkoutPlan(p)
        // runs and classes a watch saves to Apple Health tick themselves off: ask to read workouts (once)
        if !p.activities.isEmpty && HealthSync.available {
            Task { await HealthSync.askWorkouts(); await HealthSync.tickPlan() }
        }
        dismiss()
    }

    // MARK: starting from what they have

    private func prefill() {
        let p: JSON = dict(store.doc["prefs"])
        if let k = p["kit"] as? String, ["gym", "dumbbells", "none"].contains(k) { a.kit = k }
        // (sign-up asked how long they've lifted: that's the lifting answer, not how active they are)
        if let e = p["experience"] as? String, ["new", "some", "lots"].contains(e) { a.lifting = e }
        a.age = Int(num(dict(store.doc["profile"])["age"]) ?? 0)
        if let old = store.workoutPlan {
            a.areas = old.areas
            a.kit = old.kit == "band" ? "none" : old.kit; a.focus = old.focus
            if !old.sessions.isEmpty && old.goal != "steady" { a.lifting = old.experience }
            let days: Set<Int> = old.activeDays
            if !days.isEmpty && !old.inOrder { a.days = days }
            // their own routines already on days: start from those
            for s in old.sessions { if let r = s.routineId { placed[r, default: []].insert(s.weekday) } }
            if old.inOrder && old.sessions.contains(where: { $0.routineId != nil }) {
                ownMode = "order"
                cycle = old.order.map { (id: String) -> String in id == "rest" ? "rest" : old.sessionNamed(id)?.routineId ?? "" }.filter { !$0.isEmpty }
            }
        }
        setGoal(a.goal)
        if step == .routines { how = "own" }
    }
}

/// Which day of the week being made is open: a weights day, or one day of an activity.
struct PlanDayEdit: Identifiable {
    var id: String { (session ?? activity ?? "") + "-\(weekday)" }
    var session: String? = nil
    var activity: String? = nil
    var weekday: Int
    init(session: String, weekday: Int) { self.session = session; self.weekday = weekday }
    init(activity: String, weekday: Int) { self.activity = activity; self.weekday = weekday }
}

/// One day of the week being made, in a sheet: move it, change how long, swap it for something else, or take it out.
struct PlanDaySheet: View {
    @Binding var plan: WorkoutPlan
    let edit: PlanDayEdit
    @State private var day: Int
    @Environment(\.dismiss) private var dismiss
    private var store: Store { Store.shared }

    init(plan: Binding<WorkoutPlan>, edit: PlanDayEdit) {
        _plan = plan; self.edit = edit; _day = State(initialValue: edit.weekday)
    }

    private var session: PlanSession? { edit.session.flatMap { plan.sessionNamed($0) } }
    private var activity: PlanActivity? { edit.activity.flatMap { plan.activityNamed($0) } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    if !plan.inOrder {
                        caption("Day")
                        dayPicker
                    }
                    if let x = activity, !x.startRunning {
                        caption("Length")
                        Picker("Length", selection: Binding(get: { x.minutes }, set: { setMinutes($0) })) {
                            ForEach(lengths(x.minutes), id: \.self) { m in Text("\(m) min").tag(m) }
                        }
                        .pickerStyle(.segmented)
                    }
                    if let s = session {
                        caption("Exercises")
                        Text(store.moves(of: s).map(\.exercise).joined(separator: ", ")).font(.subheadline).foregroundStyle(.secondary)
                        Text(s.routineId != nil ? "This is your routine. Change it as you train: when you finish, the app offers to save the changes to it."
                                                : "Swap exercises, sets and reps in Your week once the plan's started.")
                            .font(.footnote).foregroundStyle(.secondary).padding(.top, 6)
                    }
                    actions.padding(.top, 20)
                }
                .padding(.horizontal, 18).padding(.vertical, 12)
            }
            .background(Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.bold) } }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: activity?.symbol ?? (plan.goal == "steady" ? "figure.cooldown" : "dumbbell.fill")).font(.system(size: 20, weight: .medium)).foregroundStyle(Theme.accent)
                .frame(width: 42, height: 42).background(Theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(activity?.label ?? session?.name ?? "").font(.title3.weight(.bold))
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var subtitle: String {
        let d: String = plan.inOrder ? "In order" : Calendar.current.weekdaySymbols[day]
        if let x = activity { return "\(d) · \(x.minutes) min · about \(Fmt.int(store.burn(x.type, minutes: Double(x.minutes), effort: x.effort))) kcal" }
        if let s = session { return "\(d) · \(s.minutes) min" }
        return d
    }

    private func caption(_ t: String) -> some View {
        Text(t.uppercased()).font(.footnote.weight(.medium)).foregroundStyle(.secondary).padding(.top, 20).padding(.bottom, 8).padding(.horizontal, 4)
    }

    private var dayPicker: some View {
        HStack(spacing: 5) {
            ForEach([1, 2, 3, 4, 5, 6, 0], id: \.self) { d in
                let on: Bool = d == day
                Button { move(to: d) } label: {
                    Text(Calendar.current.veryShortWeekdaySymbols[d]).font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background(on ? Theme.accent : Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .foregroundStyle(on ? Theme.onAccent : Color.primary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Calendar.current.weekdaySymbols[d])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private var actions: some View {
        VStack(spacing: 0) {
            if let x = activity, !x.startRunning {
                Menu {
                    ForEach(PlanKinds.all.filter { $0.type != nil && $0.type != x.type }, id: \.id) { k in
                        Button { swap(to: k) } label: { Label(k.id, systemImage: k.symbol) }
                    }
                } label: {
                    HStack { Text("Swap for something else").foregroundStyle(.primary); Spacer(); Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary) }
                        .padding(.horizontal, 16).padding(.vertical, 14)
                }
                Divider().padding(.leading, 16)
            }
            Button(role: .destructive) { remove() } label: {
                HStack { Text("Remove from plan"); Spacer() }.padding(.horizontal, 16).padding(.vertical, 14)
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func lengths(_ now: Int) -> [Int] { Array(Set([20, 30, 45, 60, now])).sorted() }

    private func setMinutes(_ m: Int) {
        guard let id = edit.activity, let i = plan.activities.firstIndex(where: { $0.id == id }) else { return }
        plan.activities[i].minutes = m
    }

    /// Moving to a day: a weights day onto one that has weights swaps the two; an activity just changes that day.
    private func move(to d: Int) {
        guard d != day else { return }
        if let id = edit.session, let i = plan.sessions.firstIndex(where: { $0.id == id }) {
            if let j = plan.sessions.firstIndex(where: { $0.weekday == d && $0.id != id }) { plan.sessions[j].weekday = day }
            plan.sessions[i].weekday = d
            plan.sort()
        } else if let id = edit.activity, let i = plan.activities.firstIndex(where: { $0.id == id }) {
            var days: [Int] = plan.activities[i].days.filter { $0 != day }
            if !days.contains(d) { days.append(d) }
            plan.activities[i].days = days.sorted()
        }
        day = d
    }

    /// This day of the activity becomes the new kind (the rest of its days stay as they were).
    private func swap(to k: PlanKinds.Kind) {
        guard let t = k.type, let id = edit.activity, let i = plan.activities.firstIndex(where: { $0.id == id }) else { return }
        let old: PlanActivity = plan.activities[i]
        let only: Bool = plan.inOrder || old.days.count <= 1
        if only {
            plan.activities[i].type = t; plan.activities[i].name = ""; plan.activities[i].aim = ""
        } else {
            plan.activities[i].days.removeAll { $0 == day }
            plan.activities.append(PlanActivity(type: t, days: [day], minutes: old.minutes, effort: old.effort))
        }
        dismiss()
    }

    private func remove() {
        if let id = edit.session {
            plan.sessions.removeAll { $0.id == id }
            plan.order.removeAll { $0 == id }
        } else if let id = edit.activity, let i = plan.activities.firstIndex(where: { $0.id == id }) {
            if plan.inOrder {
                if let k = plan.order.firstIndex(of: id) { plan.order.remove(at: k) }
                if !plan.order.contains(id) { plan.activities.remove(at: i) }
            } else {
                plan.activities[i].days.removeAll { $0 == day }
                if plan.activities[i].days.isEmpty { plan.activities.remove(at: i) }
            }
        }
        if plan.inOrder && !plan.order.isEmpty { plan.at = min(plan.at, plan.order.count - 1) }
        dismiss()
    }
}

/// The level meter beside How active are you: one to four bars.
struct Meter: View {
    let level: Int
    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(1...4, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1.5).fill(i <= level ? Theme.accent : Color(.tertiarySystemFill))
                    .frame(width: 4, height: 4 + CGFloat(i) * 3.5)
            }
        }
        .frame(width: 32, height: 24)
        .accessibilityHidden(true)
    }
}

/// The week's days as big chips, Monday first, for Which days suit you.
struct BigDayChips: View {
    @Binding var days: Set<Int>
    var body: some View {
        HStack(spacing: 6) {
            ForEach([1, 2, 3, 4, 5, 6, 0], id: \.self) { d in
                let on: Bool = days.contains(d)
                Button { withAnimation(.snappy) { if on { days.remove(d) } else { days.insert(d) } } } label: {
                    Text(Calendar.current.veryShortWeekdaySymbols[d]).font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity).frame(height: 52)
                        .background(on ? Theme.accent : Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(on ? Theme.onAccent : Color.primary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Calendar.current.weekdaySymbols[d])
                .accessibilityAddTraits(on ? .isSelected : [])
                .sensoryFeedback(.selection, trigger: on)
            }
        }
    }
}

/// The week's days as chips, Monday first; at least one stays on, and no more than `most`.
struct DayChips: View {
    @Binding var days: Set<Int>
    var most: Int = 7

    var body: some View {
        HStack(spacing: 5) {
            ForEach([1, 2, 3, 4, 5, 6, 0], id: \.self) { d in
                let on: Bool = days.contains(d)
                Button {
                    if on { if days.count > 1 { days.remove(d) } } else if days.count < most { days.insert(d) }
                } label: {
                    Text(Calendar.current.veryShortWeekdaySymbols[d]).font(.footnote.weight(.bold))
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .background(on ? Theme.accent : Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .foregroundStyle(on ? Theme.onAccent : Color.primary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Calendar.current.weekdaySymbols[d])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}
