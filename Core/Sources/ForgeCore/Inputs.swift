import Foundation

/// Agent- and script-friendly shapes for creating and editing things: exercises can be named instead of identified,
/// weights can be given in pounds, and times are ISO-8601 strings. Resolution happens before anything is written.
public struct SetInput: Codable, Sendable {
    public var type: SetType?
    public var weightKg: Double?
    public var weightLb: Double?
    public var reps: Int?
    public var durationSeconds: Int?
    public var distanceMeters: Double?
    public var rpe: Double?
    public var completed: Bool?
    /// A ramp-up set: this share (0.5 for 50%) of the first working weight. Makes the set a warm-up.
    public var rampPercent: Double?
}

public struct BlockInput: Codable, Sendable {
    public var exerciseID: String?
    /// Exercise name (case-insensitive, exact); use `exerciseID` when two exercises share a name.
    public var exercise: String?
    public var notes: String?
    public var restSeconds: Int?
    public var supersetID: Int?
    /// Rep range to progress in, e.g. 8 and 12 (give both or neither).
    public var repsMin: Int?
    public var repsMax: Int?
    /// The weight step for suggestions, in kg (or `stepLb`); left out, it is learned from history.
    public var stepKg: Double?
    public var stepLb: Double?
    /// Other exercises that can fill this slot instead, by id or exact name.
    public var alternatives: [String]?
    /// Goals this exercise serves in the routine, by id or exact name.
    public var goals: [String]?
    public var sets: [SetInput]?
    /// "before" or "after" to put the exercise in "Before you work out" or "After you work out"; left out, it is lifting.
    public var phase: String?
}

public struct RoutineInput: Codable, Sendable {
    public var id: String?
    public var title: String
    public var folder: String?
    public var position: Int?
    public var exercises: [BlockInput]?
    /// An SF Symbol from `RoutineIcon.symbols`. Left out keeps the routine's icon (a new one gets one suggested by its
    /// title); "" clears it.
    public var icon: String?
    /// "Before you work out" and "After you work out": left out keeps what the routine has; {"steps": []} clears it.
    public var before: RoutinePrep?
    public var after: RoutinePrep?
    /// "strength", "cardio" or "bodyweight". Left out keeps the routine's kind (a new one gets one suggested by its title
    /// and exercises); "" clears it back to the suggestion.
    public var kind: String?
    /// "indoor" or "outdoor", for a cardio routine. Left out keeps it; "" clears it.
    public var place: String?
    /// The weekdays it is usually done, 1 (Monday) to 7 (Sunday). Left out keeps them; [] clears them.
    public var days: [Int]?
    /// Ids of routines that are versions of the same thing (an indoor and an outdoor run): any one done fills the day's
    /// slot. Left out keeps them; [] clears them.
    public var alternatives: [String]?
    /// True keeps the exercises in the order written (finishing a workout never reorders them). Left out keeps it.
    public var fixedOrder: Bool?
}

public struct WorkoutInput: Codable, Sendable {
    public var id: String?
    public var title: String
    /// ISO-8601, e.g. 2026-10-19T17:00:00Z
    public var startedAt: String?
    public var endedAt: String?
    public var routineID: String?
    public var notes: String?
    /// A deliberately lighter session: kept in history, never used as "last time".
    public var offDay: Bool?
    public var exercises: [BlockInput]?
    /// "strength", "cardio" or "bodyweight"; left out keeps what the workout had (or its routine's kind for a new one).
    public var kind: String?
    /// "indoor" or "outdoor", for a cardio session; left out keeps what the workout had.
    public var place: String?
}

public struct ExerciseInput: Codable, Sendable {
    public var id: String?
    public var name: String?
    public var equipment: String?
    public var primaryMuscle: String?
    public var secondaryMuscles: [String]?
    public var tracking: TrackingType?
    public var isCustom: Bool?
    /// True marks a main lift, which stands out in routines and workouts; false clears it.
    public var isMainLift: Bool?
}

enum WeightConversion {
    static let poundsPerKg = 2.2046226218
}

extension Forge {
    func resolveExercise(id: String?, name: String?) throws -> String {
        switch (id, name) {
        case let (id?, nil):
            guard try exercise(id: id) != nil else { throw ForgeError.notFound("exercise \(id)") }
            return id
        case let (nil, name?):
            let matches = try exercises().filter { $0.name.lowercased() == name.lowercased() }
            guard let first = matches.first else { throw ForgeError.notFound("exercise named \"\(name)\"") }
            guard matches.count == 1 else {
                let list = matches.map { "\($0.id) (\($0.name)\($0.isCustom ? ", custom" : ""))" }.joined(separator: ", ")
                throw ForgeError.invalid("exercise named \"\(name)\" is ambiguous: \(list). Pass exerciseID.")
            }
            return first.id
        default:
            throw ForgeError.invalid("each exercise needs exactly one of exerciseID or exercise (a name)")
        }
    }

    func blocks(from inputs: [BlockInput]?, setsCompleted: Bool) throws -> [ExerciseBlock] {
        try (inputs ?? []).map { b in
            guard (b.stepKg ?? b.stepLb ?? 1) > 0 else { throw ForgeError.invalid("stepKg (or stepLb) is a weight above 0, such as 2.5") }
            guard (b.repsMin == nil) == (b.repsMax == nil), b.repsMin.map({ $0 >= 1 && $0 <= b.repsMax! }) ?? true else {
                throw ForgeError.invalid("repsMin and repsMax go together, with 1 <= repsMin <= repsMax (e.g. 8 and 12)")
            }
            var phase: BlockPhase?
            if let text = b.phase?.trimmingCharacters(in: .whitespaces), !text.isEmpty {
                guard let p = BlockPhase(rawValue: text) else { throw ForgeError.invalid("phase is \"before\" or \"after\" (leave it out for lifting)") }
                phase = p
            }
            return ExerciseBlock(
                exerciseID: try resolveExercise(id: b.exerciseID, name: b.exercise), notes: b.notes, restSeconds: b.restSeconds ?? 0,
                supersetID: b.supersetID, repsMin: b.repsMin, repsMax: b.repsMax,
                alternatives: try b.alternatives?.map { try exercise(id: $0) != nil ? $0 : try resolveExercise(id: nil, name: $0) },
                sets: (b.sets ?? []).map { s in
                    SetEntry(type: s.rampPercent != nil ? .warmup : s.type ?? .normal,
                             weightKg: s.weightKg ?? s.weightLb.map { $0 / WeightConversion.poundsPerKg }, reps: s.reps,
                             durationSeconds: s.durationSeconds, distanceMeters: s.distanceMeters, rpe: s.rpe, completed: s.completed ?? setsCompleted,
                             rampPercent: s.rampPercent)
                },
                phase: phase, stepKg: b.stepKg ?? b.stepLb.map { $0 / WeightConversion.poundsPerKg }, goals: try resolveGoals(b.goals))
        }
    }

    /// Creates a routine, or replaces the one with the same id (keeping its creation time and, unless given, its position).
    @discardableResult
    public func putRoutine(_ input: RoutineInput, author: Author) throws -> Routine {
        let blocks = try blocks(from: input.exercises, setsCompleted: false)
        let now = Forge.nowMillis()
        var routine: Routine
        if let id = input.id, let existing = try self.routine(id: id) {
            routine = existing
            routine.title = input.title
            routine.folder = input.folder ?? existing.folder
            routine.position = input.position ?? existing.position
            if input.icon != nil { routine.icon = try RoutineIcon.normalized(input.icon) }
            if let before = input.before { routine.before = try normalized(before) }
            if let after = input.after { routine.after = try normalized(after) }
            if let kind = input.kind { routine.kind = try Self.kind(kind) }
            if let place = input.place { routine.place = try Self.place(place) }
            if let days = input.days { routine.days = try Self.days(days) }
            if let alternatives = input.alternatives { routine.alternatives = try self.alternatives(alternatives, of: id) }
            if let fixedOrder = input.fixedOrder { routine.fixedOrder = fixedOrder ? true : nil }
        } else {
            let count = try routines().count
            routine = Routine(id: input.id ?? UUID().uuidString, title: input.title, folder: input.folder, position: input.position ?? count,
                              createdAt: now,
                              icon: try RoutineIcon.normalized(input.icon) ?? RoutineIcon.suggested(for: input.title, isGuide: false),
                              before: try input.before.flatMap(normalized), after: try input.after.flatMap(normalized),
                              kind: try input.kind.flatMap(Self.kind), place: try input.place.flatMap(Self.place),
                              days: try input.days.flatMap(Self.days),
                              alternatives: try input.alternatives.flatMap { try self.alternatives($0, of: input.id) }, fixedOrder: input.fixedOrder)
        }
        routine.exercises = blocks
        routine.updatedAt = now
        try perform([.putRoutine(routine)], author: author)
        return routine
    }

    /// "" is no place; anything else must be indoor or outdoor.
    static func place(_ text: String) throws -> CardioPlace? {
        if text.isEmpty { return nil }
        guard let place = CardioPlace(rawValue: text) else { throw ForgeError.invalid("place is \"indoor\" or \"outdoor\"") }
        return place
    }

    /// A routine's alternatives without repeats or itself; none is nil. Each must be an existing routine.
    func alternatives(_ ids: [String], of routineID: String?) throws -> [String]? {
        var seen = Set<String>()
        let kept = ids.filter { $0 != routineID && seen.insert($0).inserted }
        if let unknown = try kept.first(where: { try routine(id: $0) == nil }) { throw ForgeError.notFound("routine \(unknown)") }
        return kept.isEmpty ? nil : kept
    }

    /// Weekdays sorted without repeats; none is nil. Each must be 1 (Monday) to 7 (Sunday).
    static func days(_ days: [Int]) throws -> [Int]? {
        guard days.allSatisfy({ (1...7).contains($0) }) else { throw ForgeError.invalid("days are 1 (Monday) to 7 (Sunday)") }
        let sorted = Array(Set(days)).sorted()
        return sorted.isEmpty ? nil : sorted
    }

    /// "" is no kind (shown as the suggested one); anything else must name one.
    static func kind(_ text: String) throws -> RoutineKind? {
        if text.isEmpty { return nil }
        guard let kind = RoutineKind(rawValue: text) else { throw ForgeError.invalid("kind is \"strength\", \"cardio\" or \"bodyweight\"") }
        return kind
    }

    /// A before or after section as it should be saved: lines trimmed, blank ones refused, a guide that exists; nil when
    /// it has no steps and no note.
    func normalized(_ prep: RoutinePrep) throws -> RoutinePrep? {
        func trimmed(_ s: String?) -> String? { s.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 } }
        let steps = try prep.steps.map { step in
            guard let text = trimmed(step.text) else { throw ForgeError.invalid("every before or after step needs text") }
            let guideID = trimmed(step.guideID)
            if let guideID, try guide(id: guideID) == nil { throw ForgeError.notFound("guide \(guideID)") }
            return PrepStep(text: text, guideID: guideID)
        }
        let note = trimmed(prep.note)
        return steps.isEmpty && note == nil ? nil : RoutinePrep(steps: steps, note: note)
    }

    /// Creates a workout (sets default to completed), or replaces the one with the same id.
    @discardableResult
    public func putWorkout(_ input: WorkoutInput, author: Author) throws -> Workout {
        guard let startText = input.startedAt, let started = HevyJSON.millis(startText) else {
            throw ForgeError.invalid("startedAt must be an ISO-8601 time like 2026-10-19T17:00:00Z")
        }
        var ended: Int64?
        if let endText = input.endedAt {
            guard let e = HevyJSON.millis(endText) else { throw ForgeError.invalid("endedAt must be an ISO-8601 time") }
            ended = e
        }
        let existing = try input.id.flatMap { try self.workout(id: $0) }
        var place = existing?.place
        if let text = input.place { place = try Self.place(text) } else if existing == nil {
            place = try input.routineID.flatMap { try self.routine(id: $0)?.place }
        }
        let kind = try input.kind.map(Self.kind) ?? existing?.kind ?? input.routineID.flatMap { try self.routine(id: $0)?.kind }
        let workout = Workout(id: input.id ?? UUID().uuidString, title: input.title, startedAt: started, endedAt: ended, routineID: input.routineID,
                              notes: input.notes, exercises: try blocks(from: input.exercises, setsCompleted: true),
                              hevyID: existing?.hevyID,
                              offDay: input.offDay == true ? true : nil, kind: kind, place: place, route: existing?.route)
        try perform([.putWorkout(workout)], author: author)
        return workout
    }

    /// Creates an exercise (needs a name), or updates only the given fields of the one with that id.
    @discardableResult
    public func putExercise(_ input: ExerciseInput, author: Author) throws -> Exercise {
        let now = Forge.nowMillis()
        var e: Exercise
        if let id = input.id, let existing = try exercise(id: id) {
            e = existing
            if let name = input.name { e.name = name }
        } else {
            guard let name = input.name, !name.trimmingCharacters(in: .whitespaces).isEmpty else { throw ForgeError.invalid("a new exercise needs a name") }
            e = Exercise(id: input.id ?? UUID().uuidString, name: name, createdAt: now)
        }
        if let v = input.equipment { e.equipment = v }
        if let v = input.primaryMuscle { e.primaryMuscle = v }
        if let v = input.secondaryMuscles { e.secondaryMuscles = v }
        if let v = input.tracking { e.tracking = v }
        if let v = input.isCustom { e.isCustom = v }
        if let v = input.isMainLift { e.isMainLift = v ? true : nil }
        e.updatedAt = now
        try perform([.putExercise(e)], author: author)
        return e
    }

    /// Records bodyweight for a day (yyyy-MM-dd) from pounds or kilograms.
    public func setBodyweight(date: String, pounds: Double?, kg: Double?, author: Author) throws {
        let parts = date.split(separator: "-")
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2, parts.allSatisfy({ Int($0) != nil }) else {
            throw ForgeError.invalid("date must look like 2026-10-20")
        }
        guard let value = kg ?? pounds.map({ $0 / WeightConversion.poundsPerKg }), value > 0 else {
            throw ForgeError.invalid("give a weight in pounds or kg")
        }
        try perform([.putBodyweight(date: date, kg: value)], author: author)
    }
}
