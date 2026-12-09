import Foundation

/// What the phone and the Watch send each other over WatchConnectivity: the phone sends its cardio routines and the
/// distance unit as the application context; the Watch sends each finished run as user info. Plain property lists
/// holding JSON, so both sides read them the same way.
public enum WatchLink {
    public struct Context: Codable, Sendable, Equatable {
        public var routines: [Routine]
        /// Miles when true, kilometers when false: splits, the wrist tap and the pace follow it.
        public var usesMiles: Bool

        public init(routines: [Routine], usesMiles: Bool) { self.routines = routines; self.usesMiles = usesMiles }

        public var unitMeters: Double { usesMiles ? metersPerMile : 1000 }
    }

    public static let metersPerMile = 1609.344
    static let contextKey = "context", workoutKey = "workout"

    public static func message(_ context: Context) throws -> [String: Any] { [contextKey: try JSONEncoder().encode(context)] }

    public static func context(from message: [String: Any]) -> Context? {
        (message[contextKey] as? Data).flatMap { try? JSONDecoder().decode(Context.self, from: $0) }
    }

    public static func message(_ workout: Workout) throws -> [String: Any] { [workoutKey: try JSONEncoder().encode(workout)] }

    public static func workout(from message: [String: Any]) -> Workout? {
        (message[workoutKey] as? Data).flatMap { try? JSONDecoder().decode(Workout.self, from: $0) }
    }
}
