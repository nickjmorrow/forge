import Foundation

/// One location fix of a cardio session.
public struct TrackPoint: Codable, Sendable, Equatable {
    public var latitude: Double
    public var longitude: Double
    /// Milliseconds since 1970.
    public var at: Int64
    /// How far off the fix may be, in meters (smaller is better).
    public var accuracy: Double
    /// The first fix after a pause: the way from the fix before it was not run, so splits leave it out.
    public var resumed: Bool?

    public init(latitude: Double, longitude: Double, at: Int64, accuracy: Double = 5, resumed: Bool? = nil) {
        self.latitude = latitude; self.longitude = longitude; self.at = at; self.accuracy = accuracy; self.resumed = resumed
    }
}

/// The running sums of a cardio session: time spent moving (pauses left out) and, outdoors, distance from location fixes.
/// Plain value logic with no clock or sensors, so the phone and the Watch keep a session the same way and tests can
/// feed it made-up tracks.
public struct CardioTrack: Codable, Sendable, Equatable {
    /// Fixes worse than this are left out.
    public static let worstAccuracy = 30.0
    /// A step faster than this (m/s, a fast sprint) is a GPS jump, not movement.
    public static let fastestSpeed = 12.0

    public private(set) var startedAt: Int64
    /// Set while paused: when the pause began.
    public private(set) var pausedAt: Int64?
    /// Milliseconds spent paused before the current pause.
    public private(set) var pausedMillis: Int64 = 0
    /// Time typed in, as the difference from the stopwatch: the stopwatch carries on from the typed time.
    public private(set) var typedOffsetMillis: Int64?
    /// Outdoors the fixes add to this; it can also be typed (a treadmill's reading, a run done without the phone), and
    /// fixes then carry on from the typed distance.
    public private(set) var distanceMeters: Double = 0
    /// The fixes that counted, in order.
    public private(set) var points: [TrackPoint] = []
    /// The last good fix, which the next step is measured from. Cleared by a pause, so walking somewhere while paused
    /// adds no distance.
    private var last: TrackPoint?

    public init(startedAt: Int64) { self.startedAt = startedAt }

    public var isPaused: Bool { pausedAt != nil }

    /// Time spent moving up to `now`, in seconds, from the typed time when there is one.
    public func movingSeconds(at now: Int64) -> Int {
        Int(max(0, stopwatchMillis(at: now) + (typedOffsetMillis ?? 0)) / 1000)
    }

    private func stopwatchMillis(at now: Int64) -> Int64 {
        let paused = pausedMillis + (pausedAt.map { max(0, now - $0) } ?? 0)
        return max(0, now - startedAt - paused)
    }

    /// Sets the time to `seconds` at `now`; a running stopwatch carries on from it, a paused one stays there.
    public mutating func setMovingSeconds(_ seconds: Int, at now: Int64) {
        typedOffsetMillis = Int64(max(0, seconds)) * 1000 - stopwatchMillis(at: now)
    }

    /// Sets the distance; fixes still to come add to it.
    public mutating func setDistance(meters: Double) {
        distanceMeters = max(0, meters)
    }

    /// Seconds per kilometer over the whole session, or nil before there is distance to measure.
    public func pace(at now: Int64) -> Double? {
        guard distanceMeters >= 10 else { return nil }
        return Double(movingSeconds(at: now)) / (distanceMeters / 1000)
    }

    public mutating func pause(at now: Int64) {
        guard pausedAt == nil else { return }
        pausedAt = now
        last = nil
    }

    public mutating func resume(at now: Int64) {
        guard let p = pausedAt else { return }
        pausedMillis += max(0, now - p)
        pausedAt = nil
    }

    /// Adds a fix: counted unless paused, too inaccurate, out of order or a jump no runner makes.
    public mutating func add(_ point: TrackPoint) {
        guard pausedAt == nil, point.accuracy <= Self.worstAccuracy else { return }
        guard let last else {
            var first = point
            if !points.isEmpty { first.resumed = true }
            last = first
            points.append(first)
            return
        }
        guard point.at > last.at else { return }
        let step = Self.meters(from: last, to: point)
        if step / (Double(point.at - last.at) / 1000) > Self.fastestSpeed { return }
        distanceMeters += step
        self.last = point
        points.append(point)
    }

    /// The session as a workout ended at `endedAt`: titled after its routine, one completed set of the routine's first
    /// exercise with the moving time and the distance (tracked or typed), and outdoors the route. The phone and the Watch both save this.
    public func workout(routine: Routine, place: CardioPlace, endedAt: Int64, id: String = UUID().uuidString) -> Workout {
        let outdoors = place == .outdoor && distanceMeters > 0
        let set = SetEntry(durationSeconds: movingSeconds(at: endedAt), distanceMeters: distanceMeters > 0 ? distanceMeters.rounded() : nil, completed: true)
        let blocks = routine.exercises.first.map { [ExerciseBlock(exerciseID: $0.exerciseID, sets: [set])] } ?? []
        return Workout(id: id, title: routine.title, startedAt: startedAt, endedAt: endedAt, routineID: routine.id, exercises: blocks,
                       kind: .cardio, place: place, route: outdoors && points.count > 1 ? points : nil)
    }

    /// Distance over the earth's surface (haversine).
    public static func meters(from a: TrackPoint, to b: TrackPoint) -> Double {
        let r = 6_371_000.0
        let dLat = (b.latitude - a.latitude) * .pi / 180, dLon = (b.longitude - a.longitude) * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(a.latitude * .pi / 180) * cos(b.latitude * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, sqrt(h)))
    }
}

/// The time taken over each whole mile or kilometer of a route.
public struct Split: Codable, Sendable, Equatable {
    /// The distance this split covers: a whole unit, or what was left at the end.
    public var meters: Double
    public var seconds: Double

    public init(meters: Double, seconds: Double) { self.meters = meters; self.seconds = seconds }
}

public enum Splits {
    /// A last part shorter than this many meters is too short to be worth showing.
    public static let shortestLastPart = 50.0

    /// Splits of `unitMeters` (1609.344 for miles, 1000 for kilometers) along a route. Steps into a fix marked `resumed`
    /// were not run (a pause), so they count neither distance nor time.
    public static func of(_ route: [TrackPoint], unitMeters: Double) -> [Split] {
        var splits: [Split] = []
        var meters = 0.0, seconds = 0.0
        for (a, b) in zip(route, route.dropFirst()) where b.resumed != true {
            var stepMeters = CardioTrack.meters(from: a, to: b)
            var stepSeconds = Double(b.at - a.at) / 1000
            // A step can finish one split and start the next: give the split the share of the step's time it needs.
            while meters + stepMeters >= unitMeters, stepMeters > 0 {
                let share = (unitMeters - meters) / stepMeters
                splits.append(Split(meters: unitMeters, seconds: seconds + stepSeconds * share))
                stepMeters -= unitMeters - meters
                stepSeconds *= 1 - share
                meters = 0; seconds = 0
            }
            meters += stepMeters
            seconds += stepSeconds
        }
        if meters >= shortestLastPart { splits.append(Split(meters: meters, seconds: seconds)) }
        return splits
    }
}

/// Pauses a run when the runner stops (at a light, say) and resumes it when they move again. Plain logic fed the
/// speed of each location fix, so it is the same on any device and testable. A pause the runner chose is never ended by it.
public struct AutoPause: Sendable, Equatable {
    public enum Action: Sendable, Equatable { case pause, resume }

    /// Slower than this (m/s, a slow shuffle) counts as stopped.
    public static let stoppedBelow = 0.6
    /// Moving again once faster than this (m/s, a walk).
    public static let movingAbove = 1.2
    /// Stopped for this long (ms) before pausing, so a stumble or a turn doesn't.
    public static let stoppedFor: Int64 = 5000

    private var slowSince: Int64?
    /// True while a pause it started is on.
    public private(set) var isAutoPaused = false

    public init() {}

    /// What to do after a fix with this speed (nil: unknown) at this time.
    public mutating func update(speed: Double?, at now: Int64, isPaused: Bool) -> Action? {
        guard let speed, speed >= 0 else { return nil }
        if isPaused {
            guard isAutoPaused, speed > Self.movingAbove else { return nil }
            isAutoPaused = false
            slowSince = nil
            return .resume
        }
        isAutoPaused = false
        guard speed < Self.stoppedBelow else {
            slowSince = nil
            return nil
        }
        let since = slowSince ?? now
        slowSince = since
        guard now - since >= Self.stoppedFor else { return nil }
        slowSince = nil
        isAutoPaused = true
        return .pause
    }
}
