import ForgeCore
import Foundation
import Observation
#if os(iOS)
import CoreLocation
#endif

/// Where a cardio session's location fixes come from: the phone's GPS here, the Watch's in its own app.
@MainActor
public protocol LocationFeed: AnyObject {
    func start(_ onPoint: @escaping @MainActor (TrackPoint) -> Void)
    func stop()
}

/// A cardio session in progress, started from a cardio routine (Running (Outdoor), say): time, and outdoors distance and
/// pace from location fixes, with pause and resume. Time and distance can be typed at any moment: the stopwatch carries on
/// from a typed time and fixes add to a typed distance. The sums live in `CardioTrack`, so the Watch app keeps a session
/// the same way. Ending it gives the workout to save: the routine's title, its first exercise with one set of the time
/// (and distance) done.
@Observable @MainActor
public final class CardioSession {
    public let routine: Routine
    public let place: CardioPlace
    public private(set) var track: CardioTrack
    /// Controls hidden so a pocket or a sleeve can't pause or end it; held to unlock.
    public var isLocked = false
    /// Beats per minute from a heart-rate source (the Watch); the phone alone has none, and then it isn't shown.
    public var heartRate: Int?
    @ObservationIgnored private let feed: LocationFeed?

    public init(routine: Routine, place: CardioPlace, feed: LocationFeed?, now: Date = Date()) {
        self.routine = routine
        self.place = place
        self.feed = place == .outdoor ? feed : nil
        track = CardioTrack(startedAt: Self.millis(now))
        self.feed?.start { [weak self] point in self?.track.add(point) }
    }

    public var isPaused: Bool { track.isPaused }

    public func pause(now: Date = Date()) { track.pause(at: Self.millis(now)) }
    public func resume(now: Date = Date()) { track.resume(at: Self.millis(now)) }

    public func movingSeconds(now: Date = Date()) -> Int { track.movingSeconds(at: Self.millis(now)) }

    /// Sets the time; a running stopwatch carries on from it.
    public func setMovingSeconds(_ seconds: Int, now: Date = Date()) { track.setMovingSeconds(seconds, at: Self.millis(now)) }

    /// Sets the distance; outdoors the fixes still to come add to it.
    public func setDistance(meters: Double) { track.setDistance(meters: meters) }

    /// Stops the location feed and gives the finished session as a workout.
    public func end(now: Date = Date()) -> Workout {
        feed?.stop()
        return workout(endingAt: now)
    }

    /// The session as a workout, ended at `now`: completed, kind cardio, with this session's place.
    public func workout(endingAt now: Date) -> Workout {
        track.workout(routine: routine, place: place, endedAt: Self.millis(now))
    }

    static func millis(_ d: Date) -> Int64 { Int64((d.timeIntervalSince1970 * 1000).rounded()) }
}

#if os(iOS)
/// The phone's GPS as a location feed. Asks for location while in use the first time; keeps running with the screen off
/// (the app has the location background mode) and shows the blue indicator while it does.
@MainActor
public final class PhoneLocationFeed: NSObject, LocationFeed, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var onPoint: (@MainActor (TrackPoint) -> Void)?

    override public init() {
        super.init()
        manager.delegate = self
        manager.activityType = .fitness
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 3
    }

    public func start(_ onPoint: @escaping @MainActor (TrackPoint) -> Void) {
        self.onPoint = onPoint
        manager.requestWhenInUseAuthorization()
        // Allowed only when the app declares the location background mode; setting it otherwise stops the app.
        if (Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String])?.contains("location") == true {
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
        }
        manager.startUpdatingLocation()
    }

    public func stop() {
        manager.stopUpdatingLocation()
        onPoint = nil
    }

    public nonisolated func locationManager(_: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let points = locations.map {
            TrackPoint(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude,
                       at: Int64($0.timestamp.timeIntervalSince1970 * 1000), accuracy: $0.horizontalAccuracy < 0 ? 999 : $0.horizontalAccuracy)
        }
        Task { @MainActor in points.forEach { self.onPoint?($0) } }
    }
}
#endif
