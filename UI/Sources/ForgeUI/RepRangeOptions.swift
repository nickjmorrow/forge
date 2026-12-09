import ForgeCore
import Foundation

/// The rep ranges offered for an exercise that should progress; nil is "no targets" (it repeats last time).
public enum RepRangeOptions {
    public static let choices: [ClosedRange<Int>?] = [nil, 3...5, 5...8, 6...10, 8...12, 10...15, 12...20, 15...25, 20...30]

    /// The choices plus `current` when it is none of them (a range read from a routine's notes, such as 3–6), so a picker
    /// still shows it as chosen.
    public static func choices(including current: ClosedRange<Int>?) -> [ClosedRange<Int>?] {
        choices.contains(current) ? choices : choices + [current]
    }

    public static func label(for range: ClosedRange<Int>?) -> String {
        range.map { "\($0.lowerBound)–\($0.upperBound) reps" } ?? "No targets"
    }
}

/// The weight steps offered for an exercise's targets; nil is the step learned from history for its equipment.
public enum StepOptions {
    public static func choices(unit: WeightUnit, including current: Double?) -> [Double?] {
        let steps: [Double?] = unit == .lb ? [nil] + [2.5, 5, 10].map { Units.kg(fromPounds: $0) } : [nil, 1, 1.25, 2.5, 5]
        return steps.contains { $0.map { abs($0 - (current ?? -1)) < 0.001 } ?? (current == nil) } ? steps : steps + [current]
    }

    public static func label(for stepKg: Double?, unit: WeightUnit) -> String {
        stepKg.map { "\(Units.format(kg: $0, unit: unit)) \(unit.rawValue)" } ?? "From your history"
    }
}

extension ExerciseBlock {
    /// The rep range as one value a picker can hold.
    var progression: ClosedRange<Int>? {
        get { repRange }
        set { repsMin = newValue?.lowerBound; repsMax = newValue?.upperBound }
    }
}
