import ForgeCore
import Foundation

/// One stretch of a run typed in afterwards: what the treadmill showed when it stopped. A run is usually one section;
/// a treadmill that was reset part-way (a break) gives a second.
public struct RunSection: Equatable, Identifiable, Sendable {
    public let id: UUID
    public var seconds: Int?
    public var meters: Double?

    public init(id: UUID = UUID(), seconds: Int? = nil, meters: Double? = nil) { self.id = id; self.seconds = seconds; self.meters = meters }

    public var isEmpty: Bool { (seconds ?? 0) <= 0 && (meters ?? 0) <= 0 }
}

/// An indoor run is logged by typing it in, not by a running clock. It is saved as every cardio session is: a workout
/// whose first exercise holds the time and distance, here one set per section. Nothing new is stored, so a run saved
/// before sections existed reads as one section, and every device and the hub read a run with several as they always
/// read a workout with several sets; totals are sums over the sets.
public enum IndoorRun {
    /// The sections of a saved run: the sets of its first exercise.
    public static func sections(of workout: Workout) -> [RunSection] {
        (workout.exercises.first?.sets ?? []).map { RunSection(seconds: $0.durationSeconds, meters: $0.distanceMeters) }
    }

    public static func totalSeconds(_ sections: [RunSection]) -> Int { sections.reduce(0) { $0 + max(0, $1.seconds ?? 0) } }
    public static func totalMeters(_ sections: [RunSection]) -> Double { sections.reduce(0) { $0 + max(0, $1.meters ?? 0) } }

    /// Minutes and seconds per mile or kilometer, "9'41\""; nil without both a time and a distance.
    public static func pace(seconds: Int?, meters: Double?, unit: WeightUnit) -> String? {
        guard let seconds, let meters, seconds > 0, meters > 0 else { return nil }
        let perUnit = Int((Double(seconds) / meters * (unit == .lb ? Units.metersPerMile : 1000)).rounded())
        return "\(perUnit / 60)'\(String(format: "%02d", perUnit % 60))\""
    }

    /// The run to save: a new one ending now and as long as its sections, or `editing` (today's run, opened again to add
    /// a section) with its sets replaced. Empty sections are left out; nil when nothing was typed or the routine has no
    /// exercise to hold the numbers.
    public static func workout(routine: Routine, sections: [RunSection], editing: Workout? = nil, now: Date = Date()) -> Workout? {
        let sets = sections.filter { !$0.isEmpty }.map {
            SetEntry(durationSeconds: $0.seconds.flatMap { $0 > 0 ? $0 : nil }, distanceMeters: $0.meters.flatMap { $0 > 0 ? $0.rounded() : nil }, completed: true)
        }
        guard !sets.isEmpty else { return nil }
        let end = Int64((now.timeIntervalSince1970 * 1000).rounded())
        if var run = editing, !run.exercises.isEmpty {
            run.exercises[0].sets = sets
            return run
        }
        guard let exerciseID = routine.exercises.first?.exerciseID else { return nil }
        let seconds = sets.reduce(0) { $0 + ($1.durationSeconds ?? 0) }
        return Workout(title: routine.title, startedAt: end - Int64(seconds) * 1000, endedAt: end, routineID: routine.id,
                       exercises: [ExerciseBlock(exerciseID: exerciseID, sets: sets)], kind: .cardio, place: .indoor)
    }
}
