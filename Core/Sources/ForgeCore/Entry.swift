import Foundation

/// What an entry is, across routines and guides: the kind it is filed and named under everywhere it is shown
/// ("Strength: Lower A", "Cardio: Easy Run"). Declared in the order a day lists them.
public enum EntryKind: String, Codable, Sendable, CaseIterable, Comparable {
    case mobility, strength, bodyweight, cardio, flexibility, other

    /// "Mobility", "Strength", …
    public var title: String { rawValue.capitalized }

    public static func < (a: EntryKind, b: EntryKind) -> Bool { a.rank < b.rank }

    private var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }

    public init(_ kind: RoutineKind) {
        switch kind {
        case .strength: self = .strength
        case .cardio: self = .cardio
        case .bodyweight: self = .bodyweight
        }
    }

    public init(_ kind: GuideKind) {
        switch kind {
        case .mobility: self = .mobility
        case .flexibility: self = .flexibility
        case .other: self = .other
        }
    }

    /// "Strength: Lower A". A name that already says its kind ("Mobility", "Cardio Intervals") is left as it is, and so
    /// is anything of the kind other, which has no word worth putting first.
    public func named(_ name: String) -> String {
        self == .other || name.lowercased().hasPrefix(title.lowercased()) ? name : "\(title): \(name)"
    }
}

public extension GuideKind {
    /// The kind a guide with none of its own is shown as, from its title: mobility, flexibility (or stretching), else other.
    static func suggested(title: String) -> GuideKind {
        let lower = title.lowercased()
        if lower.contains("mobility") { return .mobility }
        if lower.contains("flexib") || lower.contains("stretch") { return .flexibility }
        return .other
    }
}

public extension Guide {
    /// The guide's kind, or the one its title suggests when it has none.
    var shownKind: GuideKind { kind ?? GuideKind.suggested(title: title) }
}

public extension Routine {
    /// The ids that fill one slot of a day with this routine: itself, the routines it names as alternatives, and any that
    /// name it. One of them done on a day is the slot done.
    func slot(in routines: [Routine]) -> Set<String> {
        var ids = Set(alternatives ?? [])
        ids.insert(id)
        for other in routines where other.alternatives?.contains(id) == true { ids.insert(other.id) }
        return ids
    }
}
