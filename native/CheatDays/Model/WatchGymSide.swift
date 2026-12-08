import Foundation

extension Notification.Name {
    /// The watch changed the session under way: an open SessionView takes it in, so its own copy doesn't win.
    static let watchSession = Notification.Name("cheatdays.watchSession")
}

/// The phone's side of Gym and runs on the watch (4 Dec, design/watch-app-v5-mockup.html). The session is the
/// phone's own (Store.session): the watch's Done, rest and Finish change it here, exactly as SessionView does, so the
/// phone, its lock screen and the watch all show the same one. Runs come in finished, with their map and heart rate.
@MainActor
enum WatchGymSide {
    // MARK: the gym page

    static func gym(_ store: Store, note: String? = nil, full: Bool = true) -> WatchGym {
        WatchGym(starts: full ? starts(store) : [], live: store.session.map { live($0, store: store) },
                 restSeconds: store.restSeconds, recent: full ? recent(store) : [], note: note)
    }

    /// Today's from the plan, the routines, then the plan's other days.
    static func starts(_ store: Store) -> [WatchGym.Start] {
        var out: [WatchGym.Start] = []
        let plan: WorkoutPlan? = store.workoutPlan
        // (in order, the one up now, unless today's is done: 4 Dec)
        let items: [PlanItem] = plan?.items(on: store.today, today: store.today) ?? []
        let todays: PlanSession? = items.compactMap { (x: PlanItem) -> PlanSession? in if case .session(let s) = x { return s } else { return nil } }.first
        if let p = todays {
            out.append(WatchGym.Start(id: "plan:\(p.id)", name: p.name.isEmpty ? "Today's session" : p.name,
                                      line: "Today in your plan · \(store.moves(of: p).count)", today: true))
        }
        for r in store.routines.prefix(8) {
            let name: String = str(r["name"])
            let n: Int = list(r["exercises"]).count
            out.append(WatchGym.Start(id: str(r["id"]), name: name.isEmpty ? "Routine" : name,
                                      line: lastDone(name, store: store) ?? "\(n) exercise\(n == 1 ? "" : "s")", today: false))
        }
        for p in plan?.sessions ?? [] where p.id != todays?.id {
            guard !out.contains(where: { $0.name.lowercased() == p.name.lowercased() }) else { continue }
            out.append(WatchGym.Start(id: "plan:\(p.id)", name: p.name.isEmpty ? "Plan session" : p.name,
                                      line: lastDone(p.name, store: store) ?? "In your plan · \(weekday(p.weekday))", today: false))
        }
        return out
    }

    /// "Last done Monday", from the newest workout of that name with lifts in it.
    static func lastDone(_ name: String, store: Store) -> String? {
        let key: String = name.lowercased()
        guard !key.isEmpty else { return nil }
        let match: (JSON) -> Bool = { (w: JSON) -> Bool in str(w["name"]).lowercased() == key && !list(w["lifts"]).isEmpty }
        if store.todayWorkouts.contains(where: match) { return "Last done today" }
        guard let p = store.pastWorkouts.filter({ match($0.workout) }).max(by: { $0.date < $1.date }) else { return nil }
        return "Last done " + dayWord(p.date, today: store.today)
    }

    /// yesterday, Monday (this last week), or 12 Nov.
    static func dayWord(_ date: String, today: String) -> String {
        if date == DayKey.shift(today, days: -1) { return "yesterday" }
        if date >= DayKey.shift(today, days: -6) { return weekday(DayKey.weekday(date)) }
        return DayKey.date(date).formatted(.dateTime.day().month(.abbreviated))
    }

    /// 0 Sunday … 6 Saturday.
    static func weekday(_ d: Int) -> String {
        let names: [String] = Calendar.current.weekdaySymbols
        return names.indices.contains(d) ? names[d] : ""
    }

    /// Exercises done lately, newest first; a few common ones before there are any.
    static func recent(_ store: Store) -> [String] {
        let records: [JSON] = dict(store.doc["exercises"]).values.compactMap { $0 as? JSON }
        let names: [String] = records.sorted { str($0["lastUsed"]) > str($1["lastUsed"]) }.map { str($0["name"]) }.filter { !$0.isEmpty }
        if !names.isEmpty { return Array(names.prefix(15)) }
        return ["Bench press", "Squat", "Deadlift", "Lat pulldown", "Overhead press", "Dumbbell row", "Leg press", "Plank"]
    }

    /// Last time's sets and the best set, worked out once per exercise per session (they read all of History).
    private static var memo: (session: Double, lines: [String: (last: [String], best: String, aim: String?)]) = (0, [:])

    static func live(_ s: LiveSession, store: Store) -> WatchGym.Live {
        if memo.session != s.startedAt { memo = (s.startedAt, [:]) }
        let lifts: [WatchGym.Lift] = s.exercises.map { (e: LiveExercise) -> WatchGym.Lift in
            let key: String = e.name.lowercased()
            let lines: (last: [String], best: String, aim: String?)
            if let m = memo.lines[key] { lines = m } else {
                let last: [String] = (store.lastSets(e.name) ?? []).map { setText(kg: $0.kg, reps: $0.reps) }
                let b: JSON? = store.exercise(e.name)?["bestSet"] as? JSON
                let best: String = b.map { setText(kg: num($0["kg"]) ?? 0, reps: num($0["reps"]) ?? 0) } ?? ""
                // going up today: the plan's own aim for its moves, theirs for a routine's
                var t: Target? = nil
                if let rid = s.routineId, rid.hasPrefix("plan:"), let plan = store.workoutPlan, let ps = plan.sessions.first(where: { "plan:\($0.id)" == rid }),
                   let m = ps.moves.first(where: { $0.exercise.lowercased() == key }) { t = store.target(for: m, plan: plan) }
                if t == nil { t = store.ownTarget(e.name) }
                let aim: String? = t.flatMap { $0.up && $0.kg > 0 ? "Go up to \(Fmt.kg($0.kg)) kg" : nil }
                lines = (last, best, aim)
                memo.lines[key] = lines
            }
            return WatchGym.Lift(name: e.name.isEmpty ? "Exercise" : e.name,
                                 sets: e.sets.map { WatchGym.LiftSet(reps: $0.reps, kg: $0.kg, done: $0.done, pb: $0.pb) },
                                 last: e.sets.indices.map { $0 < lines.last.count ? lines.last[$0] : "" },
                                 best: lines.best,
                                 step: Progression.step(e.name, kg: e.sets.first?.kg ?? 0), aim: lines.aim)
        }
        return WatchGym.Live(startedAt: s.startedAt, name: sessionName(s, store: store), restUntil: s.restUntil, lifts: lifts)
    }

    private static func setText(kg: Double, reps: Double) -> String {
        kg > 0 ? "\(Fmt.kg(kg)) × \(Fmt.one(reps))" : "\(Fmt.one(reps)) reps"
    }

    /// As SessionView's Finish names it.
    static func sessionName(_ s: LiveSession, store: Store) -> String {
        let own: String = s.name.trimmingCharacters(in: .whitespaces)
        if !own.isEmpty { return own }
        let routine: String? = s.routineId.flatMap { id in store.routines.first { str($0["id"]) == id }.map { str($0["name"]) } }
        return routine.flatMap { $0.isEmpty ? nil : $0 } ?? "Gym session"
    }

    // MARK: what the watch did

    static func apply(_ a: WatchGymAction, store: Store) -> WatchGym {
        let now: Double = Double(nowMs())
        if a.kind == .start {
            // one already going (started on the phone, or a second tap): the watch goes to that one
            guard store.session == nil else { return gym(store) }
            let id: String = a.start ?? "empty"
            if id.hasPrefix("plan:"), let plan = store.workoutPlan, let ps = plan.sessions.first(where: { "plan:\($0.id)" == id }) {
                store.startPlanSession(ps, plan: plan)
            } else if let r = store.routines.first(where: { str($0["id"]) == id }) {
                store.startSession(r)
            } else {
                store.startSession(nil)
            }
            changed()
            return gym(store)
        }
        guard var s = store.session, let at = a.startedAt, Int(s.startedAt) == Int(at) else {
            return gym(store, note: "That session was finished on your iPhone.")
        }
        var note: String?
        switch a.kind {
        case .tick:
            guard let i = a.lift, let j = a.set, s.exercises.indices.contains(i), s.exercises[i].sets.indices.contains(j) else { break }
            var set: LiveSet = s.exercises[i].sets[j]
            let oldKg: Double = set.kg, oldReps: Double = set.reps
            if let kg = a.kg { set.kg = max(0, kg) }
            if let reps = a.reps { set.reps = max(1, reps) }
            if set.reps <= 0 { set.reps = 1 }
            set.done = true; set.pb = false; set.setPb = false
            s.lastAt = now
            s.restUntil = now + Double(store.rest(for: s.exercises[i].name) * 1000)
            SessionView.remindIfIdle()
            // a new best, as SessionView finds one
            let name: String = s.exercises[i].name
            if let best = store.setBest(name, index: j, set: set, in: s) {
                set.pb = true; set.setPb = best.setOnly
                note = best.said
            }
            s.exercises[i].sets[j] = set
            // a changed weight or rep count carries on to the later sets that still had the old number
            for k in s.exercises[i].sets.indices where k > j && !s.exercises[i].sets[k].done {
                if set.kg != oldKg, s.exercises[i].sets[k].kg == oldKg { s.exercises[i].sets[k].kg = set.kg }
                if set.reps != oldReps, s.exercises[i].sets[k].reps == oldReps { s.exercises[i].sets[k].reps = set.reps }
            }
        case .rest:
            if let r = s.restUntil, let d = a.seconds { s.restUntil = max(now + 1000, r + d * 1000) }
        case .skipRest:
            s.restUntil = nil
        case .add:
            let name: String = (a.exercise ?? "").trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { s.exercises.append(store.liveExercise(name)) }
        case .discard:
            SessionView.cancelIdleReminder()
            store.saveSession(nil)
            changed()
            return gym(store)
        case .finish:
            let w: JSON = finish(s, a: a, store: store)
            changed()
            let sets: Int = list(w["lifts"]).reduce(0) { $0 + Int(num($1["sets"]) ?? 0) }
            return gym(store, note: "Saved: \(str(w["name"])), \(sets) set\(sets == 1 ? "" : "s")")
        case .start:
            break
        }
        store.saveSession(s)
        changed()
        return gym(store, note: note)
    }

    /// As SessionView's Finish: the time from start to now (or to the last set, when it was left running), the
    /// watch's calories and heart rate, and the routine keeping up when nothing in it changed but the numbers.
    private static func finish(_ s: LiveSession, a: WatchGymAction, store: Store) -> JSON {
        SessionView.cancelIdleReminder()
        let end: Double = s.looksForgotten ? (s.lastAt ?? s.startedAt) : Double(nowMs())
        let minutes: Int = max(1, Int((end - s.startedAt) / 60000))
        let name: String = sessionName(s, store: store)
        var extra: JSON = ["watch": true]
        if let k = a.kcal, k >= 1 { extra["kcalFrom"] = "watch"; extra["kcal"] = k.rounded() }
        let heart: [HRSample] = (a.heart ?? []).map { HRSample(t: $0.t, bpm: $0.bpm) }
        if let h = HeartData.summary(heart) { extra["hrAvg"] = h.avg; extra["hrMax"] = h.max }
        let w: JSON = store.finish(s, minutes: minutes, name: name, extra: extra)
        HeartStore.save(heart, id: str(w["id"]))
        if let id = s.routineId, let r = store.routines.first(where: { str($0["id"]) == id }) {
            let exercises: [JSON] = Store.routineExercises(s)
            if !exercises.isEmpty, Store.routineChanges(from: r, to: exercises, name: name).isEmpty {
                store.updateRoutine(r, name: str(r["name"]), exercises: exercises)
            }
        }
        return w
    }

    private static func changed() { NotificationCenter.default.post(name: .watchSession, object: nil) }

    // MARK: a run from the watch

    /// A run, ride, walk or hike done on the watch: into Workouts on the day it started, with its map, each
    /// kilometre, the climb and heart rate, the watch's calories. Once only, however many times it's delivered.
    static func receive(_ r: WatchRun, store: Store) {
        guard let kind = MoveKind(rawValue: r.kind), r.seconds >= 30 else { return }
        let key: String = r.health ?? "watch-\(Int(r.start.timeIntervalSince1970))"
        var seen: [String] = UserDefaults.standard.stringArray(forKey: "watch.runs") ?? []
        guard !seen.contains(key) else { return }
        seen.append(key)
        UserDefaults.standard.set(Array(seen.suffix(200)), forKey: "watch.runs")
        // Health's copy of it is this one: the plan's tick doesn't bring it in again
        if let h = r.health {
            var ticked: [String] = UserDefaults.standard.stringArray(forKey: "health.ticked") ?? []
            ticked.append(h)
            UserDefaults.standard.set(ticked, forKey: "health.ticked")
        }
        let route: [RoutePoint] = r.route.map { RoutePoint(lat: $0.lat, lon: $0.lon, t: $0.t, run: true, gap: $0.gap, alt: $0.alt) }
        let heart: [HRSample] = r.heart.map { HRSample(t: $0.t, bpm: $0.bpm) }
        let id: String = uid()
        var w: JSON = ["id": id, "type": kind.type, "name": kind.title, "minutes": max(1, Int((r.seconds / 60).rounded())), "effort": "moderate",
                       "kcal": max(0, r.kcal.rounded()), "kcalFrom": "watch", "watch": true, "lifts": [Any](), "at": ISO.now(),
                       "start": ISO.at(r.start), "end": ISO.at(r.end), "tracked": true]
        let mapped: Double = route.count > 1 ? RouteMath.meters(route) : 0
        if mapped >= 50 {
            w["km"] = (mapped / 10).rounded() / 100
            w["splits"] = RouteMath.splits(route).map { (s: (km: Double, seconds: Double)) -> JSON in ["km": (s.km * 100).rounded() / 100, "s": s.seconds.rounded()] }
            let up: Double = RouteMath.climb(route)
            if up >= 1 { w["climb"] = up.rounded() }
            RouteStore.save(route, id: id)
        } else if r.meters >= 50 {
            w["km"] = (r.meters / 10).rounded() / 100
        }
        if let s = HeartData.summary(heart) { w["hrAvg"] = s.avg; w["hrMax"] = s.max }
        HeartStore.save(heart, id: id)
        var op: JSON = ["type": "logWorkout", "workout": w]
        let day: String = DayKey.string(r.start)
        if day < store.today { op["date"] = day }
        store.perform(op)
    }
}
