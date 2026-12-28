import Foundation
import GRDB

public struct BodyweightEntry: Codable, Sendable, Equatable {
    public var date: String
    public var kg: Double
    public init(date: String, kg: Double) { self.date = date; self.kg = kg }
}

/// Everything in the database as plain data: a backup you can read, and a way to leave.
public struct ForgeExport: Codable, Sendable {
    public var version = 1
    public var exportedAt: String
    public var exercises: [Exercise]
    public var routines: [Routine]
    public var workouts: [Workout]
    public var bodyweight: [BodyweightEntry]
    public var recovery: [Recovery]
    public var guides: [Guide] = []
    public var plan: [PlanItem] = []
    public var guideDays: [GuideDone] = []
    public var goals: [Goal] = []
}

extension ForgeExport {
    /// Exports written before guides, the plan or guide days existed have no key for them.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        exportedAt = try c.decode(String.self, forKey: .exportedAt)
        exercises = try c.decode([Exercise].self, forKey: .exercises)
        routines = try c.decode([Routine].self, forKey: .routines)
        workouts = try c.decode([Workout].self, forKey: .workouts)
        bodyweight = try c.decode([BodyweightEntry].self, forKey: .bodyweight)
        recovery = try c.decode([Recovery].self, forKey: .recovery)
        guides = try c.decodeIfPresent([Guide].self, forKey: .guides) ?? []
        plan = try c.decodeIfPresent([PlanItem].self, forKey: .plan) ?? []
        guideDays = try c.decodeIfPresent([GuideDone].self, forKey: .guideDays) ?? []
        goals = try c.decodeIfPresent([Goal].self, forKey: .goals) ?? []
    }
}

extension Forge {
    /// Bodyweight entries, newest first (kilograms).
    public func bodyweights() throws -> [BodyweightEntry] {
        try db.read { db in
            try Row.fetchAll(db, sql: "SELECT date, kg FROM bodyweight ORDER BY date DESC").map { BodyweightEntry(date: $0["date"], kg: $0["kg"]) }
        }
    }

    public func deleteBodyweight(date: String, author: Author) throws {
        try perform([.deleteBodyweight(date: date)], author: author)
    }

    /// Pretty-printed JSON of every exercise, routine, guide, plan line, workout, bodyweight entry and recovery row.
    public func exportAll() throws -> Data {
        let export = ForgeExport(exportedAt: ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Double(clock()) / 1000)),
                                 exercises: try exercises(), routines: try routines(), workouts: try workouts(limit: Int.max),
                                 bodyweight: try bodyweights(), recovery: try recoveries(), guides: try guides(), plan: try planItems(), guideDays: try guideDays(), goals: try goals())
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(export)
    }
}
