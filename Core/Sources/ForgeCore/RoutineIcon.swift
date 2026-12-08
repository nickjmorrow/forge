import Foundation

/// The SF Symbols a routine or guide can wear, each with the words in a title that suggest it. Every name here exists
/// from iOS 16 and macOS 13 on (Forge targets iOS 18 and macOS 15); a UI test checks each one draws.
public enum RoutineIcon {
    public struct Choice: Sendable, Equatable {
        public let symbol: String
        public let label: String
        let words: [String]
    }

    /// In matching order: the first choice with a word in the title wins.
    public static let choices: [Choice] = [
        Choice(symbol: "figure.flexibility", label: "Flexibility", words: ["flexibility", "flexible", "stretch", "stretching", "splits"]),
        Choice(symbol: "figure.cooldown", label: "Cool-down", words: ["cool", "cooldown", "cool-down", "recovery"]),
        Choice(symbol: "figure.taichi", label: "Mobility", words: ["mobility", "joint", "joints"]),
        Choice(symbol: "figure.arms.open", label: "Warm-up", words: ["warm", "warmup", "warm-up", "activation"]),
        Choice(symbol: "figure.yoga", label: "Yoga", words: ["yoga"]),
        Choice(symbol: "figure.pilates", label: "Pilates", words: ["pilates"]),
        Choice(symbol: "figure.mind.and.body", label: "Breathing", words: ["breath", "breathing", "breathwork", "meditation", "relax"]),
        Choice(symbol: "figure.rolling", label: "Foam roll", words: ["roll", "rolling", "foam"]),
        Choice(symbol: "figure.run", label: "Run", words: ["run", "running", "jog", "jogging", "sprint", "sprints", "cardio"]),
        Choice(symbol: "figure.walk", label: "Walk", words: ["walk", "walking", "steps"]),
        Choice(symbol: "figure.hiking", label: "Hike", words: ["hike", "hiking", "ruck"]),
        Choice(symbol: "figure.outdoor.cycle", label: "Ride", words: ["bike", "cycle", "cycling", "ride"]),
        Choice(symbol: "figure.indoor.cycle", label: "Spin", words: ["spin", "peloton"]),
        Choice(symbol: "figure.rower", label: "Back and pull", words: ["back", "pull", "row", "rowing", "lats"]),
        Choice(symbol: "figure.strengthtraining.functional", label: "Legs", words: ["leg", "legs", "lower", "squat", "deadlift", "glutes"]),
        Choice(symbol: "figure.strengthtraining.traditional", label: "Push and press", words: ["chest", "push", "press", "bench", "shoulder", "shoulders", "upper"]),
        Choice(symbol: "dumbbell.fill", label: "Arms", words: ["arm", "arms", "biceps", "triceps", "dumbbell"]),
        Choice(symbol: "figure.core.training", label: "Core and bodyweight", words: ["core", "abs", "bodyweight", "calisthenics", "plank"]),
        Choice(symbol: "figure.cross.training", label: "Circuit", words: ["circuit", "conditioning", "full", "total"]),
        Choice(symbol: "figure.highintensity.intervaltraining", label: "Intervals", words: ["hiit", "interval", "intervals", "tabata"]),
        Choice(symbol: "figure.jumprope", label: "Jump rope", words: ["jump", "rope", "skipping"]),
        Choice(symbol: "figure.stair.stepper", label: "Stairs", words: ["stair", "stairs", "stepper"]),
        Choice(symbol: "figure.elliptical", label: "Elliptical", words: ["elliptical"]),
        Choice(symbol: "figure.pool.swim", label: "Swim", words: ["swim", "swimming", "pool"]),
        Choice(symbol: "figure.climbing", label: "Climb", words: ["climb", "climbing", "boulder", "bouldering"]),
        Choice(symbol: "figure.boxing", label: "Boxing", words: ["box", "boxing", "kickboxing"]),
    ]

    public static var symbols: [String] { choices.map(\.symbol) }

    /// What a routine (lifting) or guide (step list) without its own icon shows: the first choice whose word is in the
    /// title, else one for its kind.
    public static func suggested(for title: String, isGuide: Bool) -> String {
        let words = Set(title.lowercased().split { !$0.isLetter && $0 != "-" }.map(String.init))
        let hyphenless = Set(words.flatMap { $0.split(separator: "-").map(String.init) })
        let all = words.union(hyphenless)
        if let match = choices.first(where: { !all.isDisjoint(with: $0.words) }) { return match.symbol }
        return isGuide ? "figure.flexibility" : "figure.strengthtraining.traditional"
    }

    /// The icon as it should be saved: nil when absent or blank, refused unless it is one of `symbols`.
    static func normalized(_ icon: String?) throws -> String? {
        guard let icon = icon?.trimmingCharacters(in: .whitespaces), !icon.isEmpty else { return nil }
        guard symbols.contains(icon) else {
            throw ForgeError.invalid("icon must be one of: \(symbols.joined(separator: ", "))")
        }
        return icon
    }
}

extension Routine {
    /// The icon to draw: its own, or one suggested by its title.
    public var shownIcon: String { icon ?? RoutineIcon.suggested(for: title, isGuide: false) }
}

extension Guide {
    /// The icon to draw: its own, or one suggested by its title.
    public var shownIcon: String { icon ?? RoutineIcon.suggested(for: title, isGuide: true) }
}

extension Forge {
    /// Sets only the icon of the routine or guide with this id ("" clears it), leaving everything else as it is.
    /// Returns the change id, or nil if the icon was already that.
    @discardableResult
    public func setIcon(id: String, icon: String, author: Author) throws -> Int64? {
        let symbol = try RoutineIcon.normalized(icon)
        if var routine = try routine(id: id) {
            guard routine.icon != symbol else { return nil }
            routine.icon = symbol
            routine.updatedAt = clock()
            return try perform([.putRoutine(routine)], author: author)
        }
        if var guide = try guide(id: id) {
            guard guide.icon != symbol else { return nil }
            guide.icon = symbol
            guide.updatedAt = clock()
            return try perform([.putGuide(guide)], author: author)
        }
        throw ForgeError.notFound("routine or guide \(id)")
    }
}
