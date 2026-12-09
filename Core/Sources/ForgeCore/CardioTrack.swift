import Foundation

/// One location fix of a cardio session.
public struct TrackPoint: Codable, Sendable, Equatable {
    public var latitude: Double
    public var longitude: Double
    /// Milliseconds since 1970.
    public var at: Int64
    /// How far off the fix may be, in meters (smaller is better).
    public var accuracy: Double

    public init(latitude: Double, longitude: Double, at: Int64, accuracy: Double = 5) {
        self.latitude = latitude; self.longitude = longitude; self.at = at; self.accuracy = accuracy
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
    public private(set) var distanceMeters: Double = 0
    /// The fixes that counted, in order.
    public private(set) var points: [TrackPoint] = []
    /// The last good fix, which the next step is measured from. Cleared by a pause, so walking somewhere while paused
    /// adds no distance.
    private var last: TrackPoint?

    public init(startedAt: Int64) { self.startedAt = startedAt }

    public var isPaused: Bool { pausedAt != nil }

    /// Time spent moving up to `now`, in seconds.
    public func movingSeconds(at now: Int64) -> Int {
        let paused = pausedMillis + (pausedAt.map { max(0, now - $0) } ?? 0)
        return Int(max(0, now - startedAt - paused) / 1000)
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
            last = point
            points.append(point)
            return
        }
        guard point.at > last.at else { return }
        let step = Self.meters(from: last, to: point)
        if step / (Double(point.at - last.at) / 1000) > Self.fastestSpeed { return }
        distanceMeters += step
        self.last = point
        points.append(point)
    }

    /// Distance over the earth's surface (haversine).
    public static func meters(from a: TrackPoint, to b: TrackPoint) -> Double {
        let r = 6_371_000.0
        let dLat = (b.latitude - a.latitude) * .pi / 180, dLon = (b.longitude - a.longitude) * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(a.latitude * .pi / 180) * cos(b.latitude * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, sqrt(h)))
    }
}
