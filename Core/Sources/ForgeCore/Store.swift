import Foundation
import GRDB

/// Row-level reads and whole-aggregate writes. Routines and workouts are always rewritten as a unit.
enum Store {
    static func recovery(date: String, source: String, _ db: Database) throws -> Recovery? {
        try Row.fetchOne(db, sql: "SELECT * FROM recovery WHERE date = ? AND source = ?", arguments: [date, source]).map(decodeRecovery)
    }

    static func decodeRecovery(_ r: Row) -> Recovery {
        Recovery(date: r["date"], source: r["source"], sleepSeconds: r["sleep_seconds"], sleepScore: r["sleep_score"], hrvMs: r["hrv_ms"], restingHR: r["resting_hr"])
    }

    static func exercise(_ id: String, _ db: Database) throws -> Exercise? {
        try Row.fetchOne(db, sql: "SELECT * FROM exercises WHERE id = ?", arguments: [id]).map(decodeExercise)
    }

    static func decodeExercise(_ r: Row) -> Exercise {
        let secondary = (r["secondary_muscles"] as String?).flatMap { try? JSONDecoder().decode([String].self, from: Data($0.utf8)) } ?? []
        return Exercise(id: r["id"], name: r["name"], equipment: r["equipment"], primaryMuscle: r["primary_muscle"],
                        secondaryMuscles: secondary, tracking: TrackingType(rawValue: r["tracking"]) ?? .weightReps,
                        isCustom: r["is_custom"], hevyID: r["hevy_id"], createdAt: r["created_at"], updatedAt: r["updated_at"],
                        isMainLift: (r["is_main_lift"] as Bool?) == true ? true : nil)
    }

    static func writeExercise(_ e: Exercise, _ db: Database) throws {
        let secondary = String(decoding: try JSONEncoder().encode(e.secondaryMuscles), as: UTF8.self)
        try db.execute(sql: """
            INSERT INTO exercises (id, name, equipment, primary_muscle, secondary_muscles, tracking, is_custom, hevy_id, created_at, updated_at, is_main_lift)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET name = excluded.name, equipment = excluded.equipment, primary_muscle = excluded.primary_muscle,
              secondary_muscles = excluded.secondary_muscles, tracking = excluded.tracking, is_custom = excluded.is_custom,
              hevy_id = excluded.hevy_id, created_at = excluded.created_at, updated_at = excluded.updated_at, is_main_lift = excluded.is_main_lift
            """, arguments: [e.id, e.name, e.equipment, e.primaryMuscle, secondary, e.tracking.rawValue, e.isCustom, e.hevyID, e.createdAt, e.updatedAt,
                             e.isMainLift == true])
    }

    static func routine(_ id: String, _ db: Database) throws -> Routine? {
        try Row.fetchOne(db, sql: "SELECT * FROM routines WHERE id = ?", arguments: [id]).map { try decodeRoutine($0, db) }
    }

    static func decodeRoutine(_ r: Row, _ db: Database) throws -> Routine {
        let id: String = r["id"]
        return Routine(id: id, title: r["title"], folder: r["folder"], position: r["position"],
                       exercises: try blocks(table: "routine_exercises", setTable: "routine_sets", keyColumn: "routine_id", key: id, db),
                       hevyID: r["hevy_id"], createdAt: r["created_at"], updatedAt: r["updated_at"], icon: r["icon"],
                       before: decodePrep(r["before_prep"]), after: decodePrep(r["after_prep"]),
                       kind: (r["kind"] as String?).flatMap(RoutineKind.init(rawValue:)), place: place(r),
                       days: (r["days"] as String?).flatMap { try? JSONDecoder().decode([Int].self, from: Data($0.utf8)) },
                       alternatives: decodeAlternatives(r["alternatives"]), fixedOrder: (r["fixed_order"] as Bool) ? true : nil)
    }

    static func writeRoutine(_ r: Routine, _ db: Database) throws {
        try db.execute(sql: "DELETE FROM routines WHERE id = ?", arguments: [r.id])
        try db.execute(sql: """
                           INSERT INTO routines (id, title, folder, position, hevy_id, created_at, updated_at, icon, before_prep, after_prep, kind, place, days,
                                                 alternatives, fixed_order)
                           VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                           """,
                       arguments: [r.id, r.title, r.folder, r.position, r.hevyID, r.createdAt, r.updatedAt, r.icon, try encodePrep(r.before), try encodePrep(r.after),
                                   r.kind?.rawValue, r.place?.rawValue, try r.days.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) },
                                   try r.alternatives.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) }, r.fixedOrder == true])
        try writeBlocks(r.exercises, table: "routine_exercises", setTable: "routine_sets", keyColumn: "routine_id", key: r.id, db)
    }

    static func guide(_ id: String, _ db: Database) throws -> Guide? {
        try Row.fetchOne(db, sql: "SELECT * FROM guides WHERE id = ?", arguments: [id]).map(decodeGuide)
    }

    static func decodeGuide(_ r: Row) throws -> Guide {
        Guide(id: r["id"], title: r["title"], notes: r["notes"], position: r["position"],
              sections: try JSONDecoder().decode([GuideSection].self, from: Data((r["sections"] as String).utf8)),
              createdAt: r["created_at"], updatedAt: r["updated_at"], icon: r["icon"],
              kind: (r["kind"] as String?).flatMap(GuideKind.init(rawValue:)))
    }

    static func writeGuide(_ g: Guide, _ db: Database) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try db.execute(sql: "INSERT OR REPLACE INTO guides (id, title, notes, position, sections, created_at, updated_at, icon, kind) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                       arguments: [g.id, g.title, g.notes, g.position, String(decoding: try encoder.encode(g.sections), as: UTF8.self), g.createdAt, g.updatedAt, g.icon,
                                   g.kind?.rawValue])
    }

    static func goal(_ id: String, _ db: Database) throws -> Goal? {
        try Row.fetchOne(db, sql: "SELECT * FROM goals WHERE id = ?", arguments: [id]).map(decodeGoal)
    }

    private static var sortedEncoder: JSONEncoder { let e = JSONEncoder(); e.outputFormatting = .sortedKeys; return e }

    static func decodeGoal(_ r: Row) -> Goal {
        Goal(id: r["id"], name: r["name"], icon: r["icon"], note: r["note"], position: r["position"], createdAt: r["created_at"], updatedAt: r["updated_at"],
             moveNotes: (r["move_notes"] as String?).flatMap { try? JSONDecoder().decode([String: String].self, from: Data($0.utf8)) })
    }

    static func writeGoal(_ g: Goal, _ db: Database) throws {
        try db.execute(sql: "INSERT OR REPLACE INTO goals (id, name, icon, note, position, created_at, updated_at, move_notes) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
                       arguments: [g.id, g.name, g.icon, g.note, g.position, g.createdAt, g.updatedAt,
                                   try g.moveNotes.map { String(decoding: try sortedEncoder.encode($0), as: UTF8.self) }])
    }

    static func planItem(_ id: String, _ db: Database) throws -> PlanItem? {
        try Row.fetchOne(db, sql: "SELECT * FROM plan_items WHERE id = ?", arguments: [id]).map(decodePlanItem)
    }

    static func decodePlanItem(_ r: Row) throws -> PlanItem {
        func ids(_ column: String) throws -> [String] { try JSONDecoder().decode([String].self, from: Data((r[column] as String).utf8)) }
        let weekdays = try (r["weekdays"] as String?).map { try JSONDecoder().decode([Int].self, from: Data($0.utf8)) }
        return PlanItem(id: r["id"], title: r["title"], daysPerWeek: r["days_per_week"], weekdays: weekdays,
                        partOfDay: (r["part_of_day"] as String?).flatMap(PartOfDay.init(rawValue:)),
                        routineIDs: try ids("routine_ids"), guideIDs: try ids("guide_ids"), notes: r["notes"], position: r["position"],
                        createdAt: r["created_at"], updatedAt: r["updated_at"])
    }

    static func writePlanItem(_ p: PlanItem, _ db: Database) throws {
        func json(_ value: some Encodable) throws -> String { String(decoding: try JSONEncoder().encode(value), as: UTF8.self) }
        try db.execute(sql: """
            INSERT OR REPLACE INTO plan_items (id, title, days_per_week, weekdays, part_of_day, routine_ids, guide_ids, notes, position, created_at, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """, arguments: [p.id, p.title, p.daysPerWeek, try p.weekdays.map(json), p.partOfDay?.rawValue, try json(p.routineIDs),
                               try json(p.guideIDs), p.notes, p.position, p.createdAt, p.updatedAt])
    }

    static func guideDone(_ guideID: String, _ date: String, _ db: Database) throws -> GuideDone? {
        try Row.fetchOne(db, sql: "SELECT * FROM guide_done WHERE guide_id = ? AND date = ?", arguments: [guideID, date]).map(decodeGuideDone)
    }

    static func decodeGuideDone(_ r: Row) -> GuideDone { GuideDone(guideID: r["guide_id"], date: r["date"], loggedAt: r["logged_at"]) }

    static func workout(_ id: String, _ db: Database) throws -> Workout? {
        try Row.fetchOne(db, sql: "SELECT * FROM workouts WHERE id = ?", arguments: [id]).map { try decodeWorkout($0, db) }
    }

    static func decodeWorkout(_ r: Row, _ db: Database) throws -> Workout {
        let id: String = r["id"]
        return Workout(id: id, title: r["title"], startedAt: r["started_at"], endedAt: r["ended_at"], routineID: r["routine_id"],
                       notes: r["notes"],
                       exercises: try blocks(table: "workout_exercises", setTable: "workout_sets", keyColumn: "workout_id", key: id, db),
                       hevyID: r["hevy_id"], offDay: offDay(r), kind: kind(r), place: place(r), route: try route(r))
    }

    static func route(_ r: Row) throws -> [TrackPoint]? {
        guard let text = r["route"] as String? else { return nil }
        return try JSONDecoder().decode([TrackPoint].self, from: Data(text.utf8))
    }

    /// Stored as 0/1; read back as nil when off so a workout round-trips unchanged whether or not it ever carried the field.
    static func offDay(_ r: Row) -> Bool? { (r["off_day"] as Bool) ? true : nil }
    static func kind(_ r: Row) -> RoutineKind? { (r["kind"] as String?).flatMap(RoutineKind.init(rawValue:)) }
    static func place(_ r: Row) -> CardioPlace? { (r["place"] as String?).flatMap(CardioPlace.init(rawValue:)) }

    static func writeWorkout(_ w: Workout, _ db: Database) throws {
        try db.execute(sql: "DELETE FROM workouts WHERE id = ?", arguments: [w.id])
        try db.execute(sql: "INSERT INTO workouts (id, title, started_at, ended_at, routine_id, notes, hevy_id, off_day, kind, place, route) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                       arguments: [w.id, w.title, w.startedAt, w.endedAt, w.routineID, w.notes, w.hevyID, w.isOffDay, w.kind?.rawValue, w.place?.rawValue,
                                   try w.route.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) }])
        try writeBlocks(w.exercises, table: "workout_exercises", setTable: "workout_sets", keyColumn: "workout_id", key: w.id, db)
    }

    static func blocks(table: String, setTable: String, keyColumn: String, key: String, _ db: Database) throws -> [ExerciseBlock] {
        let exerciseRows = try Row.fetchAll(db, sql: "SELECT * FROM \(table) WHERE \(keyColumn) = ? ORDER BY position", arguments: [key])
        let setRows = try Row.fetchAll(db, sql: "SELECT * FROM \(setTable) WHERE \(keyColumn) = ? ORDER BY exercise_position, position", arguments: [key])
        return makeBlocks(exerciseRows: exerciseRows, setRows: setRows)
    }

    /// Builds the exercise blocks of one routine or workout from its already-fetched (ordered) exercise and set rows.
    static func makeBlocks(exerciseRows: [Row], setRows: [Row]) -> [ExerciseBlock] {
        var setsByPosition: [Int: [SetEntry]] = [:]
        for r in setRows {
            let position: Int = r["exercise_position"]
            setsByPosition[position, default: []].append(SetEntry(
                type: SetType(rawValue: r["type"]) ?? .normal, weightKg: r["weight_kg"], reps: r["reps"],
                durationSeconds: r["duration_seconds"], distanceMeters: r["distance_meters"], rpe: r["rpe"], completed: r["completed"],
                rampPercent: r["ramp_percent"], target: target(kg: r["target_kg"], reps: r["target_reps"])))
        }
        return exerciseRows.map { r in
            let position: Int = r["position"]
            return ExerciseBlock(exerciseID: r["exercise_id"], notes: r["notes"], restSeconds: r["rest_seconds"],
                                 supersetID: r["superset_id"], repsMin: r["reps_min"], repsMax: r["reps_max"],
                                 alternatives: decodeAlternatives(r["alternatives"]), sets: setsByPosition[position] ?? [],
                                 phase: (r["phase"] as String?).flatMap(BlockPhase.init(rawValue:)), stepKg: r["step_kg"],
                                 goals: decodeAlternatives(r["goals"]))
        }
    }

    static func target(kg: Double?, reps: Int?) -> SetTarget? { reps.map { SetTarget(weightKg: kg, reps: $0) } }

    static func decodePrep(_ json: String?) -> RoutinePrep? {
        json.flatMap { try? JSONDecoder().decode(RoutinePrep.self, from: Data($0.utf8)) }
    }

    static func encodePrep(_ prep: RoutinePrep?) throws -> String? {
        try prep.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) }
    }

    static func decodeAlternatives(_ json: String?) -> [String]? {
        json.flatMap { try? JSONDecoder().decode([String].self, from: Data($0.utf8)) }
    }

    /// Same as `makeBlocks`, for rows selected with the explicit column lists in `decodeWorkouts` (read by position).
    static func makeBlocksByIndex(exerciseRows: [Row], setRows: [Row]) -> [ExerciseBlock] {
        var setsByPosition: [Int: [SetEntry]] = [:]
        for r in setRows {
            let type: String = r[2]
            setsByPosition[r[1] as Int, default: []].append(SetEntry(
                type: SetType(rawValue: type) ?? .normal, weightKg: r[3], reps: r[4], durationSeconds: r[5], distanceMeters: r[6], rpe: r[7], completed: r[8],
                rampPercent: r[9], target: target(kg: r[10], reps: r[11])))
        }
        return exerciseRows.map { r in
            ExerciseBlock(exerciseID: r[2], notes: r[3], restSeconds: r[4], supersetID: r[5], repsMin: r[6], repsMax: r[7],
                          alternatives: decodeAlternatives(r[8]), sets: setsByPosition[r[1] as Int] ?? [],
                          phase: (r[9] as String?).flatMap(BlockPhase.init(rawValue:)), stepKg: r[10])
        }
    }

    /// Decodes many workouts with two queries (all their exercises, all their sets) instead of two per workout.
    static func decodeWorkouts(_ rows: [Row], _ db: Database) throws -> [Workout] {
        var exercisesByWorkout: [String: [Row]] = [:], setsByWorkout: [String: [Row]] = [:]
        let ids = rows.map { $0["id"] as String }
        for chunk in stride(from: 0, to: ids.count, by: 500).map({ Array(ids[$0..<min($0 + 500, ids.count)]) }) {
            let marks = chunk.map { _ in "?" }.joined(separator: ",")
            // Explicit column lists and index access: decoding by column name dominates when there are tens of thousands of sets.
            for r in try Row.fetchAll(db, sql: "SELECT workout_id, position, exercise_id, notes, rest_seconds, superset_id, reps_min, reps_max, alternatives, phase, step_kg FROM workout_exercises WHERE workout_id IN (\(marks)) ORDER BY workout_id, position", arguments: StatementArguments(chunk)) {
                exercisesByWorkout[r[0], default: []].append(r)
            }
            for r in try Row.fetchAll(db, sql: "SELECT workout_id, exercise_position, type, weight_kg, reps, duration_seconds, distance_meters, rpe, completed, ramp_percent, target_kg, target_reps FROM workout_sets WHERE workout_id IN (\(marks)) ORDER BY workout_id, exercise_position, position", arguments: StatementArguments(chunk)) {
                setsByWorkout[r[0], default: []].append(r)
            }
        }
        return rows.map { r in
            let id: String = r["id"]
            return Workout(id: id, title: r["title"], startedAt: r["started_at"], endedAt: r["ended_at"], routineID: r["routine_id"], notes: r["notes"],
                           exercises: makeBlocksByIndex(exerciseRows: exercisesByWorkout[id] ?? [], setRows: setsByWorkout[id] ?? []), hevyID: r["hevy_id"],
                           offDay: offDay(r), kind: kind(r), place: place(r), route: try? route(r))
        }
    }

    static func writeBlocks(_ blocks: [ExerciseBlock], table: String, setTable: String, keyColumn: String, key: String, _ db: Database) throws {
        for (i, b) in blocks.enumerated() {
            try db.execute(sql: "INSERT INTO \(table) (\(keyColumn), position, exercise_id, notes, rest_seconds, superset_id, reps_min, reps_max, alternatives, phase, step_kg, goals) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                           arguments: [key, i, b.exerciseID, b.notes, b.restSeconds, b.supersetID, b.repsMin, b.repsMax,
                                       try b.alternatives.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) }, b.phase?.rawValue, b.stepKg,
                                       try b.goals.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) }])
            for (j, s) in b.sets.enumerated() {
                try db.execute(sql: """
                    INSERT INTO \(setTable) (\(keyColumn), exercise_position, position, type, weight_kg, reps, duration_seconds, distance_meters, rpe, completed, ramp_percent, target_kg, target_reps)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, arguments: [key, i, j, s.type.rawValue, s.weightKg, s.reps, s.durationSeconds, s.distanceMeters, s.rpe, s.completed, s.rampPercent,
                                     s.target?.weightKg, s.target?.reps])
            }
        }
    }
}

extension Forge {
    public func exercise(id: String) throws -> Exercise? { try db.read { try Store.exercise(id, $0) } }
    public func routine(id: String) throws -> Routine? { try db.read { try Store.routine(id, $0) } }
    public func workout(id: String) throws -> Workout? { try db.read { try Store.workout(id, $0) } }
    public func guide(id: String) throws -> Guide? { try db.read { try Store.guide(id, $0) } }
    public func planItem(id: String) throws -> PlanItem? { try db.read { try Store.planItem(id, $0) } }
    public func goal(id: String) throws -> Goal? { try db.read { try Store.goal(id, $0) } }
    public func bodyweight(date: String) throws -> Double? {
        try db.read { try Double.fetchOne($0, sql: "SELECT kg FROM bodyweight WHERE date = ?", arguments: [date]) }
    }
}
