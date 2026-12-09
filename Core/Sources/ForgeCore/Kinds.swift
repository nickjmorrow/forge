import Foundation

public extension RoutineKind {
    /// "Strength", "Cardio", "Bodyweight".
    var title: String { rawValue.capitalized }

    /// The kind a routine with no kind of its own is shown as: cardio when its title says so or every exercise in it is
    /// measured by distance, bodyweight when its title says so, otherwise strength.
    static func suggested(title: String, tracking: [TrackingType]) -> RoutineKind {
        let lower = title.lowercased()
        if lower.contains("bodyweight") || lower.contains("body weight") { return .bodyweight }
        // Whole words only, so "Barbell Rows" or "Walking Lunges" stay strength.
        let words = Set(lower.split { !$0.isLetter }.map(String.init))
        let cardioWords: Set = ["cardio", "run", "running", "jog", "jogging", "walk", "bike", "biking", "ride", "cycling", "swim", "swimming",
                                "hike", "hiking", "elliptical", "rowing"]
        if !words.isDisjoint(with: cardioWords) { return .cardio }
        if !tracking.isEmpty, tracking.allSatisfy(\.isDistance) { return .cardio }
        return .strength
    }
}

public extension TrackingType {
    /// Measured by distance: a run, a ride, a row.
    var isDistance: Bool { self == .distance || self == .distanceDuration }
}

public extension Routine {
    /// The routine's kind, or the one suggested by its title and exercises when it has none.
    func shownKind(tracking: (String) -> TrackingType?) -> RoutineKind {
        kind ?? RoutineKind.suggested(title: title, tracking: exercises.compactMap { tracking($0.exerciseID) })
    }
}

public extension Workout {
    /// The workout's kind: its own, else its routine's, else cardio when every exercise in it is measured by distance,
    /// else strength. Works for workouts saved before kinds existed, without changing them.
    func shownKind(routine: Routine?, tracking: (String) -> TrackingType?) -> RoutineKind {
        if let kind { return kind }
        if let routine { return routine.shownKind(tracking: tracking) }
        let types = exercises.compactMap { tracking($0.exerciseID) }
        return !types.isEmpty && types.allSatisfy(\.isDistance) ? .cardio : .strength
    }
}

/// Bodyweight is logged a set at a time through the day, with no session to start: each day's sets for a routine are kept
/// as one workout (kind bodyweight) that starts at the beginning of that day, so history and records see them like any
/// other sets, and the next day starts empty.
public extension Forge {
    /// The day's bodyweight workout for a routine, if any set has been logged that day.
    static func bodyweightDay(routineID: String, in workouts: [Workout], on date: Date, calendar: Calendar = .current) -> Workout? {
        let start = calendar.startOfDay(for: date)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }
        let from = Int64(start.timeIntervalSince1970 * 1000), to = Int64(end.timeIntervalSince1970 * 1000)
        return workouts.first { $0.kind == .bodyweight && $0.routineID == routineID && $0.startedAt >= from && $0.startedAt < to }
    }

    /// Adds one set to the day's bodyweight log for the routine, starting the day's log if this is its first set.
    @discardableResult
    func logBodyweightSet(routine: Routine, exerciseID: String, set: SetEntry, now: Date = Date(), calendar: Calendar = .current,
                          author: Author) throws -> Workout {
        let start = calendar.startOfDay(for: now)
        var day = Self.bodyweightDay(routineID: routine.id, in: try workoutsOn(start, calendar: calendar), on: now, calendar: calendar)
            ?? Workout(title: routine.title, startedAt: Int64(start.timeIntervalSince1970 * 1000), routineID: routine.id, kind: .bodyweight)
        var logged = set
        logged.completed = true
        if let i = day.exercises.firstIndex(where: { $0.exerciseID == exerciseID }) {
            day.exercises[i].sets.append(logged)
        } else {
            // Kept in the routine's order, so the day reads the same way the routine does.
            let order = routine.exercises.map(\.exerciseID)
            let rank = { (id: String) in order.firstIndex(of: id) ?? order.count }
            let at = day.exercises.firstIndex { rank($0.exerciseID) > rank(exerciseID) } ?? day.exercises.count
            day.exercises.insert(ExerciseBlock(exerciseID: exerciseID, restSeconds: ExerciseBlock.restOff, sets: [logged]), at: at)
        }
        day.endedAt = Int64(now.timeIntervalSince1970 * 1000)
        try perform([.putWorkout(day)], author: author)
        return day
    }

    /// Removes one set from a day's bodyweight log (a mistaken tap); the day's log goes when its last set does.
    func removeBodyweightSet(workoutID: String, exerciseID: String, at index: Int, author: Author) throws {
        guard var day = try workout(id: workoutID), let i = day.exercises.firstIndex(where: { $0.exerciseID == exerciseID }),
              day.exercises[i].sets.indices.contains(index) else { throw ForgeError.notFound("that set") }
        day.exercises[i].sets.remove(at: index)
        if day.exercises[i].sets.isEmpty { day.exercises.remove(at: i) }
        try perform([day.exercises.isEmpty ? .deleteWorkout(id: day.id) : .putWorkout(day)], author: author)
    }

    private func workoutsOn(_ start: Date, calendar: Calendar) throws -> [Workout] {
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        return try workouts(limit: 50, before: Int64(end.timeIntervalSince1970 * 1000))
    }

    /// The best single set of each exercise across all workouts: the most reps, or the longest hold for a timed exercise.
    static func bestSets(exerciseIDs: [String], in workouts: [Workout]) -> [String: SetEntry] {
        let wanted = Set(exerciseIDs)
        var best: [String: SetEntry] = [:]
        for w in workouts {
            for b in w.exercises where wanted.contains(b.exerciseID) {
                for s in b.sets where s.completed && s.type != .warmup {
                    let score = s.reps ?? s.durationSeconds ?? 0
                    guard score > 0 else { continue }
                    let current = best[b.exerciseID].map { $0.reps ?? $0.durationSeconds ?? 0 } ?? 0
                    if score > current { best[b.exerciseID] = s }
                }
            }
        }
        return best
    }
}
