import Foundation
import HealthKit
import CoreLocation
import WatchKit

/// The watch's workout (4 Dec): an Apple Health workout session, as Apple's Workout app runs one, so the app stays up
/// with the wrist down and the heart rate and calories come in live. For a gym session it's only that; for a run,
/// ride, walk or hike, GPS too, for the distance, the pace now and the route, which is saved with the workout.
@MainActor
final class WorkoutEngine: NSObject, ObservableObject {
    static let shared = WorkoutEngine()
    let health = HKHealthStore()

    @Published private(set) var running = false
    @Published private(set) var paused = false
    /// "gym", or a run's kind ("run", "ride", "walk", "hike").
    @Published private(set) var kind = ""
    @Published private(set) var bpm: Double = 0
    @Published private(set) var kcal: Double = 0
    @Published private(set) var meters: Double = 0
    /// Speed now (metres a second), over the last few fixes.
    @Published private(set) var speed: Double = 0
    /// Where the speed now sits against the run so far, 1 its fastest, 0 its slowest (the map's colours); nil early on.
    @Published private(set) var fast: Double?

    private(set) var start: Date?
    private(set) var beats: [WatchBeat] = []
    private(set) var points: [WatchPoint] = []
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var routeBuilder: HKWorkoutRouteBuilder?
    private var location: CLLocationManager?
    private var speeds: [Double] = []
    private var lately: [Double] = []
    private var gapNext = false
    private var lastBeat: Double = -10

    /// Moving time: pauses left out.
    func elapsed(at d: Date) -> TimeInterval { builder?.elapsedTime(at: d) ?? 0 }

    private func authorise(route: Bool) async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        var share: Set<HKSampleType> = [HKObjectType.workoutType(), HKQuantityType(.activeEnergyBurned),
                                        HKQuantityType(.distanceWalkingRunning), HKQuantityType(.distanceCycling)]
        if route { share.insert(HKSeriesType.workoutRoute()) }
        let read: Set<HKObjectType> = [HKObjectType.workoutType(), HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned),
                                       HKQuantityType(.distanceWalkingRunning), HKQuantityType(.distanceCycling)]
        do { try await health.requestAuthorization(toShare: share, read: read) } catch { return false }
        return health.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized
    }

    /// A gym session (indoors, no GPS) or a run's kind (outdoors, with GPS). Nil when it's going; otherwise what to show.
    func begin(_ kind: String) async -> String? {
        guard session == nil else { return self.kind == kind ? nil : "Finish the workout that's going first." }
        let outdoor: Bool = kind != "gym"
        guard await authorise(route: outdoor) else {
            return "Cheat Days needs Apple Health to time workouts. Allow it in the Health app on your iPhone: Sharing, Apps, Cheat Days."
        }
        let config = HKWorkoutConfiguration()
        config.activityType = Self.activity(kind)
        config.locationType = outdoor ? .outdoor : .indoor
        do {
            let s = try HKWorkoutSession(healthStore: health, configuration: config)
            let b: HKLiveWorkoutBuilder = s.associatedWorkoutBuilder()
            b.dataSource = HKLiveWorkoutDataSource(healthStore: health, workoutConfiguration: config)
            s.delegate = self
            b.delegate = self
            clear()
            let now = Date()
            s.startActivity(with: now)
            try await b.beginCollection(at: now)
            session = s; builder = b; start = now
            self.kind = kind
            running = true
            if outdoor { startLocation() }
            return nil
        } catch {
            return "Couldn't start the workout. Try again."
        }
    }

    static func activity(_ kind: String) -> HKWorkoutActivityType {
        switch kind {
        case "run": .running
        case "ride": .cycling
        case "walk": .walking
        case "hike": .hiking
        default: .traditionalStrengthTraining
        }
    }

    func pause() { session?.pause() }
    func resume() { session?.resume() }

    /// What a finished workout came to.
    struct Ended {
        let start: Date, end: Date, seconds: Double, meters: Double, kcal: Double
        let route: [WatchPoint], heart: [WatchBeat], health: String?
    }

    /// Done: saved to Apple Health, with its route when it has one.
    func finish() async -> Ended? {
        guard let s = session, let b = builder, let started = start else { return nil }
        let end = Date()
        let seconds: Double = b.elapsedTime(at: end)
        stopLocation()
        s.end()
        var id: String?
        do {
            try await b.endCollection(at: end)
            if let w = try await b.finishWorkout() {
                id = w.uuid.uuidString
                if let r = routeBuilder, points.count > 1 { _ = try? await r.finishRoute(with: w, metadata: nil) }
            }
        } catch {}
        let routeMeters: Double = Self.length(points)
        let out = Ended(start: started, end: end, seconds: seconds, meters: max(meters, routeMeters), kcal: kcal,
                        route: points, heart: beats, health: id)
        session = nil; builder = nil; routeBuilder = nil
        running = false; paused = false
        return out
    }

    /// Thrown away: nothing saved.
    func discard() {
        stopLocation()
        session?.end()
        builder?.discardWorkout()
        routeBuilder?.discard()
        session = nil; builder = nil; routeBuilder = nil
        running = false; paused = false
        clear()
    }

    private func clear() {
        bpm = 0; kcal = 0; meters = 0; speed = 0; fast = nil
        beats = []; points = []; speeds = []; lately = []; gapNext = false; lastBeat = -10; start = nil
    }

    // MARK: GPS

    private func startLocation() {
        let m = CLLocationManager()
        m.delegate = self
        m.activityType = kind == "ride" ? .otherNavigation : .fitness
        m.desiredAccuracy = kCLLocationAccuracyBest
        m.distanceFilter = 3
        if m.authorizationStatus == .notDetermined { m.requestWhenInUseAuthorization() }
        m.startUpdatingLocation()
        location = m
        if health.authorizationStatus(for: HKSeriesType.workoutRoute()) == .sharingAuthorized {
            routeBuilder = HKWorkoutRouteBuilder(healthStore: health, device: nil)
        }
    }

    private func stopLocation() {
        location?.stopUpdatingLocation()
        location = nil
    }

    private func took(_ fixes: [CLLocation]) {
        guard running, start != nil else { return }
        let good: [CLLocation] = fixes.filter { $0.horizontalAccuracy > 0 && $0.horizontalAccuracy <= 25 }
        guard !good.isEmpty else { return }
        if paused { gapNext = true; return }
        for l in good {
            let t: Double = elapsed(at: l.timestamp)
            points.append(WatchPoint(lat: l.coordinate.latitude, lon: l.coordinate.longitude, t: max(0, t),
                                     alt: l.verticalAccuracy > 0 ? l.altitude : nil, gap: gapNext))
            gapNext = false
            if l.speed >= 0 {
                lately = Array((lately + [l.speed]).suffix(5))
                if l.speed > 0.3 { speeds.append(l.speed) }
            }
        }
        routeBuilder?.insertRouteData(good) { _, _ in }
        speed = lately.isEmpty ? 0 : lately.reduce(0, +) / Double(lately.count)
        // against the run so far, as the map colours it: its tenth slowest to its tenth fastest
        if speeds.count >= 20 {
            let sorted: [Double] = speeds.sorted()
            let lo: Double = sorted[Int(Double(sorted.count - 1) * 0.1)], hi: Double = sorted[Int(Double(sorted.count - 1) * 0.9)]
            fast = hi - lo < 0.05 ? 0.5 : min(1, max(0, (speed - lo) / (hi - lo)))
        }
        if meters <= 0 || kind == "hike" { meters = max(meters, Self.length(points)) }
    }

    /// The route's length, pauses not counted.
    static func length(_ p: [WatchPoint]) -> Double {
        guard p.count > 1 else { return 0 }
        var m: Double = 0
        for i in 1..<p.count where !p[i].gap {
            m += CLLocation(latitude: p[i - 1].lat, longitude: p[i - 1].lon).distance(from: CLLocation(latitude: p[i].lat, longitude: p[i].lon))
        }
        return m
    }

    // MARK: what Health measures

    private func collected(_ b: HKLiveWorkoutBuilder) {
        let hr: HKQuantityType = HKQuantityType(.heartRate)
        if let q = b.statistics(for: hr)?.mostRecentQuantity() {
            bpm = q.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
            let t: Double = elapsed(at: Date())
            if bpm > 0, t - lastBeat >= 5 { beats.append(WatchBeat(t: t, bpm: bpm.rounded())); lastBeat = t }
        }
        if let q = b.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity() { kcal = q.doubleValue(for: .kilocalorie()) }
        let distance: HKQuantityType = kind == "ride" ? HKQuantityType(.distanceCycling) : HKQuantityType(.distanceWalkingRunning)
        if let q = b.statistics(for: distance)?.sumQuantity() { meters = max(meters, q.doubleValue(for: .meter())) }
    }
}

extension WorkoutEngine: HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate, CLLocationManagerDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        Task { @MainActor in
            self.paused = toState == .paused
            if toState == .paused { self.gapNext = true }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        Task { @MainActor in self.collected(workoutBuilder) }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in self.took(locations) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

/// mm:ss, or h:mm:ss past the hour.
enum Clock {
    static func text(_ seconds: Double) -> String {
        let s: Int = max(0, Int(seconds))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}
