import ForgeCore
import Foundation

/// How an exercise has gone over time: one number per session, for the measure chosen.
enum ExerciseProgress {
    enum Metric: String, CaseIterable, Identifiable {
        case estimatedMax, topWeight, reps, longest, distance

        var id: String { rawValue }

        var title: String {
            switch self {
            case .estimatedMax: "Est. max"
            case .topWeight: "Top weight"
            case .reps: "Reps"
            case .longest: "Longest"
            case .distance: "Distance"
            }
        }

        /// The measures that mean something for an exercise tracked this way, the first being the one shown to begin with.
        static func available(for tracking: TrackingType) -> [Metric] {
            switch tracking {
            case .weightReps, .weightedBodyweight, .assistedBodyweight: [.estimatedMax, .topWeight, .reps]
            case .repsOnly: [.reps]
            case .duration, .weightDuration: [.longest]
            case .distance, .distanceDuration: [.distance]
            }
        }
    }

    struct Point: Identifiable, Equatable {
        let date: Date
        let value: Double
        var id: Date { date }
    }

    /// One point per session that has the measure, oldest first. Warm-up sets and off days are left out; weights are kg,
    /// reps a session's total, a hold its longest in seconds, a distance its total in metres.
    static func points(_ sessions: [ExerciseSession], metric: Metric) -> [Point] {
        sessions.filter { !$0.offDay }.sorted { $0.startedAt < $1.startedAt }.compactMap { session in
            let sets = session.sets.filter { $0.type != .warmup && !$0.isRamp }
            let value: Double? = switch metric {
            case .estimatedMax: sets.compactMap { set in
                    guard let w = set.weightKg, let r = set.reps, r > 0 else { return nil }
                    return e1RM(weightKg: w, reps: r)
                }.max()
            case .topWeight: sets.filter { ($0.reps ?? 0) > 0 }.compactMap(\.weightKg).max()
            case .reps: sets.compactMap(\.reps).reduce(0, +).nonZero
            case .longest: sets.compactMap(\.durationSeconds).max().map(Double.init)
            case .distance: sets.compactMap(\.distanceMeters).reduce(0, +).nonZero
            }
            return value.map { Point(date: Date(timeIntervalSince1970: Double(session.startedAt) / 1000), value: $0) }
        }
    }
}

private extension Int {
    var nonZero: Double? { self > 0 ? Double(self) : nil }
}

private extension Double {
    var nonZero: Double? { self > 0 ? self : nil }
}
