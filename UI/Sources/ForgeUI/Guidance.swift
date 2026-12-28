import ForgeCore
import Foundation

/// What an exercise card says above its sets: what was done last time, what is suggested today with how it differs,
/// and one line on why (or on why there is no suggestion).
struct Guidance: Equatable {
    /// "135 lb × 8, 8, 7"; nil when the exercise has never been done.
    var lastTime: String?
    /// Today's suggested sets, written the same way; nil when there is no suggestion.
    var suggested: String?
    /// How the suggestion differs from last time: "+5 lb", "+2 reps", "−15 lb", "Same".
    var change: String?
    /// Why this suggestion, or why none.
    var note: String
    var stepsUp: Bool

    /// Nil for an exercise that gets no suggestions and has no last time to show (a warm-up move, a first-time hold).
    static func make(block: ExerciseBlock, previous: [SetEntry], target: Overload.Target?, tracking: TrackingType, unit: WeightUnit,
                     offDay: Bool, targetsOn: Bool) -> Guidance? {
        let last = working(previous)
        let lastTime = last.isEmpty ? nil : describe(last, tracking: tracking, unit: unit)
        if let target {
            let range = block.repRange.map { "Aim for \($0.lowerBound)–\($0.upperBound) reps. " } ?? ""
            return Guidance(lastTime: lastTime, suggested: describe(target.sets.map { SetEntry(weightKg: $0.weightKg, reps: $0.reps) }, tracking: tracking, unit: unit),
                            change: change(from: last, to: target.sets, unit: unit), note: range + target.reason, stepsUp: target.change == .stepUp)
        }
        guard block.phase == nil, Overload.applies(to: tracking) else {
            return lastTime.map { Guidance(lastTime: $0, suggested: nil, change: nil, note: "No suggestion: this one isn't progressed by weight or reps.", stepsUp: false) }
        }
        let why = if offDay { "No suggestion on an off day: lighter numbers instead." }
            else if !targetsOn { "Suggestions are off in Settings." }
            else if block.repRange == nil { "No suggestion: give it a rep range in the routine to get one." }
            else if last.isEmpty { "No suggestion yet: it starts after your first session." }
            else { "No suggestion today." }
        return Guidance(lastTime: lastTime, suggested: nil, change: nil, note: why, stepsUp: false)
    }

    /// The sets that count: done-or-planned working sets, no warm-ups or ramp-ups.
    static func working(_ sets: [SetEntry]) -> [SetEntry] { sets.filter { $0.type != .warmup && !$0.isRamp } }

    /// "135 lb × 8, 8, 7" when every set is at one weight, "135 × 8 · 140 × 6 lb" when not, "12, 10, 9 reps" with no weight.
    static func describe(_ sets: [SetEntry], tracking: TrackingType, unit: WeightUnit) -> String {
        let weights = sets.map(\.weightKg), reps = sets.compactMap(\.reps)
        guard reps.count == sets.count, !sets.isEmpty else {
            return sets.map { SetFormat.describe($0, tracking: tracking, unit: unit) }.joined(separator: " · ")
        }
        let repList = reps.map(String.init).joined(separator: ", ")
        if weights.allSatisfy({ $0 == nil }) { return "\(repList) reps" }
        if let first = weights.first, weights.allSatisfy({ $0 == first }) { return "\(Units.format(kg: first, unit: unit)) \(unit.rawValue) × \(repList)" }
        return sets.map { "\(Units.format(kg: $0.weightKg, unit: unit)) × \($0.reps ?? 0)" }.joined(separator: " · ") + " \(unit.rawValue)"
    }

    /// The suggestion against last time: the weight step when the top weight moves, else the reps added or taken off.
    static func change(from previous: [SetEntry], to target: [SetTarget], unit: WeightUnit) -> String? {
        let last = working(previous)
        guard !last.isEmpty, !target.isEmpty else { return nil }
        let before = last.compactMap(\.weightKg).max() ?? 0, after = target.compactMap(\.weightKg).max() ?? 0
        if abs(after - before) > 0.01 {
            return "\(after > before ? "+" : "−")\(Units.format(kg: abs(after - before), unit: unit)) \(unit.rawValue)"
        }
        let reps = target.reduce(0) { $0 + $1.reps } - last.prefix(target.count).reduce(0) { $0 + ($1.reps ?? 0) }
        if reps == 0 { return "Same" }
        return "\(reps > 0 ? "+" : "−")\(abs(reps)) \(abs(reps) == 1 ? "rep" : "reps")"
    }
}
