import Foundation
import GRDB

enum Schema {
    static func migrator() -> DatabaseMigrator {
        var m = DatabaseMigrator()
        registerFirstYear(&m)
        registerGuidesAndLater(&m)
        return m
    }

    /// v1 to v8: the library, workouts, the op log, recovery and sync.
    private static func registerFirstYear(_ m: inout DatabaseMigrator) {
        m.registerMigration("v1") { db in try db.execute(sql: firstTables) }
        m.registerMigration("v2") { db in
            // A change whose undo was skipped stays applied (so it keeps protecting its entities) but is not offered again.
            try db.execute(sql: "ALTER TABLE ops ADD COLUMN voided INTEGER NOT NULL DEFAULT 0")
        }
        m.registerMigration("v3") { db in
            // Sleep and recovery per morning, one row per data source so Apple Health and Eight Sleep can coexist.
            try db.execute(sql: """
            CREATE TABLE recovery (
              date TEXT NOT NULL,
              source TEXT NOT NULL,
              sleep_seconds INTEGER,
              sleep_score REAL,
              hrv_ms REAL,
              resting_hr REAL,
              PRIMARY KEY (date, source)
            );
            """)
        }
        m.registerMigration("v4") { db in
            // Sync: every op gets a logical timestamp; each entity remembers the newest write it has seen (last writer wins).
            try db.execute(sql: """
            ALTER TABLE ops ADD COLUMN ts INTEGER;
            ALTER TABLE ops ADD COLUMN seq INTEGER;
            ALTER TABLE ops ADD COLUMN origin_device TEXT;
            ALTER TABLE ops ADD COLUMN origin_id INTEGER;
            ALTER TABLE ops ADD COLUMN local INTEGER NOT NULL DEFAULT 1;
            ALTER TABLE ops ADD COLUMN pushed INTEGER NOT NULL DEFAULT 0;
            UPDATE ops SET ts = created_at, origin_device = device, origin_id = local_id;
            CREATE INDEX ops_seq ON ops(seq);
            CREATE UNIQUE INDEX ops_origin ON ops(origin_device, origin_id);
            CREATE TABLE clocks (entity TEXT PRIMARY KEY, ts INTEGER NOT NULL, device TEXT NOT NULL);
            CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
            """)
            // Entities written before sync existed get the clock of the last op that touched them. Timestamps are made strictly
            // increasing per entity (two old ops in the same millisecond must still have a defined order).
            let decoder = JSONDecoder()
            var lastTs: [String: Int64] = [:]
            for row in try Row.fetchAll(db, sql: "SELECT local_id, payload, created_at, device FROM ops ORDER BY local_id") {
                // An op this build can't read touched no entity it knows of: it keeps its time but sets no clock.
                let keys = (try? decoder.decode(Op.self, from: Data((row["payload"] as String).utf8)))?.entityKeys ?? []
                let ts = max(row["created_at"] as Int64, (keys.compactMap { lastTs[$0] }.max() ?? 0) + 1)
                try db.execute(sql: "UPDATE ops SET ts = ? WHERE local_id = ?", arguments: [ts, row["local_id"] as Int64])
                for key in keys {
                    lastTs[key] = ts
                    try db.execute(sql: "INSERT OR REPLACE INTO clocks (entity, ts, device) VALUES (?, ?, ?)", arguments: [key, ts, row["device"] as String])
                }
            }
        }
        m.registerMigration("v5") { db in
            // Off days (kept in history, never "last time") and the rep range an exercise progresses in.
            try db.execute(sql: """
            ALTER TABLE workouts ADD COLUMN off_day INTEGER NOT NULL DEFAULT 0;
            ALTER TABLE routine_exercises ADD COLUMN reps_min INTEGER;
            ALTER TABLE routine_exercises ADD COLUMN reps_max INTEGER;
            ALTER TABLE workout_exercises ADD COLUMN reps_min INTEGER;
            ALTER TABLE workout_exercises ADD COLUMN reps_max INTEGER;
            """)
        }
        m.registerMigration("v6") { db in
            // "Do this or this": the other exercises that can fill a slot, as a JSON array of exercise ids.
            try db.execute(sql: """
            ALTER TABLE routine_exercises ADD COLUMN alternatives TEXT;
            ALTER TABLE workout_exercises ADD COLUMN alternatives TEXT;
            """)
        }
        m.registerMigration("v7") { db in
            // Guides: step lists to read through. A guide is always read and written whole, so its sections are one JSON column.
            try db.execute(sql: """
            CREATE TABLE guides (
              id TEXT PRIMARY KEY,
              title TEXT NOT NULL,
              notes TEXT,
              position INTEGER NOT NULL,
              sections TEXT NOT NULL DEFAULT '[]',
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL
            );
            """)
        }
        m.registerMigration("v8") { db in
            // The plan: how often each kind of training is meant to happen. Id lists and weekdays are JSON arrays.
            try db.execute(sql: """
            CREATE TABLE plan_items (
              id TEXT PRIMARY KEY,
              title TEXT NOT NULL,
              days_per_week INTEGER NOT NULL,
              weekdays TEXT,
              part_of_day TEXT,
              routine_ids TEXT NOT NULL DEFAULT '[]',
              guide_ids TEXT NOT NULL DEFAULT '[]',
              notes TEXT,
              position INTEGER NOT NULL,
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL
            );
            """)
        }
    }

    /// v9 on: guides, the plan and later columns.
    private static func registerGuidesAndLater(_ m: inout DatabaseMigrator) {
        m.registerMigration("v9") { db in
            // Guides done, one row per guide per day (yyyy-MM-dd).
            try db.execute(sql: """
            CREATE TABLE guide_done (
              guide_id TEXT NOT NULL,
              date TEXT NOT NULL,
              logged_at INTEGER NOT NULL,
              PRIMARY KEY (guide_id, date)
            );
            """)
        }
        m.registerMigration("v10") { db in
            // Each routine's and guide's own icon (an SF Symbol name); null shows one suggested by the title.
            try db.execute(sql: "ALTER TABLE routines ADD COLUMN icon TEXT; ALTER TABLE guides ADD COLUMN icon TEXT;")
        }
        m.registerMigration("v11") { db in
            // "Before you work out" and "After you work out": which exercises sit there, and the routine's short steps (JSON).
            try db.execute(sql: """
            ALTER TABLE routine_exercises ADD COLUMN phase TEXT;
            ALTER TABLE workout_exercises ADD COLUMN phase TEXT;
            ALTER TABLE routines ADD COLUMN before_prep TEXT;
            ALTER TABLE routines ADD COLUMN after_prep TEXT;
            """)
        }
        m.registerMigration("v12") { db in
            // Strength, cardio or bodyweight on routines and workouts (null: worked out from the title and exercises), and
            // indoors or outdoors for a cardio session. Nothing already stored changes.
            try db.execute(sql: """
            ALTER TABLE routines ADD COLUMN kind TEXT;
            ALTER TABLE workouts ADD COLUMN kind TEXT;
            ALTER TABLE workouts ADD COLUMN place TEXT;
            """)
        }
        m.registerMigration("v13") { db in
            // A cardio routine's place (indoors or outdoors) and the weekdays a routine is usually done (a JSON array of 1-7).
            try db.execute(sql: """
            ALTER TABLE routines ADD COLUMN place TEXT;
            ALTER TABLE routines ADD COLUMN days TEXT;
            """)
        }
        m.registerMigration("v14") { db in
            // An outdoor run's route: a JSON array of location fixes. Nothing already stored changes.
            try db.execute(sql: "ALTER TABLE workouts ADD COLUMN route TEXT")
        }
        m.registerMigration("v15") { db in
            // A ramp-up set's share of the first working weight. Nothing already stored changes.
            try db.execute(sql: """
            ALTER TABLE routine_sets ADD COLUMN ramp_percent REAL;
            ALTER TABLE workout_sets ADD COLUMN ramp_percent REAL;
            """)
        }
        m.registerMigration("v16") { db in
            // Progressive overload: a set's suggested weight and reps, and a block's own weight step. Nothing stored changes.
            try db.execute(sql: """
            ALTER TABLE routine_sets ADD COLUMN target_kg REAL;
            ALTER TABLE routine_sets ADD COLUMN target_reps INTEGER;
            ALTER TABLE workout_sets ADD COLUMN target_kg REAL;
            ALTER TABLE workout_sets ADD COLUMN target_reps INTEGER;
            ALTER TABLE routine_exercises ADD COLUMN step_kg REAL;
            ALTER TABLE workout_exercises ADD COLUMN step_kg REAL;
            """)
        }
        m.registerMigration("v17") { db in
            // Main lifts, which stand out in routines and workouts. Nothing stored changes.
            try db.execute(sql: "ALTER TABLE exercises ADD COLUMN is_main_lift INTEGER NOT NULL DEFAULT 0")
        }
        m.registerMigration("v18") { db in
            // A routine's alternatives (a JSON array of routine ids) and its fixed-order switch, and a guide's kind.
            // Nothing stored changes.
            try db.execute(sql: """
            ALTER TABLE routines ADD COLUMN alternatives TEXT;
            ALTER TABLE routines ADD COLUMN fixed_order INTEGER NOT NULL DEFAULT 0;
            ALTER TABLE guides ADD COLUMN kind TEXT;
            """)
        }
        m.registerMigration("v19") { db in
            // Goals (what the training is for), and the goals each exercise of a routine or workout carries (a JSON
            // array of goal ids). A guide step's goals live in the guide's sections JSON.
            try db.execute(sql: """
            CREATE TABLE goals (
              id TEXT PRIMARY KEY,
              name TEXT NOT NULL,
              icon TEXT NOT NULL,
              note TEXT,
              position INTEGER NOT NULL,
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL
            );
            ALTER TABLE routine_exercises ADD COLUMN goals TEXT;
            ALTER TABLE workout_exercises ADD COLUMN goals TEXT;
            """)
        }
        m.registerMigration("v20") { db in
            // How each move serves a goal: a JSON object on the goal, move key to one or two short lines.
            try db.execute(sql: "ALTER TABLE goals ADD COLUMN move_notes TEXT")
        }
    }

    /// The tables of the first version (v1).
    private static let firstTables = """
    CREATE TABLE exercises (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      equipment TEXT,
      primary_muscle TEXT,
      secondary_muscles TEXT NOT NULL DEFAULT '[]',
      tracking TEXT NOT NULL,
      is_custom INTEGER NOT NULL DEFAULT 1,
      hevy_id TEXT UNIQUE,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    );
    CREATE TABLE routines (
      id TEXT PRIMARY KEY,
      title TEXT NOT NULL,
      folder TEXT,
      position INTEGER NOT NULL,
      hevy_id TEXT UNIQUE,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    );
    CREATE TABLE routine_exercises (
      routine_id TEXT NOT NULL REFERENCES routines(id) ON DELETE CASCADE,
      position INTEGER NOT NULL,
      exercise_id TEXT NOT NULL,
      notes TEXT,
      rest_seconds INTEGER NOT NULL DEFAULT 0,
      superset_id INTEGER,
      PRIMARY KEY (routine_id, position)
    );
    CREATE INDEX routine_exercises_exercise ON routine_exercises(exercise_id);
    CREATE TABLE routine_sets (
      routine_id TEXT NOT NULL,
      exercise_position INTEGER NOT NULL,
      position INTEGER NOT NULL,
      type TEXT NOT NULL,
      weight_kg REAL, reps INTEGER, duration_seconds INTEGER, distance_meters REAL, rpe REAL,
      completed INTEGER NOT NULL DEFAULT 0,
      PRIMARY KEY (routine_id, exercise_position, position),
      FOREIGN KEY (routine_id, exercise_position) REFERENCES routine_exercises(routine_id, position) ON DELETE CASCADE
    );
    CREATE TABLE workouts (
      id TEXT PRIMARY KEY,
      title TEXT NOT NULL,
      started_at INTEGER NOT NULL,
      ended_at INTEGER,
      routine_id TEXT,
      notes TEXT,
      hevy_id TEXT UNIQUE
    );
    CREATE INDEX workouts_started ON workouts(started_at);
    CREATE TABLE workout_exercises (
      workout_id TEXT NOT NULL REFERENCES workouts(id) ON DELETE CASCADE,
      position INTEGER NOT NULL,
      exercise_id TEXT NOT NULL,
      notes TEXT,
      rest_seconds INTEGER NOT NULL DEFAULT 0,
      superset_id INTEGER,
      PRIMARY KEY (workout_id, position)
    );
    CREATE INDEX workout_exercises_exercise ON workout_exercises(exercise_id);
    CREATE TABLE workout_sets (
      workout_id TEXT NOT NULL,
      exercise_position INTEGER NOT NULL,
      position INTEGER NOT NULL,
      type TEXT NOT NULL,
      weight_kg REAL, reps INTEGER, duration_seconds INTEGER, distance_meters REAL, rpe REAL,
      completed INTEGER NOT NULL DEFAULT 0,
      PRIMARY KEY (workout_id, exercise_position, position),
      FOREIGN KEY (workout_id, exercise_position) REFERENCES workout_exercises(workout_id, position) ON DELETE CASCADE
    );
    CREATE TABLE bodyweight (date TEXT PRIMARY KEY, kg REAL NOT NULL);
    CREATE TABLE ops (
      local_id INTEGER PRIMARY KEY AUTOINCREMENT,
      device TEXT NOT NULL,
      author TEXT NOT NULL,
      kind TEXT NOT NULL,
      payload TEXT NOT NULL,
      inverse TEXT,
      created_at INTEGER NOT NULL,
      undone_by INTEGER,
      undoes INTEGER
    );
    """
}
