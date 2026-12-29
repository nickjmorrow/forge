import ArgumentParser
import ForgeCore
import Foundation

struct ForgeCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "forge",
        abstract: "Workout tracker data: the Library (exercises, routines, guides), the plan, workouts, stats. Prints JSON.",
        subcommands: [ExerciseGroup.self, RoutineGroup.self, GuideGroup.self, IconsCommand.self, PlanGroup.self, GoalGroup.self, WorkoutGroup.self, StatsGroup.self, BodyweightGroup.self, RecoveryGroup.self,
                      SchemaCommand.self, ExportCommand.self, SyncSetup.self, SyncCommand.self, SyncServe.self, SQLCommand.self, UndoCommand.self, ChangesCommand.self, ImportHevy.self])
}

/// The icons a routine or guide can have, for `icon` in `routine put` and `guide put`.
struct IconsCommand: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "icons", abstract: "The SF Symbol names a routine or guide may use as its icon, and setting one.",
                                                    subcommands: [List.self, Set.self], defaultSubcommand: List.self)

    struct List: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "The icons to choose from.")
        struct Entry: Codable { let symbol: String; let label: String }
        func run() throws { try Output.json(RoutineIcon.choices.map { Entry(symbol: $0.symbol, label: $0.label) }) }
    }

    struct Set: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Set only the icon of a routine or guide (\"\" clears it).")
        @OptionGroup var global: GlobalOptions
        @Argument var id: String
        @Argument var icon: String
        struct Result: Codable { let id: String; let icon: String; let changeId: Int64? }
        func run() throws {
            let changeId = try global.open().setIcon(id: id, icon: icon, author: global.author)
            try Output.json(Result(id: id, icon: icon, changeId: changeId))
        }
    }
}

// MARK: exercises

struct ExerciseGroup: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "exercise", abstract: "The exercise library.",
                                                    subcommands: [List.self, Show.self, Put.self, Add.self, Delete.self])

    struct List: ParsableCommand {
        @OptionGroup var global: GlobalOptions
        @Option(help: "Keep exercises whose name, equipment or muscles contain this.") var match: String?
        func run() throws { try Output.json(try global.open().exercises(matching: match)) }
    }

    struct Show: ParsableCommand {
        @OptionGroup var global: GlobalOptions
        @Argument var id: String
        struct Usage: Codable { var workouts: Int; var routines: Int }
        struct Detail: Codable { var exercise: Exercise; var usage: Usage; var records: PersonalRecords }
        func run() throws {
            let forge = try global.open()
            guard let e = try forge.exercise(id: id) else { throw ForgeError.notFound("exercise \(id)") }
            let u = try forge.usage(ofExercise: id)
            try Output.json(Detail(exercise: e, usage: Usage(workouts: u.workouts, routines: u.routines), records: try forge.personalRecords(exerciseID: id)))
        }
    }

    struct Put: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Create an exercise, or update the given fields of one by id, from JSON: name, equipment, primaryMuscle, secondaryMuscles, tracking, isCustom, id.")
        @OptionGroup var global: GlobalOptions
        @Option(help: "The exercise as JSON.") var json: String
        func run() throws { try Output.json(try global.open().putExercise(try decodeJSON(ExerciseInput.self, json), author: global.author)) }
    }

    struct Add: ParsableCommand {
        @OptionGroup var global: GlobalOptions
        @Option var name: String
        @Option var equipment: String?
        @Option(help: "Primary muscle.") var muscle: String?
        @Option(help: "Secondary muscle; repeat for several.") var secondary: [String] = []
        @Option var tracking: TrackingType = .weightReps
        func run() throws {
            let forge = try global.open()
            let exercise = Exercise(name: name, equipment: equipment, primaryMuscle: muscle, secondaryMuscles: secondary, tracking: tracking)
            try forge.perform([.putExercise(exercise)], author: global.author)
            try Output.json(exercise)
        }
    }

    struct Delete: ParsableCommand {
        @OptionGroup var global: GlobalOptions
        @Argument var id: String
        @Option(name: .customLong("merge-into"), help: "Move this exercise's history to another exercise id.") var mergeInto: String?
        @Flag(help: "Delete even if it has history, removing it from every routine and workout.") var force = false
        func run() throws {
            let change = try global.open().deleteExercise(id: id, mergeInto: mergeInto, force: force, author: global.author)
            try Output.json(["changeId": change])
        }
    }
}

// MARK: routines

struct RoutineView: Codable {
    struct Block: Codable {
        var exerciseID: String
        var name: String
        var notes: String?
        var restSeconds: Int
        var supersetID: Int?
        var repsMin: Int?
        var repsMax: Int?
        var alternatives: [String]?
        var alternativeNames: [String]?
        var sets: [SetEntry]
        var phase: BlockPhase?
        /// Ids of the goals this exercise serves (see `forge goal list`).
        var goals: [String]?
    }
    var id: String
    var title: String
    var folder: String?
    var position: Int
    /// Its own icon, or the one shown for its title when it has none.
    var icon: String
    var before: RoutinePrep?
    var after: RoutinePrep?
    /// Its own kind (strength, cardio or bodyweight), or the one suggested by its title and exercises when it has none.
    var kind: RoutineKind
    /// A cardio routine's place: indoor or outdoor.
    var place: CardioPlace?
    /// The weekdays it is usually done, 1 (Monday) to 7 (Sunday).
    var days: [Int]?
    /// Routines that are versions of the same thing: any one done fills the day's slot.
    var alternatives: [String]?
    /// True when finishing a workout never reorders the exercises.
    var fixedOrder: Bool?
    var exercises: [Block]

    init(_ r: Routine, names: [String: String], tracking: [String: TrackingType] = [:]) {
        id = r.id; title = r.title; folder = r.folder; position = r.position; icon = r.shownIcon; before = r.before; after = r.after
        kind = r.shownKind { tracking[$0] }; place = r.place; days = r.days; alternatives = r.alternatives; fixedOrder = r.fixedOrder
        exercises = r.exercises.map { Block(exerciseID: $0.exerciseID, name: names[$0.exerciseID] ?? $0.exerciseID, notes: $0.notes,
                                            restSeconds: $0.restSeconds, supersetID: $0.supersetID, repsMin: $0.repsMin, repsMax: $0.repsMax, alternatives: $0.alternatives,
                                            alternativeNames: $0.alternatives?.map { names[$0] ?? $0 }, sets: $0.sets, phase: $0.phase, goals: $0.goals) }
    }
}

struct RoutineGroup: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "routine", abstract: "Routines, shown in the app as Strength workouts, Cardio sessions or a Bodyweight list (by kind): what a workout starts from.",
                                                    subcommands: [List.self, Show.self, Put.self, Delete.self, Reorder.self, RemoveExercise.self])

    static func names(_ forge: Forge) throws -> [String: String] {
        Dictionary(try forge.exercises().map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
    }

    static func tracking(_ forge: Forge) throws -> [String: TrackingType] {
        Dictionary(try forge.exercises().map { ($0.id, $0.tracking) }, uniquingKeysWith: { a, _ in a })
    }

    struct List: ParsableCommand {
        @OptionGroup var global: GlobalOptions
        func run() throws {
            let forge = try global.open()
            let names = try RoutineGroup.names(forge)
            try Output.json(try forge.routines().map { RoutineView($0, names: names, tracking: try RoutineGroup.tracking(forge)) })
        }
    }

    struct Show: ParsableCommand {
        @OptionGroup var global: GlobalOptions
        @Argument var id: String
        func run() throws {
            let forge = try global.open()
            guard let routine = try forge.routine(id: id) else { throw ForgeError.notFound("routine \(id)") }
            try Output.json(RoutineView(routine, names: try RoutineGroup.names(forge), tracking: try RoutineGroup.tracking(forge)))
        }
    }

    struct Put: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Create a routine, or replace one by id, from JSON. Fields: title, folder, position, id, kind (strength, cardio or bodyweight), place (indoor or outdoor, for cardio), days (weekdays usually done, 1 = Monday to 7), alternatives (ids of routines that are versions of the same thing, like an indoor and an outdoor run: one done fills the day), fixedOrder (true: finishing a workout never reorders the exercises), exercises: [{exercise (name) or exerciseID, notes, restSeconds, supersetID, repsMin and repsMax (the rep range to progress in), alternatives (ids or names of exercises that can be done instead), goals (ids or names of goals it serves: forge goal list), sets: [{weightLb or weightKg, reps, type (normal|warmup|failure|drop), durationSeconds, distanceMeters, rpe}]}].")
        @OptionGroup var global: GlobalOptions
        @Option(help: "The routine as JSON.") var json: String
        func run() throws {
            let forge = try global.open()
            let r = try forge.putRoutine(try decodeJSON(RoutineInput.self, json), author: global.author)
            try Output.json(RoutineView(r, names: try RoutineGroup.names(forge), tracking: try RoutineGroup.tracking(forge)))
        }
    }

    struct Delete: ParsableCommand {
        @OptionGroup var global: GlobalOptions
        @Argument var id: String
        func run() throws { try Output.json(["changeId": try global.open().perform([.deleteRoutine(id: id)], author: global.author)]) }
    }

    struct Reorder: ParsableCommand {
        @OptionGroup var global: GlobalOptions
        @Argument(help: "Every routine id, in the new order.") var ids: [String]
        func run() throws { try Output.json(["changeId": try global.open().reorderRoutines(ids, author: global.author)]) }
    }

    struct RemoveExercise: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "remove-exercise",
            abstract: "Remove every exercise whose name contains any NAME from all routines (workout history is untouched).")
        @OptionGroup var global: GlobalOptions
        @Argument var names: [String]
        @Flag(help: "Show what would change without changing it.") var preview = false

        struct Outcome: Codable { var applied: Bool; var changeId: Int64?; var routines: [RoutineChange] }

        func run() throws {
            let forge = try global.open()
            let affected = try forge.previewRemoveExercises(matching: names)
            if preview { return try Output.json(Outcome(applied: false, changeId: nil, routines: affected)) }
            let ids = try forge.exerciseIDs(nameContaining: names)
            let change = try forge.removeExercisesFromRoutines(exerciseIDs: ids, author: global.author)
            try Output.json(Outcome(applied: change != nil, changeId: change, routines: affected))
        }
    }
}

// MARK: workouts and stats

struct WorkoutGroup: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "workout", abstract: "Past workouts.",
                                                    subcommands: [List.self, Show.self, Put.self, Delete.self])

    struct List: ParsableCommand {
        @OptionGroup var global: GlobalOptions
        @Option var limit = 20
        func run() throws {
            let forge = try global.open()
            let names = try RoutineGroup.names(forge)
            try Output.json(try forge.workouts(limit: limit).map { WorkoutView($0, names: names) })
        }
    }

    struct Show: ParsableCommand {
        @OptionGroup var global: GlobalOptions
        @Argument var id: String
        func run() throws {
            let forge = try global.open()
            guard let w = try forge.workout(id: id) else { throw ForgeError.notFound("workout \(id)") }
            try Output.json(WorkoutView(w, names: try RoutineGroup.names(forge)))
        }
    }

    struct Put: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Create a workout, or replace one by id, from JSON. Fields: title, startedAt (ISO-8601, required), endedAt, notes, routineID, offDay (true for a deliberately lighter session that never counts as \"last time\"), kind (strength, cardio or bodyweight; left out keeps it), place (indoor or outdoor, for cardio), id, exercises: [{exercise (name) or exerciseID, notes, restSeconds, sets: [{weightLb or weightKg, reps, type, durationSeconds, distanceMeters, rpe}]}]. Sets default to completed.")
        @OptionGroup var global: GlobalOptions
        @Option(help: "The workout as JSON.") var json: String
        func run() throws {
            let forge = try global.open()
            let w = try forge.putWorkout(try decodeJSON(WorkoutInput.self, json), author: global.author)
            try Output.json(WorkoutView(w, names: try RoutineGroup.names(forge)))
        }
    }

    struct Delete: ParsableCommand {
        @OptionGroup var global: GlobalOptions
        @Argument var id: String
        func run() throws { try Output.json(["changeId": try global.open().perform([.deleteWorkout(id: id)], author: global.author)]) }
    }
}

struct WorkoutView: Codable {
    var id: String
    var title: String
    var startedAt: String
    var endedAt: String?
    var notes: String?
    var routineID: String?
    var offDay: Bool?
    var kind: RoutineKind?
    var place: CardioPlace?
    /// An outdoor run's route, summed up: how many location fixes it has and the time for each mile and kilometer
    /// (the points themselves stay in the database).
    var routePoints: Int?
    var mileSplits: [Split]?
    var kmSplits: [Split]?
    var exercises: [RoutineView.Block]

    init(_ w: Workout, names: [String: String]) {
        kind = w.kind; place = w.place
        if let route = w.route, !route.isEmpty {
            routePoints = route.count
            mileSplits = Splits.of(route, unitMeters: 1609.344)
            kmSplits = Splits.of(route, unitMeters: 1000)
        }
        func iso(_ ms: Int64) -> String { ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Double(ms) / 1000)) }
        id = w.id; title = w.title; startedAt = iso(w.startedAt); endedAt = w.endedAt.map(iso); notes = w.notes; routineID = w.routineID; offDay = w.offDay
        exercises = w.exercises.map { RoutineView.Block(exerciseID: $0.exerciseID, name: names[$0.exerciseID] ?? $0.exerciseID, notes: $0.notes,
                                                        restSeconds: $0.restSeconds, supersetID: $0.supersetID, repsMin: $0.repsMin, repsMax: $0.repsMax, alternatives: $0.alternatives,
                                            alternativeNames: $0.alternatives?.map { names[$0] ?? $0 }, sets: $0.sets, phase: $0.phase) }
    }
}

// MARK: guides

struct GuideGroup: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "guide", abstract: "Guides, shown as Routines in the app: step lists to read through (mobility, flexibility, bodyweight and similar). Never started or logged.",
                                                    subcommands: [List.self, Show.self, Put.self, Delete.self, Reorder.self, Done.self, Undone.self, Days.self, Stats.self])

    struct List: ParsableCommand {
        @OptionGroup var global: GlobalOptions
        func run() throws { try Output.json(try global.open().guides()) }
    }

    struct Done: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Mark a guide done on a day (today unless --date). Marking it again changes nothing. Also takes a cardio routine's id: a session simply done, saved with the time it was marked, where a started session is a workout.")
        @OptionGroup var global: GlobalOptions
        @Argument var id: String
        @Option(help: "The day, like 2026-12-07. Default: today.") var date: String?
        func run() throws {
            let forge = try global.open()
            let changeId = try forge.setGuideDone(guideID: id, date: date ?? Forge.dayString(Date()), done: true, author: global.author)
            try Output.json(GuideDayResult(guideID: id, date: date ?? Forge.dayString(Date()), done: true, changeId: changeId))
        }
    }

    struct Undone: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Take away a guide's (or cardio routine's) done mark for a day (today unless --date).")
        @OptionGroup var global: GlobalOptions
        @Argument var id: String
        @Option(help: "The day, like 2026-12-07. Default: today.") var date: String?
        func run() throws {
            let forge = try global.open()
            let changeId = try forge.setGuideDone(guideID: id, date: date ?? Forge.dayString(Date()), done: false, author: global.author)
            try Output.json(GuideDayResult(guideID: id, date: date ?? Forge.dayString(Date()), done: false, changeId: changeId))
        }
    }

    struct Days: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Days guides were done, newest first. A cardio routine marked done is listed the same way, its id as guideID.")
        @OptionGroup var global: GlobalOptions
        @Option(help: "First day, like 2026-11-01.") var since: String?
        func run() throws { try Output.json(try global.open().guideDays(since: since)) }
    }

    struct Stats: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "How often each guide was done: days this week (Monday on), in the last 28 days, and the latest day.")
        @OptionGroup var global: GlobalOptions
        func run() throws { try Output.json(try global.open().guideStats()) }
    }

    struct Show: ParsableCommand {
        @OptionGroup var global: GlobalOptions
        @Argument var id: String
        func run() throws {
            guard let guide = try global.open().guide(id: id) else { throw ForgeError.notFound("guide \(id)") }
            try Output.json(guide)
        }
    }

    struct Put: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Create a guide, or replace one by id, from JSON (always the whole guide). Fields: title, id, notes (a line for the whole guide), position, kind (mobility, flexibility or other; left out keeps it), sections: [{title, steps: [{name, cue, goals (ids or names of goals the step serves: forge goal list)}]}].")
        @OptionGroup var global: GlobalOptions
        @Option(help: "The guide as JSON.") var json: String
        func run() throws { try Output.json(try global.open().putGuide(try decodeJSON(GuideInput.self, json), author: global.author)) }
    }

    struct Delete: ParsableCommand {
        @OptionGroup var global: GlobalOptions
        @Argument var id: String
        func run() throws { try Output.json(["changeId": try global.open().perform([.deleteGuide(id: id)], author: global.author)]) }
    }

    struct Reorder: ParsableCommand {
        @OptionGroup var global: GlobalOptions
        @Argument(help: "Every guide id, in the new order.") var ids: [String]
        func run() throws { try Output.json(["changeId": try global.open().reorderGuides(ids, author: global.author)]) }
    }
}

struct GuideDayResult: Encodable {
    let guideID: String
    let date: String
    let done: Bool
    /// Nil when nothing changed (already marked, or already unmarked).
    let changeId: Int64?

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(guideID, forKey: .guideID)
        try c.encode(date, forKey: .date)
        try c.encode(done, forKey: .done)
        try c.encode(changeId, forKey: .changeId)   // null rather than missing
    }

    private enum CodingKeys: String, CodingKey { case guideID, date, done, changeId }
}

// MARK: plan

/// A plan line as the CLI prints it: the line, its cadence in words, the names it points to, and this week so far.
struct PlanLineView: Encodable {
    let item: PlanItem
    let cadence: String
    let routines: [String]
    let guides: [String]
    let week: PlanProgress
    let forToday: Bool

    init(_ item: PlanItem, forge: Forge, workouts: [Workout], guideDays: [GuideDone], now: Date) throws {
        let allRoutines = try forge.routines()
        let routineTitles = Dictionary(uniqueKeysWithValues: allRoutines.map { ($0.id, $0.title) })
        let guideTitles = Dictionary(uniqueKeysWithValues: try forge.guides().map { ($0.id, $0.title) })
        self.item = item
        cadence = item.cadence
        routines = item.routineIDs.compactMap { routineTitles[$0] }
        guides = item.guideIDs.compactMap { guideTitles[$0] }
        week = item.progress(workouts: workouts, guideDays: guideDays, routines: allRoutines, now: now)
        forToday = item.isForToday(week, now: now)
    }

    func encode(to encoder: Encoder) throws {
        try item.encode(to: encoder)
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(cadence, forKey: .cadence)
        try c.encode(routines, forKey: .routines)
        try c.encode(guides, forKey: .guides)
        try c.encode(week, forKey: .week)
        try c.encode(forToday, forKey: .forToday)
    }

    private enum Key: String, CodingKey { case cadence, routines, guides, week, forToday }
}

struct PlanGroup: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "plan", abstract: "The plan: how often each kind of training is meant to happen, and how this week stands (weeks start Monday).",
                                                    subcommands: [List.self, Show.self, Put.self, Delete.self])

    static func views(_ items: [PlanItem], _ forge: Forge) throws -> [PlanLineView] {
        let workouts = try forge.workouts(limit: 200)
        let since = Forge.dayString(Date().addingTimeInterval(-8 * 86_400))
        let guideDays = try forge.guideDays(since: since)
        return try items.map { try PlanLineView($0, forge: forge, workouts: workouts, guideDays: guideDays, now: Date()) }
    }

    struct List: ParsableCommand {
        @OptionGroup var global: GlobalOptions
        func run() throws { let forge = try global.open(); try Output.json(try PlanGroup.views(try forge.planItems(), forge)) }
    }

    struct Show: ParsableCommand {
        @OptionGroup var global: GlobalOptions
        @Argument var id: String
        func run() throws {
            let forge = try global.open()
            guard let item = try forge.planItem(id: id) else { throw ForgeError.notFound("plan line \(id)") }
            try Output.json(try PlanGroup.views([item], forge)[0])
        }
    }

    struct Put: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Create a plan line, or replace one by id, from JSON (always the whole line). Fields: title, id, daysPerWeek (1-7, 7 is every day), weekdays ([1-7], 1 is Monday; omit for any day), partOfDay (morning|afternoon|evening), routineIDs (workouts from these count), guideIDs, notes, position.")
        @OptionGroup var global: GlobalOptions
        @Option(help: "The plan line as JSON.") var json: String
        func run() throws {
            let forge = try global.open()
            try Output.json(try PlanGroup.views([try forge.putPlanItem(try decodeJSON(PlanItemInput.self, json), author: global.author)], forge)[0])
        }
    }

    struct Delete: ParsableCommand {
        @OptionGroup var global: GlobalOptions
        @Argument var id: String
        func run() throws { try Output.json(["changeId": try global.open().perform([.deletePlanItem(id: id)], author: global.author)]) }
    }
}

struct GoalGroup: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "goal", abstract: "Goals: what the training is for. A routine exercise or a guide step can carry several (its goals field); each shows in the app as its icon, with the name as the tooltip.",
                                                    subcommands: [List.self, Put.self, Delete.self])

    struct List: ParsableCommand {
        @OptionGroup var global: GlobalOptions
        func run() throws { try Output.json(try global.open().goals()) }
    }

    struct Put: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Create a goal, or replace one by id, from JSON. Fields: name, id, icon (one of: \(Goal.symbols.joined(separator: ", "))), note (one line said with the name; \"\" clears it), position, moveNotes (how a move serves the goal, one or two short lines each: an object from a move to its line, where a move is an exercise's id or name, or step: and a guide step's name; moves left out keep their line, \"\" clears one). On a replace, a field left out keeps its value.")
        @OptionGroup var global: GlobalOptions
        @Option(help: "The goal as JSON.") var json: String
        func run() throws { try Output.json(try global.open().putGoal(try decodeJSON(GoalInput.self, json), author: global.author)) }
    }

    struct Delete: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Delete a goal and take it off every exercise and step that carried it.")
        @OptionGroup var global: GlobalOptions
        @Argument var id: String
        func run() throws { try Output.json(["changeId": try global.open().perform([.deleteGoal(id: id)], author: global.author)]) }
    }
}

func decodeJSON<T: Decodable>(_ type: T.Type, _ text: String) throws -> T {
    do { return try JSONDecoder().decode(type, from: Data(text.utf8)) } catch {
        throw ForgeError.invalid("invalid JSON for \(T.self): \(error)")
    }
}

struct BodyweightGroup: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "bodyweight", abstract: "Bodyweight by day.", subcommands: [Set.self, List.self])

    struct Set: ParsableCommand {
        @OptionGroup var global: GlobalOptions
        @Argument(help: "Day, like 2026-10-20.") var date: String
        @Option var lb: Double?
        @Option var kg: Double?
        func run() throws {
            let forge = try global.open()
            try forge.setBodyweight(date: date, pounds: lb, kg: kg, author: global.author)
            try Output.json(try forge.query(sql: "select date, kg from bodyweight where date = '\(date)'"))
        }
    }

    struct List: ParsableCommand {
        @OptionGroup var global: GlobalOptions
        @Option var limit = 90
        func run() throws { try Output.json(try global.open().query(sql: "select date, kg from bodyweight order by date desc", limit: limit)) }
    }
}

struct SchemaCommand: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "schema", abstract: "The database tables, for writing `forge sql` queries (weights are kg, times are milliseconds since epoch).")
    @OptionGroup var global: GlobalOptions
    func run() throws {
        try Output.json(try global.open().query(sql: "select name, sql from sqlite_master where type = 'table' and name not like 'sqlite_%' and name not like 'grdb_%' order by name"))
    }
}

struct StatsGroup: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "stats", abstract: "Progress numbers.",
                                                    subcommands: [PRs.self, History.self, WeeklySets.self])

    struct PRs: ParsableCommand {
        static let configuration = CommandConfiguration(commandName: "prs")
        @OptionGroup var global: GlobalOptions
        @Argument var exerciseID: String
        func run() throws { try Output.json(try global.open().personalRecords(exerciseID: exerciseID)) }
    }

    struct History: ParsableCommand {
        @OptionGroup var global: GlobalOptions
        @Argument var exerciseID: String
        @Option var limit = 20
        func run() throws { try Output.json(try global.open().exerciseHistory(exerciseID: exerciseID, limit: limit)) }
    }

    struct WeeklySets: ParsableCommand {
        static let configuration = CommandConfiguration(commandName: "weekly-sets")
        @OptionGroup var global: GlobalOptions
        @Option var weeks = 8
        func run() throws {
            let since = Forge.nowMillis() - Int64(weeks) * 7 * 24 * 3600 * 1000
            try Output.json(try global.open().weeklySets(since: since))
        }
    }
}

// MARK: sql, undo, changes, import

struct SQLCommand: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "sql", abstract: "Run one read-only SELECT against the database.")
    @OptionGroup var global: GlobalOptions
    @Argument var statement: String
    @Option var limit = 500
    func run() throws { try Output.json(try global.open().query(sql: statement, limit: limit)) }
}

struct UndoCommand: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "undo", abstract: "Undo the latest change by --author (default claude).")
    @OptionGroup var global: GlobalOptions
    func run() throws { try Output.json(try global.open().undo(author: global.author)) }
}

struct ChangesCommand: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "changes", abstract: "The change log (milliseconds since epoch for --since).")
    @OptionGroup var global: GlobalOptions
    @Option var since: Int64 = 0
    @Option(name: .customLong("by"), help: "Only changes by this author: me, claude or importer.") var by: Author?
    func run() throws { try Output.json(try global.open().changes(since: since, author: by)) }
}

struct ImportHevy: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "import-hevy",
        abstract: "Import exercises, routines and workouts from Hevy (API key in $HEVY_API_KEY, or --from-dir with templates.json, routines.json, workouts.json).")
    @OptionGroup var global: GlobalOptions
    @Option(name: .customLong("from-dir")) var fromDir: String?

    func run() async throws {
        let forge = try global.open()
        let templates: [HevyTemplate], routines: [HevyRoutine], workouts: [HevyWorkout]
        if let fromDir {
            (templates, routines, workouts) = try HevyImporter.load(directory: URL(fileURLWithPath: fromDir))
        } else {
            guard let key = ProcessInfo.processInfo.environment["HEVY_API_KEY"], !key.isEmpty else {
                throw ForgeError.invalid("HEVY_API_KEY is not set (or pass --from-dir)")
            }
            let client = HevyClient(apiKey: key)
            templates = try await client.fetchAllTemplates()
            routines = try await client.fetchAllRoutines()
            workouts = try await client.fetchAllWorkouts()
        }
        let importer = HevyImporter(forge: forge)
        try Output.json(try importer.importAll(templates: templates, routines: routines, workouts: workouts))
    }
}

struct RecoveryGroup: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "recovery", abstract: "Sleep and recovery per morning (Apple Health, Eight Sleep).",
                                                    subcommands: [Put.self, List.self])

    struct Put: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Save recovery rows from JSON: an object or an array of {date (YYYY-MM-DD, the morning), source (apple_health, eight_sleep, …), sleepSeconds, sleepScore, hrvMs, restingHR}. Only the given fields change.")
        @OptionGroup var global: GlobalOptions
        @Option(help: "One row or an array of rows as JSON.") var json: String
        func run() throws {
            let rows: [Recovery]
            if let many = try? JSONDecoder().decode([Recovery].self, from: Data(json.utf8)) { rows = many } else { rows = [try decodeJSON(Recovery.self, json)] }
            let forge = try global.open()
            try forge.putRecoveries(rows, author: global.author)
            try Output.json(["saved": rows.count])
        }
    }

    struct List: ParsableCommand {
        @OptionGroup var global: GlobalOptions
        @Option(help: "First day, YYYY-MM-DD.") var from: String?
        @Option(help: "Last day, YYYY-MM-DD.") var to: String?
        func run() throws { try Output.json(try global.open().recoveries(from: from, to: to)) }
    }
}

struct ExportCommand: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "export", abstract: "Everything as one JSON document (a backup you can read). Prints it, or writes it with --out.")
    @OptionGroup var global: GlobalOptions
    @Option(help: "Write to this file instead of printing.") var out: String?
    func run() throws {
        let data = try global.open().exportAll()
        if let out {
            try data.write(to: URL(fileURLWithPath: (out as NSString).expandingTildeInPath), options: .atomic)
            try Output.json(["wrote": out, "bytes": "\(data.count)"])
        } else {
            Output.current.text += String(decoding: data, as: UTF8.self) + "\n"
        }
    }
}
