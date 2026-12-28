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
    /// Which rule decided today's target; nil when there is none.
    var rule: Overload.Rule?
    /// Last time's working sets against the reps each needs before the weight goes up; empty where no weight is progressed.
    var setChecks: [SetCheck] = []
    /// The reps every working set must reach before the weight goes up.
    var repsToStep: Int?

    /// The step up was asked for by hand, not decided by the rules.
    var isChosen = false

    /// This guidance with a step up he asked for: today's line shows the raised sets, and the note keeps what the rules
    /// said, so both are in view.
    func steppingUp(to sets: [SetTarget], previous: [SetEntry], tracking: TrackingType, unit: WeightUnit) -> Guidance {
        guard !sets.isEmpty else { return self }
        var next = self
        next.suggested = Self.describe(sets.map { SetEntry(weightKg: $0.weightKg, reps: $0.reps) }, tracking: tracking, unit: unit)
        next.change = Self.change(from: Self.working(previous), to: sets, unit: unit)
        next.note = "Stepping up today because you chose to. The rules said: \(note)"
        next.stepsUp = true
        next.isChosen = true
        return next
    }

    /// One of last time's sets: what it was, and how many reps short of the step it is (0: there).
    struct SetCheck: Equatable {
        var text: String
        var repsShort: Int
    }

    /// The rules in the order they are tried, as plain sentences (docs/progression.md).
    static func ruleText(_ rule: Overload.Rule) -> String {
        switch rule {
        case .longBreak: "First time in \(Overload.gapDays / 7) weeks or more: the same as last time. \(Overload.longGapDays / 7) weeks or more: a little lighter."
        case .stall: "\(Overload.stallSessions) sessions in a row at the same weight with no more reps: a little lighter, to build back up."
        case .tougherDay: "Last session's best set was clearly below the one before: the same as last time."
        case .topOfRange: "Every working set reached the top of the rep range: more weight, and the reps start again at the bottom."
        case .addReps: "Otherwise: one more rep on each set that is under the top."
        }
    }

    /// Nil for an exercise that gets no suggestions and has no last time to show (a warm-up move, a first-time hold).
    static func make(block: ExerciseBlock, previous: [SetEntry], target: Overload.Target?, tracking: TrackingType, unit: WeightUnit,
                     offDay: Bool, targetsOn: Bool) -> Guidance? {
        let last = working(previous)
        let lastTime = last.isEmpty ? nil : describe(last, tracking: tracking, unit: unit)
        if let target {
            let range = block.repRange.map { "Aim for \($0.lowerBound)–\($0.upperBound) reps. " } ?? ""
            return Guidance(lastTime: lastTime, suggested: describe(target.sets.map { SetEntry(weightKg: $0.weightKg, reps: $0.reps) }, tracking: tracking, unit: unit),
                            change: change(from: last, to: target.sets, unit: unit), note: range + target.reason, stepsUp: target.change == .stepUp,
                            rule: target.rule,
                            setChecks: target.repsToStep.map { top in
                                last.filter { $0.completed && ($0.reps ?? 0) > 0 }.map { SetCheck(text: SetFormat.describe($0, tracking: tracking, unit: unit), repsShort: max(0, top - ($0.reps ?? 0))) }
                            } ?? [],
                            repsToStep: target.repsToStep)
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
