import CoreLocation
import ForgeCore
import Foundation
import HealthKit
import WatchKit

/// A run recorded on the Watch: a HealthKit workout session (heart rate, saving to Apple Health), and outdoors the GPS
/// through the same `CardioTrack` the phone uses (distance, pace, route) plus a HealthKit route. Stops on its own when the
/// runner stops and starts again when they move; taps the wrist at each mile (or kilometer).
@Observable @MainActor
final class WatchRun: NSObject {
    let routine: Routine
    let place: CardioPlace
    let unitMeters: Double
    private(set) var track: CardioTrack
    private(set) var heartRate: Double?
    private(set) var isEnded = false

    private let store: HKHealthStore
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var routeBuilder: HKWorkoutRouteBuilder?
    private let location = CLLocationManager()
    private var autoPause = AutoPause()
    private var unitsAnnounced = 0
    private var previous: CLLocation?
    private let id = UUID().uuidString

    init(routine: Routine, place: CardioPlace, unitMeters: Double, store: HKHealthStore, now: Date = Date()) {
        self.routine = routine; self.place = place; self.unitMeters = unitMeters; self.store = store
        track = CardioTrack(startedAt: Self.millis(now))
        super.init()
    }

    var isPaused: Bool { track.isPaused }
    var isAutoPaused: Bool { autoPause.isAutoPaused }
    func movingSeconds(now: Date = Date()) -> Int { track.movingSeconds(at: Self.millis(now)) }

    func start() {
        let config = HKWorkoutConfiguration()
        config.activityType = .running
        config.locationType = place == .outdoor ? .outdoor : .indoor
        do {
            let session = try HKWorkoutSession(healthStore: store, configuration: config)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: config)
            session.delegate = self
            builder.delegate = self
            let start = Date(timeIntervalSince1970: Double(track.startedAt) / 1000)
            session.startActivity(with: start)
            builder.beginCollection(withStart: start) { _, _ in }
            self.session = session; self.builder = builder
        } catch {
            // No HealthKit (permission not given yet): the run still records time and GPS, it just isn't in Apple Health.
        }
        guard place == .outdoor else { return }
        routeBuilder = HKWorkoutRouteBuilder(healthStore: store, device: nil)
        location.delegate = self
        location.activityType = .fitness
        location.desiredAccuracy = kCLLocationAccuracyBest
        if (Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String])?.contains("location") == true {
            location.allowsBackgroundLocationUpdates = true
        }
        location.requestWhenInUseAuthorization()
        location.startUpdatingLocation()
    }

    func pause(now: Date = Date()) {
        track.pause(at: Self.millis(now))
        session?.pause()
    }

    func resume(now: Date = Date()) {
        track.resume(at: Self.millis(now))
        session?.resume()
    }

    /// Ends the run, saves it to Apple Health (with its route) and gives back the workout Forge keeps.
    func end(now: Date = Date()) -> Workout {
        isEnded = true
        location.stopUpdatingLocation()
        let workout = track.workout(routine: routine, place: place, endedAt: Self.millis(now), id: id)
        session?.end()
        let routeBuilder = routeBuilder
        builder?.endCollection(withEnd: now) { [builder] _, _ in
            builder?.finishWorkout { saved, _ in
                guard let saved, let routeBuilder else { return }
                routeBuilder.finishRoute(with: saved, metadata: nil) { _, _ in }
            }
        }
        return workout
    }

    private func take(_ locations: [CLLocation]) {
        guard !isEnded else { return }
        var kept: [CLLocation] = []
        for l in locations {
            let at = Self.millis(l.timestamp)
            switch autoPause.update(speed: speed(of: l), at: at, isPaused: track.isPaused) {
            case .pause: pause(now: l.timestamp)
            case .resume: resume(now: l.timestamp)
            case nil: break
            }
            let before = track.points.count
            track.add(TrackPoint(latitude: l.coordinate.latitude, longitude: l.coordinate.longitude, at: at, accuracy: l.horizontalAccuracy))
            if track.points.count > before { kept.append(l) }
        }
        if !kept.isEmpty { routeBuilder?.insertRouteData(kept) { _, _ in } }
        let units = Int(track.distanceMeters / unitMeters)
        if units > unitsAnnounced {
            unitsAnnounced = units
            WKInterfaceDevice.current().play(.notification)
        }
    }

    /// The fix's own speed, or (GPS often gives none when standing still) the speed since the fix before it.
    private func speed(of l: CLLocation) -> Double? {
        defer { previous = l }
        if l.speed >= 0 { return l.speed }
        guard let previous, l.timestamp > previous.timestamp else { return nil }
        return l.distance(from: previous) / l.timestamp.timeIntervalSince(previous.timestamp)
    }

    private func heartRate(from builder: HKLiveWorkoutBuilder) {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        if let q = builder.statistics(for: HKQuantityType(.heartRate))?.mostRecentQuantity() { heartRate = q.doubleValue(for: bpm) }
    }

    static func millis(_ d: Date) -> Int64 { Int64((d.timeIntervalSince1970 * 1000).rounded()) }
}

extension WatchRun: CLLocationManagerDelegate {
    nonisolated func locationManager(_: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in self.take(locations) }
    }
}

extension WatchRun: HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutSession(_: HKWorkoutSession, didChangeTo _: HKWorkoutSessionState, from _: HKWorkoutSessionState, date _: Date) {}
    nonisolated func workoutSession(_: HKWorkoutSession, didFailWithError _: Error) {}
    nonisolated func workoutBuilderDidCollectEvent(_: HKLiveWorkoutBuilder) {}
    nonisolated func workoutBuilder(_ b: HKLiveWorkoutBuilder, didCollectDataOf _: Set<HKSampleType>) {
        Task { @MainActor in self.heartRate(from: b) }
    }
}
