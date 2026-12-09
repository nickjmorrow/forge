import Foundation

/// What to aim for next on an exercise that progresses in a rep range ("double progression"): add a rep to every working
/// set until all of them reach the top of the range, then add weight and start again at the bottom. Where the rules come
/// from: docs/progression.md.
public enum Progression {
    /// A weight step bigger than this share of the working weight (5 lb on a 30 lb dumbbell) is too big a jump: the reps go
    /// `extraReps` past the top of the range first (ACSM 2009 puts a load jump at 2–10%; the extra 3 reps are a rule of thumb).
    public static let largestStepShare = 0.10, extraReps = 3

    public enum Step: Equatable, Sendable {
        case addReps
        case addWeight
    }

    public struct Suggestion: Equatable, Sendable {
        /// One target per working set of last time, in order.
        public var sets: [SetEntry]
        public var step: Step
    }

    /// Only exercises where a heavier weight means harder work get suggestions.
    public static func applies(to tracking: TrackingType) -> Bool { tracking == .weightReps || tracking == .weightedBodyweight }

    /// The next targets after `previous` (the sets done last time). Warm-ups and sets without a weight and reps are ignored;
    /// nil when nothing is left to go on.
    public static func next(after previous: [SetEntry], range: ClosedRange<Int>, stepKg: Double) -> Suggestion? {
        let working = previous.filter { $0.type != .warmup && $0.weightKg != nil && ($0.reps ?? 0) > 0 }
        guard !working.isEmpty else { return nil }
        let top = repsBeforeAddingWeight(range: range, weightKg: working.map { $0.weightKg! }.max()!, stepKg: stepKg)
        let addsWeight = working.allSatisfy { $0.reps! >= top }
        let sets = working.map { done in
            SetEntry(type: done.type, weightKg: addsWeight ? done.weightKg! + stepKg : done.weightKg,
                     reps: addsWeight ? range.lowerBound : (done.reps! >= top ? done.reps : done.reps! + 1))
        }
        return Suggestion(sets: sets, step: addsWeight ? .addWeight : .addReps)
    }

    /// The reps every set must reach before the weight goes up: the top of the range, or a few past it when one weight step
    /// would be too big a jump for this weight.
    public static func repsBeforeAddingWeight(range: ClosedRange<Int>, weightKg: Double, stepKg: Double) -> Int {
        weightKg > 0 && stepKg / weightKg > largestStepShare ? range.upperBound + extraReps : range.upperBound
    }

    /// `planned` with its working sets replaced by the suggestion (a plan with more sets repeats the last target).
    public static func apply(_ suggestion: Suggestion, to planned: [SetEntry]) -> [SetEntry] {
        var result = planned
        var k = 0
        for i in result.indices where result[i].type != .warmup {
            let target = suggestion.sets[min(k, suggestion.sets.count - 1)]
            result[i].weightKg = target.weightKg
            result[i].reps = target.reps
            k += 1
        }
        return result
    }

    /// `sets` with each ramp-up set not yet done weighed at its share of the first working set's weight (or its target's),
    /// rounded to the nearest `stepKg` (never to nothing). Unchanged when there is no working weight to go on.
    public static func ramped(_ sets: [SetEntry], stepKg: Double) -> [SetEntry] {
        let first = sets.first { !$0.isRamp && $0.type != .warmup }
        guard let working = first?.weightKg ?? first?.target?.weightKg, working > 0 else { return sets }
        var result = sets
        for i in result.indices where !result[i].completed {
            guard let share = result[i].rampPercent else { continue }
            result[i].type = .warmup
            result[i].weightKg = lighter(working, fraction: share, stepKg: stepKg)
        }
        return result
    }

    /// An off day's weight: `fraction` of the usual, rounded to the nearest `stepKg`, never rounded away to nothing.
    public static func lighter(_ weightKg: Double, fraction: Double = 0.8, stepKg: Double) -> Double {
        guard weightKg > 0, stepKg > 0 else { return weightKg }
        return max(stepKg, (weightKg * fraction / stepKg).rounded() * stepKg)
    }
}
