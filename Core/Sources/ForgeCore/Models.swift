import Foundation

public enum Author: String, Codable, Sendable { case me, claude, importer }

public enum TrackingType: String, Codable, Sendable, CaseIterable {
    case weightReps, repsOnly, weightedBodyweight, assistedBodyweight, duration, weightDuration, distance, distanceDuration
}

public enum SetType: String, Codable, Sendable { case warmup, normal, failure, drop }

public struct SetEntry: Codable, Sendable, Equatable {
    public var type: SetType
    public var weightKg: Double?
    public var reps: Int?
    public var durationSeconds: Int?
    public var distanceMeters: Double?
    public var rpe: Double?
    public var completed: Bool
    /// A ramp-up set: this share (0.5 for 50%) of the exercise's first working weight, worked out when the workout starts
    /// and again when that weight changes. Always a warm-up, so it never counts toward volume, records or weekly sets.
    public var rampPercent: Double?
    /// The suggested numbers for this set when the workout started (progressive overload), kept so History can show them
    /// beside what was done. Nil when the set had no suggestion.
    public var target: SetTarget?

    public init(type: SetType = .normal, weightKg: Double? = nil, reps: Int? = nil, durationSeconds: Int? = nil,
                distanceMeters: Double? = nil, rpe: Double? = nil, completed: Bool = false, rampPercent: Double? = nil,
                target: SetTarget? = nil) {
        self.type = type; self.weightKg = weightKg; self.reps = reps; self.durationSeconds = durationSeconds
        self.distanceMeters = distanceMeters; self.rpe = rpe; self.completed = completed; self.rampPercent = rampPercent
        self.target = target
    }

    /// A ramp-up set as a warm-up.
    public var isRamp: Bool { rampPercent != nil }
}

/// A suggested weight and reps for one set: nil weight for an exercise done with bodyweight alone.
public struct SetTarget: Codable, Sendable, Equatable {
    public var weightKg: Double?
    public var reps: Int

    public init(weightKg: Double? = nil, reps: Int) { self.weightKg = weightKg; self.reps = reps }
}

/// One exercise inside a routine or a workout, with its sets.
public struct ExerciseBlock: Codable, Sendable, Equatable {
    /// `restSeconds` of -1 means no rest timer for this exercise; 0 means "use the app's default".
    public static let restOff = -1

    public var exerciseID: String
    public var notes: String?
    public var restSeconds: Int
    public var supersetID: Int?
    /// The rep range this exercise progresses in (both set, or neither): reps climb to `repsMax`, then the weight goes up
    /// and reps restart at `repsMin`. Nil means "repeat last time".
    public var repsMin: Int?
    public var repsMax: Int?
    /// Other exercises that can fill this slot instead ("do this or this"): ids, in the order to offer them. Nil when none.
    public var alternatives: [String]?
    public var sets: [SetEntry]
    /// The goals this exercise serves in the routine (ids of `Goal`s), each shown as a small icon. Nil when none.
    public var goals: [String]?
    /// Where the exercise sits: in "Before you work out", in "After you work out", or (nil) with the lifting between them.
    public var phase: BlockPhase?
    /// How much a suggestion adds when the weight goes up, in kg. Nil uses the step learned from history for the exercise's
    /// equipment, else the app's setting.
    public var stepKg: Double?

    public init(exerciseID: String, notes: String? = nil, restSeconds: Int = 0, supersetID: Int? = nil,
                repsMin: Int? = nil, repsMax: Int? = nil, alternatives: [String]? = nil, sets: [SetEntry] = [], phase: BlockPhase? = nil,
                stepKg: Double? = nil, goals: [String]? = nil) {
        self.goals = (goals?.isEmpty ?? true) ? nil : goals
        self.exerciseID = exerciseID; self.notes = notes; self.restSeconds = restSeconds
        self.supersetID = supersetID; self.repsMin = repsMin; self.repsMax = repsMax
        self.alternatives = (alternatives?.isEmpty ?? true) ? nil : alternatives
        self.sets = sets
        self.phase = phase
        self.stepKg = stepKg
    }

    public var repRange: ClosedRange<Int>? {
        guard let low = repsMin, let high = repsMax, low >= 1, low <= high else { return nil }
        return low...high
    }

    /// A new slot in a routine, as the editors add it: 90 seconds of rest and three empty sets, or one set for an exercise
    /// tracked by distance (a run or a ride is one effort, not three).
    public static func planned(exerciseID: String, tracking: TrackingType) -> ExerciseBlock {
        let isOneEffort = tracking == .distance || tracking == .distanceDuration
        return ExerciseBlock(exerciseID: exerciseID, restSeconds: 90, sets: Array(repeating: SetEntry(), count: isOneEffort ? 1 : 3))
    }
}

public struct Exercise: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var equipment: String?
    public var primaryMuscle: String?
    public var secondaryMuscles: [String]
    public var tracking: TrackingType
    public var isCustom: Bool
    public var hevyID: String?
    public var createdAt: Int64
    public var updatedAt: Int64
    /// A main lift (a squat, a deadlift, a bench press…): it stands out in routines and workouts, the rest reads as
    /// supporting work. Optional so older copies, which don't know it, still read an exercise that has it.
    public var isMainLift: Bool?

    public init(id: String = UUID().uuidString, name: String, equipment: String? = nil, primaryMuscle: String? = nil,
                secondaryMuscles: [String] = [], tracking: TrackingType = .weightReps, isCustom: Bool = true,
                hevyID: String? = nil, createdAt: Int64 = Forge.nowMillis(), updatedAt: Int64 = Forge.nowMillis(), isMainLift: Bool? = nil) {
        self.id = id; self.name = name; self.equipment = equipment; self.primaryMuscle = primaryMuscle
        self.secondaryMuscles = secondaryMuscles; self.tracking = tracking; self.isCustom = isCustom
        self.hevyID = hevyID; self.createdAt = createdAt; self.updatedAt = updatedAt; self.isMainLift = isMainLift
    }
}

public struct Routine: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var folder: String?
    public var position: Int
    public var exercises: [ExerciseBlock]
    public var hevyID: String?
    public var createdAt: Int64
    public var updatedAt: Int64
    /// An SF Symbol from `RoutineIcon.symbols`; nil shows one suggested by the title. Optional so older copies, which
    /// don't know it, still read a routine that has one.
    public var icon: String?
    /// "Before you work out": short steps shown above the lifting. Nil when the routine has none.
    public var before: RoutinePrep?
    /// "After you work out" (always optional): short steps shown below the lifting.
    public var after: RoutinePrep?
    /// Strength, cardio or bodyweight. Nil (routines saved before this existed) shows the kind suggested by the title and
    /// exercises: see `shownKind`.
    public var kind: RoutineKind?
    /// For a cardio routine: whether it is done indoors or outdoors (a session started from it is the same).
    public var place: CardioPlace?
    /// The weekdays it is usually done, 1 (Monday) to 7 (Sunday). On one of them the app suggests it; nothing is said on
    /// other days or when it is skipped.
    public var days: [Int]?
    /// Other routines that are versions of the same thing (an indoor and an outdoor run): ids. On a day, any one of them
    /// done fills the slot, so the others stop being offered for that day. Read both ways: see `Routine.slot`.
    public var alternatives: [String]?
    /// True keeps the exercises in the order written: finishing a workout never reorders them. Nil or false lets the order
    /// they were done in become the order next time (see `DoneOrder`).
    public var fixedOrder: Bool?

    public init(id: String = UUID().uuidString, title: String, folder: String? = nil, position: Int = 0,
                exercises: [ExerciseBlock] = [], hevyID: String? = nil,
                createdAt: Int64 = Forge.nowMillis(), updatedAt: Int64 = Forge.nowMillis(), icon: String? = nil,
                before: RoutinePrep? = nil, after: RoutinePrep? = nil, kind: RoutineKind? = nil, place: CardioPlace? = nil, days: [Int]? = nil,
                alternatives: [String]? = nil, fixedOrder: Bool? = nil) {
        self.alternatives = (alternatives?.isEmpty ?? true) ? nil : alternatives
        self.fixedOrder = fixedOrder == true ? true : nil
        self.id = id; self.title = title; self.folder = folder; self.position = position
        self.exercises = exercises; self.hevyID = hevyID; self.createdAt = createdAt; self.updatedAt = updatedAt
        self.icon = icon; self.before = before; self.after = after; self.kind = kind; self.place = place; self.days = days
    }
}

/// What a routine is for, which decides where it lives in the app: Strength workouts are started and logged as sessions;
/// Cardio sessions are started indoors or outdoors; Bodyweight is a daily list of sets logged any time, with no session.
public enum RoutineKind: String, Codable, Sendable, CaseIterable {
    case strength, cardio, bodyweight
}

/// What a guide (a routine to read through and tick off) is for.
public enum GuideKind: String, Codable, Sendable, CaseIterable {
    case mobility, flexibility, other
}

/// Where a cardio session happened. Outdoors is the one a route can be recorded for.
public enum CardioPlace: String, Codable, Sendable, CaseIterable {
    case indoor, outdoor
}

/// Which part of a workout an exercise belongs to, when it isn't the lifting itself.
public enum BlockPhase: String, Codable, Sendable, CaseIterable {
    case before, after
}

/// A routine's "Before you work out" or "After you work out": a few short steps, each one line, and an optional caveat.
public struct RoutinePrep: Codable, Sendable, Equatable {
    public var steps: [PrepStep]
    /// One short caveat line, like "Keep it under ten minutes".
    public var note: String?

    public init(steps: [PrepStep], note: String? = nil) { self.steps = steps; self.note = note }
}

public struct PrepStep: Codable, Sendable, Equatable {
    public var text: String
    /// A guide this step opens (shown in the app as a Routine), like the mobility to do before lifting.
    public var guideID: String?

    public init(text: String, guideID: String? = nil) { self.text = text; self.guideID = guideID }
}

public struct Workout: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var startedAt: Int64
    public var endedAt: Int64?
    public var routineID: String?
    public var notes: String?
    public var exercises: [ExerciseBlock]
    public var hevyID: String?
    /// A deliberately lighter session. It is kept in history but never becomes "last time": it doesn't change the routine
    /// and isn't what the next workout is compared with. Nil (workouts saved before this existed) means no.
    public var offDay: Bool?
    /// Strength, cardio or bodyweight, taken from the routine it started from. Nil for workouts saved before this existed:
    /// `Forge.kind(of:routines:tracking:)` works it out.
    public var kind: RoutineKind?
    /// Indoors or outdoors, for a cardio session.
    public var place: CardioPlace?
    /// Where an outdoor run went: the location fixes that counted, in order. Nil for everything else.
    public var route: [TrackPoint]?

    public init(id: String = UUID().uuidString, title: String, startedAt: Int64, endedAt: Int64? = nil,
                routineID: String? = nil, notes: String? = nil, exercises: [ExerciseBlock] = [], hevyID: String? = nil,
                offDay: Bool? = nil, kind: RoutineKind? = nil, place: CardioPlace? = nil, route: [TrackPoint]? = nil) {
        self.id = id; self.title = title; self.startedAt = startedAt; self.endedAt = endedAt
        self.routineID = routineID; self.notes = notes; self.exercises = exercises; self.hevyID = hevyID
        self.offDay = offDay; self.kind = kind; self.place = place; self.route = route
    }

    public var isOffDay: Bool { offDay ?? false }
}

/// One movement in a guide: what it is, and optionally how to do it.
public struct GuideStep: Codable, Sendable, Equatable {
    public var name: String
    public var cue: String?
    /// A looping drawing of the movement, if one has been made for it.
    public var figure: Figure?
    /// The goals this step serves (ids of `Goal`s), each shown as a small icon. Nil for most steps.
    public var goals: [String]?

    public init(name: String, cue: String? = nil, figure: Figure? = nil, goals: [String]? = nil) {
        self.name = name; self.cue = cue; self.figure = figure; self.goals = (goals?.isEmpty ?? true) ? nil : goals
    }
}

public struct GuideSection: Codable, Sendable, Equatable {
    /// May be empty: a guide with one untitled section is a flat list.
    public var title: String
    public var steps: [GuideStep]

    public init(title: String = "", steps: [GuideStep] = []) { self.title = title; self.steps = steps }
}

/// A list of steps to read through (a mobility or stretching sequence). Unlike a routine it is never started or logged.
public struct Guide: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    /// A line for the whole guide, such as how many reps of each step.
    public var notes: String?
    public var position: Int
    public var sections: [GuideSection]
    public var createdAt: Int64
    public var updatedAt: Int64

    /// An SF Symbol from `RoutineIcon.symbols`; nil shows one suggested by the title.
    public var icon: String?
    /// Mobility, flexibility or other. Nil (guides saved before this existed) shows the kind its title suggests: see `shownKind`.
    public var kind: GuideKind?

    public init(id: String = UUID().uuidString, title: String, notes: String? = nil, position: Int = 0, sections: [GuideSection] = [],
                createdAt: Int64 = Forge.nowMillis(), updatedAt: Int64 = Forge.nowMillis(), icon: String? = nil, kind: GuideKind? = nil) {
        self.id = id; self.title = title; self.notes = notes; self.position = position; self.sections = sections
        self.createdAt = createdAt; self.updatedAt = updatedAt; self.icon = icon; self.kind = kind
    }

    public var stepCount: Int { sections.reduce(0) { $0 + $1.steps.count } }
}

public enum PartOfDay: String, Codable, Sendable, CaseIterable { case morning, afternoon, evening }

/// One line of the training plan: how often a kind of training is meant to happen ("Strength, 4 days a week"), the
/// routines whose workouts count toward it, and the guides that go with it. Guides are never logged, so a line made only
/// of guides states its cadence without a tally.
/// Something the training is for, in the user's own words (a sport season, a strength to build). Routine exercises and
/// guide steps can each carry several; each shows as its icon, with the name (and note) as its tooltip.
public struct Goal: Codable, Sendable, Equatable, Identifiable {
    /// The icons a goal can have; the first is the default.
    public static let symbols = ["flag.fill", "trophy.fill", "figure.strengthtraining.functional", "figure.core.training", "figure.run", "figure.flexibility",
                                 "heart.fill", "bolt.fill", "star.fill", "target", "flame.fill", "sportscourt.fill"]

    public var id: String
    public var name: String
    /// An SF Symbol from `symbols`.
    public var icon: String
    /// One optional line said with the name, like why it matters.
    public var note: String?
    public var position: Int
    public var createdAt: Int64
    public var updatedAt: Int64
    /// How a move serves this goal, one or two short lines each, by move key (`Goal.key(exerciseID:)`,
    /// `Goal.key(step:)`): written once per move and goal, wherever the move is used. Nil when none. Optional so
    /// older copies, which don't know it, still read a goal that has it.
    public var moveNotes: [String: String]?

    public init(id: String = UUID().uuidString, name: String, icon: String = Goal.symbols[0], note: String? = nil, position: Int = 0,
                createdAt: Int64 = Forge.nowMillis(), updatedAt: Int64 = Forge.nowMillis(), moveNotes: [String: String]? = nil) {
        self.id = id; self.name = name; self.icon = icon; self.note = note; self.position = position
        self.createdAt = createdAt; self.updatedAt = updatedAt
        self.moveNotes = (moveNotes?.isEmpty ?? true) ? nil : moveNotes
    }

    /// The key of an exercise in `moveNotes`: its id.
    public static func key(exerciseID: String) -> String { exerciseID }

    /// The key of a guide step in `moveNotes`: "step:" and its name in lower case, so the same step in two step
    /// lists shares one line.
    public static func key(step name: String) -> String { "step:" + name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    /// "Name" or "Name: note", as the tooltip says it.
    public var tooltip: String { note.map { "\(name): \($0)" } ?? name }
}

public struct PlanItem: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    /// How many days a week, 1 to 7. Seven is every day.
    public var daysPerWeek: Int
    /// The days it may fall on, ISO numbered (1 Monday … 7 Sunday), in order. Nil means any day.
    public var weekdays: [Int]?
    public var partOfDay: PartOfDay?
    /// Routines whose workouts count toward the line: a day with a workout from any of them is a day done.
    public var routineIDs: [String]
    /// Guides that go with the line, read rather than logged.
    public var guideIDs: [String]
    public var notes: String?
    public var position: Int
    public var createdAt: Int64
    public var updatedAt: Int64

    public init(id: String = UUID().uuidString, title: String, daysPerWeek: Int, weekdays: [Int]? = nil, partOfDay: PartOfDay? = nil,
                routineIDs: [String] = [], guideIDs: [String] = [], notes: String? = nil, position: Int = 0,
                createdAt: Int64 = Forge.nowMillis(), updatedAt: Int64 = Forge.nowMillis()) {
        self.id = id; self.title = title; self.daysPerWeek = daysPerWeek; self.weekdays = weekdays; self.partOfDay = partOfDay
        self.routineIDs = routineIDs; self.guideIDs = guideIDs; self.notes = notes; self.position = position
        self.createdAt = createdAt; self.updatedAt = updatedAt
    }
}

/// A guide done on a day: one per guide per day, so marking it twice is the same as once.
public struct GuideDone: Codable, Sendable, Equatable, Hashable {
    /// The guide, or a cardio routine marked done without being started (see `Forge.setGuideDone`).
    public var guideID: String
    /// The day, yyyy-MM-dd, in the time zone of the device that marked it.
    public var date: String
    /// When it was marked: the completion time, the only time a mark has.
    public var loggedAt: Int64

    public init(guideID: String, date: String, loggedAt: Int64 = Forge.nowMillis()) {
        self.guideID = guideID; self.date = date; self.loggedAt = loggedAt
    }
}
