import Foundation

/// How an exercise's name and equipment read on a card that already states the equipment under the name.
enum ExerciseNaming {
    /// The name without a trailing "(Barbell)" that only repeats its equipment: "Squat (Barbell)" is "Squat" on a card
    /// that says Barbell below. Kept whole when the bracket says something else ("Row (Cable)" on a machine), and when
    /// another name on the same screen would then read the same ("Squat (Barbell)" beside "Squat (Dumbbell)").
    static func short(_ name: String, equipment: String?, among shown: [(name: String, equipment: String?)]) -> String {
        guard let base = stripped(name, equipment: equipment) else { return name }
        let same = shown.filter { (stripped($0.name, equipment: $0.equipment) ?? $0.name).caseInsensitiveCompare(base) == .orderedSame }
        return same.count > 1 ? name : base
    }

    private static func stripped(_ name: String, equipment: String?) -> String? {
        guard let equipment, name.hasSuffix(")"), let open = name.lastIndex(of: "(") else { return nil }
        let inside = name[name.index(after: open)..<name.index(before: name.endIndex)]
        guard inside.caseInsensitiveCompare(equipment.replacingOccurrences(of: "_", with: " ")) == .orderedSame else { return nil }
        let base = name[..<open].trimmingCharacters(in: .whitespaces)
        return base.isEmpty ? nil : base
    }

    /// A symbol that reads as this equipment at caption size; nil where SF Symbols has none that does (a machine, a
    /// kettlebell, a plate, a band, straps), and the word stands alone.
    static func symbol(for equipment: String?) -> String? {
        switch equipment {
        case "dumbbell": "dumbbell.fill"
        case "barbell": "figure.strengthtraining.traditional"
        case "none": "figure.stand"
        default: nil
        }
    }
}
