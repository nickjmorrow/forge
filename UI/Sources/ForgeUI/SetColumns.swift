import ForgeCore
import Foundation

/// One editable number in a set row.
public enum SetColumn: Hashable, Sendable {
    case weight, reps, duration, distance

    public func title(unit: WeightUnit, tracking: TrackingType) -> String {
        switch self {
        case .weight:
            let u = unit == .lb ? "LB" : "KG"
            return tracking == .assistedBodyweight ? "-" + u : tracking == .weightedBodyweight ? "+" + u : u
        case .reps: return "REPS"
        case .duration: return "TIME"
        case .distance: return unit == .lb ? "MI" : "KM"
        }
    }

    public func text(of set: SetEntry, unit: WeightUnit) -> String {
        switch self {
        case .weight: return Units.format(kg: set.weightKg, unit: unit)
        case .reps: return set.reps.map(String.init) ?? ""
        case .duration: return set.durationSeconds.map { Units.clock(seconds: $0) } ?? ""
        case .distance: return Units.distanceText(meters: set.distanceMeters, unit: unit)
        }
    }

    /// Writes what was typed into the set; empty or unreadable text clears the value.
    public func apply(_ text: String, to set: inout SetEntry, unit: WeightUnit) {
        switch self {
        case .weight: set.weightKg = Units.parseKg(text, unit: unit)
        case .reps: set.reps = Int(text.trimmingCharacters(in: .whitespaces))
        case .duration: set.durationSeconds = Units.parseSeconds(text)
        case .distance: set.distanceMeters = Units.parseMeters(text, unit: unit)
        }
    }
}

extension SetColumn {
    /// The word VoiceOver says for this input.
    var spokenName: String {
        switch self {
        case .weight: "Weight"
        case .reps: "Reps"
        case .duration: "Time"
        case .distance: "Distance"
        }
    }

    func number(of set: SetEntry) -> Double? {
        switch self {
        case .weight: set.weightKg
        case .reps: set.reps.map(Double.init)
        case .duration: set.durationSeconds.map(Double.init)
        case .distance: set.distanceMeters
        }
    }
}

/// What one input of a set says besides the number typed in it: the suggested value as its ghost number (last time's
/// when there is no suggestion), whether that is a step up on last time, and both said aloud. This is all the card
/// shows of last time and the suggestion; there are no lines for them above the sets.
struct SetFieldHint: Equatable {
    /// Shown dimmed while the input is empty; ticking the set untouched takes it.
    var placeholder: String
    /// The suggestion asks for more than last time in this column.
    var stepsUp: Bool
    /// "Weight, suggested 62.5, last time 60".
    var spoken: String
    /// What this column was last time, drawn small inside the input; nil when there is no last time.
    var last: String?

    static func make(column: SetColumn, entry: SetEntry, previous: SetEntry?, unit: WeightUnit) -> SetFieldHint {
        let suggested = entry.target.map { SetEntry(weightKg: $0.weightKg, reps: $0.reps) }
        let suggestedText = suggested.map { column.text(of: $0, unit: unit) }.flatMap { $0.isEmpty ? nil : $0 }
        let lastText = previous.map { column.text(of: $0, unit: unit) }.flatMap { $0.isEmpty ? nil : $0 }
        var stepsUp = false
        if let suggested, let previous, let now = column.number(of: suggested), let before = column.number(of: previous) { stepsUp = now > before }
        let spoken = [column.spokenName, suggestedText.map { "suggested \($0)" }, lastText.map { "last time \($0)" }].compactMap(\.self).joined(separator: ", ")
        return SetFieldHint(placeholder: suggestedText ?? lastText ?? "", stepsUp: stepsUp, spoken: spoken, last: lastText)
    }

    /// The change to show in the input's corner: how much more than last time the set's number is (the typed one, else
    /// the one to aim for), "+5"; and how much less, "−5", when the number to aim for eases back (a typed number that is
    /// lower says nothing). An arrow where the two can't be subtracted (a time). Nil when there is no change to show.
    func mark(column: SetColumn, entry: SetEntry, previous: SetEntry?, unit: WeightUnit) -> FieldMark? {
        guard !entry.isRamp, let previous, let before = column.number(of: previous) else { return nil }
        let typed = column.number(of: entry)
        let aimed = entry.target.map { SetEntry(weightKg: $0.weightKg, reps: $0.reps) }.flatMap { column.number(of: $0) }
        guard let now = typed ?? aimed, now > before || (typed == nil && now < before) else { return nil }
        let rises = now > before
        // Reps that start again at the bottom of the range because the weight went up are not an easing back.
        if !rises, column != .weight, let aim = entry.target?.weightKg, let was = previous.weightKg, aim > was + 0.01 { return nil }
        let shown = { (set: SetEntry) in Double(column.text(of: set, unit: unit)) }
        var current = entry
        if typed == nil, let target = entry.target { current.weightKg = target.weightKg; current.reps = target.reps }
        guard let a = shown(current), let b = shown(previous), a != b else { return FieldMark(text: rises ? "↑" : "↓", rises: rises) }
        return FieldMark(text: (rises ? "+" : "−") + Units.trimmed(abs(a - b)), rises: rises)
    }
}

extension TrackingType {
    public var columns: [SetColumn] {
        switch self {
        case .weightReps, .weightedBodyweight, .assistedBodyweight: return [.weight, .reps]
        case .repsOnly: return [.reps]
        case .duration: return [.duration]
        case .weightDuration: return [.weight, .duration]
        case .distance: return [.distance]
        case .distanceDuration: return [.distance, .duration]
        }
    }
}

public enum SetFormat {
    /// "200 × 5", "130 × 0:42", "12 reps", "1:15", "50% × 8" for a ramp-up set not yet weighed, or "–" for an empty set.
    public static func describe(_ set: SetEntry, tracking: TrackingType, unit: WeightUnit) -> String {
        if let share = set.rampPercent, set.weightKg == nil {
            return "\(Int((share * 100).rounded()))%" + (set.reps.map { " × \($0)" } ?? "")
        }
        let parts = tracking.columns.map { $0.text(of: set, unit: unit) }.filter { !$0.isEmpty }
        guard !parts.isEmpty else { return "–" }
        if tracking.columns.first == .weight { return parts.count == 2 ? "\(parts[0]) × \(parts[1])" : parts[0] }
        if tracking == .repsOnly { return "\(parts[0]) reps" }
        return parts.joined(separator: " · ")
    }
}

extension SetType {
    /// What a set's letter stands for, said in full.
    var title: String {
        switch self {
        case .normal: "Working set"
        case .warmup: "Warm-up set"
        case .failure: "Set to failure"
        case .drop: "Drop set"
        }
    }

    /// The kind as a choice in a menu.
    var choice: String {
        switch self {
        case .normal: "Working"
        case .warmup: "Warm-up"
        case .failure: "To Failure"
        case .drop: "Drop"
        }
    }
}
