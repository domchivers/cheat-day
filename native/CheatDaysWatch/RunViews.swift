import SwiftUI
import WatchKit

/// Run, ride, walk, hike (4 Dec, design/watch-app-v5-mockup.html screen 5): on the watch alone, no phone needed. Saved
/// to Apple Health with its route, and sent to the phone to land in Workouts with its map and heart rate.
struct RunPickView: View {
    @EnvironmentObject var model: WatchModel
    @ObservedObject private var engine: WorkoutEngine = WorkoutEngine.shared
    @State private var problem: String?
    @State private var starting = false

    struct Kind: Identifiable { let id: String, title: String, symbol: String }
    static let kinds: [Kind] = [
        Kind(id: "run", title: "Run", symbol: "figure.run"), Kind(id: "ride", title: "Ride", symbol: "figure.outdoor.cycle"),
        Kind(id: "walk", title: "Walk", symbol: "figure.walk"), Kind(id: "hike", title: "Hike", symbol: "figure.hiking")
    ]

    var body: some View {
        let theme = WatchTheme(c: model.today.colours)
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if engine.running && engine.kind != "gym" {
                    Button { model.path.append(.runLive(engine.kind)) } label: {
                        GymRow(symbol: Self.symbol(engine.kind), name: Self.title(engine.kind), line: "Going · tap to go back", lead: true, theme: theme)
                            .padding(.horizontal, 9).background(theme.hero, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                ForEach(Self.kinds) { (k: Kind) in
                    Button { start(k.id) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: k.symbol).font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(k.id == "run" ? theme.onAccent : .white)
                                .frame(width: 36, height: 36)
                                .background(k.id == "run" ? AnyShapeStyle(theme.accent) : AnyShapeStyle(Color.white.opacity(0.1)), in: Circle())
                            Text(k.title).font(.headline.weight(.heavy))
                            Spacer()
                        }
                        .padding(.horizontal, 8).padding(.vertical, 6)
                        .background(WatchTheme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain).disabled(starting || engine.running)
                }
                if starting { Text("Starting…").font(.footnote).foregroundStyle(.secondary) }
                if let problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("Start")
    }

    static func title(_ kind: String) -> String { kinds.first { $0.id == kind }?.title ?? "Workout" }
    static func symbol(_ kind: String) -> String { kinds.first { $0.id == kind }?.symbol ?? "figure.run" }

    private func start(_ kind: String) {
        starting = true
        problem = nil
        Task {
            if let why = await engine.begin(kind) { problem = why } else {
                WKInterfaceDevice.current().play(.start)
                model.path.append(.runLive(kind))
            }
            starting = false
        }
    }
}

/// While it's going: the time, the distance, the pace now (or the speed, on a ride) with a bar in the map's colours,
/// heart rate and calories. Swipe for Pause and End.
struct RunLiveView: View {
    let kind: String
    @EnvironmentObject var model: WatchModel
    @ObservedObject private var engine: WorkoutEngine = WorkoutEngine.shared
    @State private var page = 1
    @State private var ended: WorkoutEngine.Ended?
    @State private var ending = false
    @State private var asking = false

    var body: some View {
        let theme = WatchTheme(c: model.today.colours)
        Group {
            if let ended {
                summary(ended, theme: theme)
            } else {
                TabView(selection: $page) {
                    controls(theme).tag(0)
                    // (4 Dec) the numbers scaled to the screen, so all of them show on a 40 mm without scrolling
                    GeometryReader { (g: GeometryProxy) in
                        TimelineView(.periodic(from: .now, by: 1)) { (ctx: TimelineViewDefaultContext) in
                            numbers(now: ctx.date, scale: min(1, max(0.72, g.size.height / 176)))
                        }
                    }
                    .tag(1)
                }
                .tabViewStyle(.page)
            }
        }
        .navigationTitle(RunPickView.title(kind))
        .navigationBarBackButtonHidden(ended == nil)
        .confirmationDialog("End the \(RunPickView.title(kind).lowercased())?", isPresented: $asking) {
            Button("End and save") { end() }
            Button("Discard", role: .destructive) { engine.discard(); model.path = [] }
            Button("Keep going", role: .cancel) {}
        }
    }

    private func numbers(now: Date, scale k: CGFloat) -> some View {
        let km: Double = engine.meters / 1000
        let ride: Bool = kind == "ride"
        return VStack(alignment: .leading, spacing: 1) {
            Text(Clock.text(engine.elapsed(at: now)))
                .font(.system(size: 40 * k, weight: .heavy, design: .rounded)).monospacedDigit()
                .foregroundStyle(Color(red: 0.98, green: 0.78, blue: 0.4))
                .lineLimit(1).minimumScaleFactor(0.6)
            line(String(format: "%.2f", km), "km", k)
            line(ride ? speedText(engine.speed) : paceText(engine.speed), ride ? "km/h now" : "/km now", k)
            PaceBar(fast: engine.fast).frame(height: 8).padding(.vertical, 4 * k)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: "heart.fill").font(.system(size: 15)).foregroundStyle(Color(red: 1, green: 0.33, blue: 0.42))
                Text(engine.bpm > 0 ? "\(Int(engine.bpm))" : "--").font(.system(size: 24 * k, weight: .heavy, design: .rounded)).monospacedDigit()
                    .foregroundStyle(Color(red: 1, green: 0.33, blue: 0.42))
                Text("bpm · \(Num.int(engine.kcal)) kcal").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            }
            if engine.paused { Text("PAUSED").font(.system(size: 11, weight: .heavy)).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func line(_ v: String, _ unit: String, _ k: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(v).font(.system(size: 26 * k, weight: .heavy, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(unit).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
        }
    }

    /// Minutes a kilometre; dashes when standing still.
    private func paceText(_ mps: Double) -> String {
        guard mps > 0.5 else { return "--:--" }
        let s: Int = Int((1000 / mps).rounded())
        return s >= 3600 ? "--:--" : String(format: "%d:%02d", s / 60, s % 60)
    }
    private func speedText(_ mps: Double) -> String { String(format: "%.1f", max(0, mps * 3.6)) }

    private func controls(_ theme: WatchTheme) -> some View {
        HStack(spacing: 10) {
            control(engine.paused ? "play.fill" : "pause.fill", engine.paused ? "Resume" : "Pause", tint: Color(red: 0.98, green: 0.78, blue: 0.4)) {
                if engine.paused { engine.resume() } else { engine.pause() }
                page = 1
            }
            control("xmark", "End", tint: Color(red: 1, green: 0.33, blue: 0.42)) { asking = true }
        }
        .disabled(ending)
    }

    private func control(_ symbol: String, _ label: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 22, weight: .bold)).foregroundStyle(tint)
                    .frame(width: 58, height: 58).background(tint.opacity(0.22), in: Circle())
                Text(label).font(.footnote.weight(.semibold))
            }
        }
        .buttonStyle(.plain)
    }

    private func end() {
        ending = true
        Task {
            guard let e = await engine.finish() else { ending = false; model.path = []; return }
            model.sendRun(WatchRun(kind: kind, start: e.start, end: e.end, seconds: e.seconds, meters: e.meters, kcal: e.kcal,
                                   route: e.route, heart: e.heart, health: e.health))
            WKInterfaceDevice.current().play(.success)
            ended = e
            ending = false
        }
    }

    private func summary(_ e: WorkoutEngine.Ended, theme: WatchTheme) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text("SAVED").font(.system(size: 11, weight: .heavy)).foregroundStyle(theme.accent)
                Text(Clock.text(e.seconds)).font(.system(size: 34, weight: .heavy, design: .rounded)).monospacedDigit()
                Text(String(format: "%.2f km · %@ kcal", e.meters / 1000, Num.int(e.kcal))).font(.footnote.weight(.semibold))
                Text("It's in Workouts on your iPhone, with its map, and in Apple Health.").font(.system(size: 11)).foregroundStyle(.secondary)
                Button("Done") { model.path = [] }.buttonStyle(.borderedProminent).tint(theme.accent).foregroundStyle(theme.onAccent)
            }
        }
    }
}

/// The pace now against the run so far, in the map's colours: green for its fastest, through yellow, to orange.
struct PaceBar: View {
    let fast: Double?
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(LinearGradient(colors: [Self.colour(1), Self.colour(0.5), Self.colour(0)], startPoint: .leading, endPoint: .trailing))
                if let fast {
                    Capsule().fill(.white).frame(width: 4, height: g.size.height + 6)
                        .offset(x: max(0, min(g.size.width - 4, g.size.width * (1 - fast) - 2)))
                }
            }
        }
        .accessibilityHidden(true)
    }

    /// The phone's RouteMath.paceColour.
    static func colour(_ fast: Double) -> Color {
        let slow: (Double, Double, Double) = (0.94, 0.54, 0.24), mid: (Double, Double, Double) = (0.96, 0.84, 0.28), quick: (Double, Double, Double) = (0.29, 0.82, 0.54)
        let (a, b, f): ((Double, Double, Double), (Double, Double, Double), Double) = fast < 0.5 ? (slow, mid, fast * 2) : (mid, quick, (fast - 0.5) * 2)
        return Color(red: a.0 + (b.0 - a.0) * f, green: a.1 + (b.1 - a.1) * f, blue: a.2 + (b.2 - a.2) * f)
    }
}
