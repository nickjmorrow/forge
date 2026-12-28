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

    /// What an input carries beside its number: a ramp set's share of the working weight (on its first input, in place
    /// of a last time), else last time's number, with an arrow while today's asks for more and a seal once the target is met.
    func mark(entry: SetEntry, isFirst: Bool) -> FieldMark? {
        if let share = entry.rampPercent { return isFirst ? FieldMark(text: "\(Int((share * 100).rounded()))%") : nil }
        guard let last else { return nil }
        if let target = entry.target, Overload.hit(target, entry) { return FieldMark(text: last, kind: isFirst ? .met : .plain) }
        return FieldMark(text: last, kind: stepsUp && !entry.completed ? .stepUp : .plain)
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
