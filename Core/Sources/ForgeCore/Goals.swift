import Foundation
import GRDB

/// The shape an agent or script sends to create or replace a goal. On a replace, a field left out keeps its value.
public struct GoalInput: Codable, Sendable {
    public var id: String?
    public var name: String?
    /// An SF Symbol from `Goal.symbols`.
    public var icon: String?
    /// "" clears it.
    public var note: String?
    public var position: Int?
    /// How a move serves the goal, by move: an exercise's id or exact name, or "step:" and a guide step's name.
    /// Moves left out keep their line; "" clears one.
    public var moveNotes: [String: String]?

    public init(id: String? = nil, name: String? = nil, icon: String? = nil, note: String? = nil, position: Int? = nil,
                moveNotes: [String: String]? = nil) {
        self.id = id; self.name = name; self.icon = icon; self.note = note; self.position = position; self.moveNotes = moveNotes
    }
}

extension Forge {
    /// The goals, in display order.
    public func goals() throws -> [Goal] {
        try db.read { db in try Row.fetchAll(db, sql: "SELECT * FROM goals ORDER BY position, name COLLATE NOCASE, id").map(Store.decodeGoal) }
    }

    /// Creates a goal, or replaces the one with the same id. A blank name, a name another goal has, or an icon outside
    /// `Goal.symbols` is refused.
    @discardableResult
    public func putGoal(_ input: GoalInput, author: Author) throws -> Goal {
        let now = clock()
        let all = try goals()
        let existing = input.id.flatMap { id in all.first { $0.id == id } }
        let name = (input.name ?? existing?.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw ForgeError.invalid("a goal needs a name") }
        guard !all.contains(where: { $0.id != existing?.id && $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
            throw ForgeError.invalid("there is already a goal named \(name)")
        }
        let icon = input.icon ?? existing?.icon ?? Goal.symbols[0]
        guard Goal.symbols.contains(icon) else { throw ForgeError.invalid("icon is one of: \(Goal.symbols.joined(separator: ", "))") }
        let note = input.note.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } ?? existing?.note
        var moveNotes = existing?.moveNotes ?? [:]
        for (move, text) in input.moveNotes ?? [:] {
            let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
            moveNotes[try moveKey(move)] = line.isEmpty ? nil : line
        }
        let goal = Goal(id: input.id ?? UUID().uuidString, name: name, icon: icon, note: (note?.isEmpty ?? true) ? nil : note,
                        position: input.position ?? existing?.position ?? all.count, createdAt: existing?.createdAt ?? now, updatedAt: now,
                        moveNotes: moveNotes)
        try perform([.putGoal(goal)], author: author)
        return goal
    }

    /// The `Goal.moveNotes` key for what was given: an exercise's id or exact name (case ignored), or "step:" and a
    /// guide step's name. Anything else is refused.
    func moveKey(_ given: String) throws -> String {
        let text = given.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.lowercased().hasPrefix("step:") {
            let name = String(text.dropFirst(5))
            guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { throw ForgeError.invalid("a step key is step: and the step's name") }
            return Goal.key(step: name)
        }
        let all = try exercises()
        guard let exercise = all.first(where: { $0.id == text }) ?? all.first(where: { $0.name.caseInsensitiveCompare(text) == .orderedSame }) else {
            throw ForgeError.notFound("exercise \(text) (a move is an exercise's id or name, or step: and a step's name)")
        }
        return Goal.key(exerciseID: exercise.id)
    }

    /// Goal ids from ids or exact names (case ignored), without repeats; none is nil. An unknown one is refused.
    func resolveGoals(_ given: [String]?) throws -> [String]? {
        guard let given, !given.isEmpty else { return nil }
        let all = try goals()
        var ids: [String] = []
        for text in given {
            guard let goal = all.first(where: { $0.id == text }) ?? all.first(where: { $0.name.caseInsensitiveCompare(text) == .orderedSame }) else {
                throw ForgeError.notFound("goal \(text)")
            }
            if !ids.contains(goal.id) { ids.append(goal.id) }
        }
        return ids
    }
}
