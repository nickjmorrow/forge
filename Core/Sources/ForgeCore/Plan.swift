import Foundation
import GRDB

/// The shape an agent or script sends to create or replace a plan line (always the whole line).
public struct PlanItemInput: Codable, Sendable {
    public var id: String?
    public var title: String
    public var daysPerWeek: Int
    public var weekdays: [Int]?
    public var partOfDay: PartOfDay?
    public var routineIDs: [String]?
    public var guideIDs: [String]?
    public var notes: String?
    public var position: Int?
}

extension PlanItem {
    /// The line as it should be saved: trimmed text, weekdays sorted without repeats, ids without repeats. A blank title, a
    /// count outside 1–7, a weekday outside 1–7, or more days a week than the allowed weekdays give is refused.
    public func normalized() throws -> PlanItem {
        func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        func unique(_ ids: [String]) -> [String] { var seen = Set<String>(); return ids.filter { seen.insert($0).inserted } }
        var p = self
        p.title = trimmed(title)
        guard !p.title.isEmpty else { throw ForgeError.invalid("a plan line needs a title") }
        guard (1...7).contains(daysPerWeek) else { throw ForgeError.invalid("daysPerWeek must be 1 to 7 (7 is every day)") }
        if let days = weekdays {
            guard days.allSatisfy({ (1...7).contains($0) }) else { throw ForgeError.invalid("weekdays are 1 (Monday) to 7 (Sunday)") }
            let sorted = Array(Set(days)).sorted()
            guard !sorted.isEmpty else { throw ForgeError.invalid("weekdays can't be empty: leave it out for any day") }
            guard daysPerWeek <= sorted.count else {
                throw ForgeError.invalid("\(daysPerWeek) days a week don't fit in \(sorted.count) allowed weekday\(sorted.count == 1 ? "" : "s")")
            }
            p.weekdays = sorted.count == 7 ? nil : sorted
        }
        p.routineIDs = unique(routineIDs)
        p.guideIDs = unique(guideIDs)
        p.notes = notes.map(trimmed).flatMap { $0.isEmpty ? nil : $0 }
        return p
    }

    /// "Every day", "4 days a week", "Sat or Sun", "Mon, Wed and Fri", "2 days a week, Mon to Fri", with ", mornings" after it
    /// when a part of day is set.
    public var cadence: String {
        let names = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        func list(_ days: [Int], last: String) -> String {
            let words = days.map { names[$0 - 1] }
            return words.count <= 1 ? words.joined() : words.dropLast().joined(separator: ", ") + " \(last) " + words.last!
        }
        var text: String
        if let days = weekdays {
            if days == [1, 2, 3, 4, 5] {
                text = daysPerWeek == 5 ? "Weekdays" : "\(Self.count(daysPerWeek)), Mon to Fri"
            } else if daysPerWeek == days.count {
                text = list(days, last: "and")
            } else if daysPerWeek == 1 {
                text = days == [6, 7] ? "Once on the weekend" : "Once, on " + list(days, last: "or")
            } else {
                text = "\(Self.count(daysPerWeek)), on " + list(days, last: "or")
            }
        } else {
            text = daysPerWeek == 7 ? "Every day" : Self.count(daysPerWeek)
        }
        if let part = partOfDay { text += ", in the \(part.rawValue)" }
        return text
    }

    private static func count(_ n: Int) -> String { n == 1 ? "Once a week" : "\(n) days a week" }
}

/// How a plan line stands in the current week (Monday to Sunday).
public struct PlanProgress: Codable, Sendable, Equatable {
    public enum Status: String, Codable, Sendable {
        /// The week's count is reached.
        case done
        /// The week's count isn't reached yet. There is deliberately no "behind": the plan is a habit to come back to, not
        /// a grade, so nothing here says a week is lost.
        case open
        /// The line names no workouts and no guides, so there is nothing to tally.
        case notTracked
    }

    public var itemID: String
    public var status: Status
    /// Days this week with a workout that counts, or one of the line's guides or routines marked done, as yyyy-MM-dd.
    public var doneDays: [String]
    public var target: Int
    public var doneToday: Bool
    /// Today is an allowed day, nothing counted yet today, and the week still needs more.
    public var dueToday: Bool

    public var doneCount: Int { doneDays.count }

    public init(itemID: String, status: Status, doneDays: [String], target: Int, doneToday: Bool, dueToday: Bool) {
        self.itemID = itemID
        self.status = status
        self.doneDays = doneDays
        self.target = target
        self.doneToday = doneToday
        self.dueToday = dueToday
    }
}

extension PlanItem {
    /// This week's standing, from logged workouts and done marks. Weeks start on Monday; a workout counts on the
    /// day it started, a mark (a guide, or a routine simply done) on the day it was marked for.
    /// `routines`, when given, lets an alternative of a listed routine (see `Routine.slot`) count like the routine itself.
    public func progress(workouts: [Workout], guideDays: [GuideDone] = [], routines: [Routine] = [], now: Date, calendar base: Calendar = .current) -> PlanProgress {
        var calendar = base
        calendar.firstWeekday = 2
        let isoWeekday = { (date: Date) in (calendar.component(.weekday, from: date) + 5) % 7 + 1 }
        let allowed = Set(weekdays ?? Array(1...7))
        let today = calendar.startOfDay(for: now)
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? today
        let weekEnd = calendar.date(byAdding: .day, value: 7, to: weekStart) ?? today
        let listed = Set(routineIDs)
        let counted = listed.union(routines.filter { listed.contains($0.id) }.flatMap { $0.slot(in: routines) })
        var days = Set<Date>()
        for w in workouts {
            guard let routine = w.routineID, counted.contains(routine) else { continue }
            let started = Date(timeIntervalSince1970: Double(w.startedAt) / 1000)
            guard started >= weekStart, started < weekEnd else { continue }
            days.insert(calendar.startOfDay(for: started))
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        // A cardio routine marked done counts like a workout from it.
        let marked = counted.union(guideIDs)
        for d in guideDays where marked.contains(d.guideID) {
            guard let day = formatter.date(from: d.date).map(calendar.startOfDay(for:)), day >= weekStart, day < weekEnd else { continue }
            days.insert(day)
        }
        let doneDays = days.sorted().map(formatter.string(from:))
        let doneToday = days.contains(today)
        let needed = daysPerWeek - days.count
        let todayISO = isoWeekday(now)
        let status: PlanProgress.Status
        let tracked = !(routineIDs.isEmpty && guideIDs.isEmpty)
        if !tracked {
            status = .notTracked
        } else if needed <= 0 {
            status = .done
        } else {
            status = .open
        }
        return PlanProgress(itemID: id, status: status, doneDays: doneDays, target: daysPerWeek, doneToday: doneToday,
                            dueToday: tracked && needed > 0 && !doneToday && allowed.contains(todayISO))
    }

    /// True when the line is meant for today: every day, or today is one of its weekdays and the week still needs it.
    /// Unlike `PlanProgress.dueToday` this also covers a line with nothing to tally.
    public func isForToday(_ progress: PlanProgress, now: Date, calendar base: Calendar = .current) -> Bool {
        let todayISO = (base.component(.weekday, from: now) + 5) % 7 + 1
        if progress.status == .notTracked { return weekdays.map { $0.contains(todayISO) } ?? (daysPerWeek == 7) }
        return progress.dueToday
    }
}

extension Forge {
    /// The plan, in display order.
    public func planItems() throws -> [PlanItem] {
        try db.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM plan_items ORDER BY position, title COLLATE NOCASE, id").map(Store.decodePlanItem)
        }
    }

    /// Creates a plan line, or replaces the one with the same id (keeping its creation time and, unless given, its position).
    /// Every routine and guide id must exist.
    @discardableResult
    public func putPlanItem(_ input: PlanItemInput, author: Author) throws -> PlanItem {
        let now = clock()
        let existing = try input.id.flatMap { try planItem(id: $0) }
        let routineIDs = input.routineIDs ?? [], guideIDs = input.guideIDs ?? []
        let knownRoutines = Set(try routines().map(\.id)), knownGuides = Set(try guides().map(\.id))
        if let unknown = routineIDs.first(where: { !knownRoutines.contains($0) }) { throw ForgeError.notFound("routine \(unknown)") }
        if let unknown = guideIDs.first(where: { !knownGuides.contains($0) }) { throw ForgeError.notFound("guide \(unknown)") }
        let item = try PlanItem(id: input.id ?? UUID().uuidString, title: input.title, daysPerWeek: input.daysPerWeek, weekdays: input.weekdays,
                                partOfDay: input.partOfDay, routineIDs: routineIDs, guideIDs: guideIDs, notes: input.notes,
                                position: try input.position ?? existing?.position ?? planItems().count,
                                createdAt: existing?.createdAt ?? now, updatedAt: now).normalized()
        try perform([.putPlanItem(item)], author: author)
        return item
    }
}
