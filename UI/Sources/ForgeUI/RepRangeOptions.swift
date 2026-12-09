import ForgeCore
import Foundation

/// The rep ranges offered for an exercise that should progress; nil is "repeat last time".
public enum RepRangeOptions {
    public static let choices: [ClosedRange<Int>?] = [nil, 3...5, 5...8, 6...10, 8...12, 10...15, 12...20, 15...25, 20...30]

    /// The choices plus `current` when it is none of them (a range read from a routine's notes, such as 3–6), so a picker
    /// still shows it as chosen.
    public static func choices(including current: ClosedRange<Int>?) -> [ClosedRange<Int>?] {
        choices.contains(current) ? choices : choices + [current]
    }

    public static func label(for range: ClosedRange<Int>?) -> String {
        range.map { "\($0.lowerBound)–\($0.upperBound) reps" } ?? "Repeat last time"
    }
}

extension ExerciseBlock {
    /// The rep range as one value a picker can hold.
    var progression: ClosedRange<Int>? {
        get { repRange }
        set { repsMin = newValue?.lowerBound; repsMax = newValue?.upperBound }
    }
}
