import Foundation
import GRDB

/// How often one guide has been done, as of a day.
public struct GuideStats: Codable, Sendable, Equatable {
    public var guideID: String
    public var title: String
    /// Days done in the current week (Monday to Sunday).
    public var thisWeek: Int
    /// Days done in the 28 days ending today.
    public var last4Weeks: Int
    /// The latest day done, yyyy-MM-dd, or nil if never.
    public var lastDone: String?
    public var doneToday: Bool
}

extension Forge {
    /// The day a date falls on, yyyy-MM-dd in the calendar's time zone: how guide days are stored.
    public static func dayString(_ date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    /// Guide days, newest first; from `since` (yyyy-MM-dd) on when given.
    public func guideDays(since: String? = nil) throws -> [GuideDone] {
        try db.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM guide_done WHERE date >= ? ORDER BY date DESC, guide_id", arguments: [since ?? ""])
                .map(Store.decodeGuideDone)
        }
    }

    /// Marks a guide done on a day (yyyy-MM-dd), or takes the mark away. Marking a day already marked, or unmarking one that
    /// isn't, changes nothing and returns nil; otherwise returns the change id.
    ///
    /// `guideID` may also be a cardio routine's id: a session simply done, saved with the time it was marked and nothing
    /// else. A session that is started is a workout instead, with its start and end. Strength and bodyweight routines are
    /// refused: they are logged by their sets.
    @discardableResult
    public func setGuideDone(guideID: String, date: String, done: Bool, author: Author) throws -> Int64? {
        if try guide(id: guideID) == nil {
            guard let routine = try routine(id: guideID) else { throw ForgeError.notFound("guide or cardio routine \(guideID)") }
            let tracking = Dictionary(try exercises().map { ($0.id, $0.tracking) }, uniquingKeysWith: { first, _ in first })
            guard routine.shownKind(tracking: { tracking[$0] }) == .cardio else {
                throw ForgeError.invalid("\(routine.title) is logged by its sets: only a guide or a cardio routine can be marked done")
            }
        }
        guard Self.isDay(date) else { throw ForgeError.invalid("date must be a day like 2026-12-07") }
        let marked = try db.read { try Store.guideDone(guideID, date, $0) } != nil
        guard marked != done else { return nil }
        return try perform([done ? .putGuideDone(GuideDone(guideID: guideID, date: date, loggedAt: clock())) : .deleteGuideDone(guideID: guideID, date: date)],
                           author: author)
    }

    /// Each guide in display order with how often it was done: this week, the last 28 days, and the latest day.
    public func guideStats(now: Date = Date(), calendar base: Calendar = .current) throws -> [GuideStats] {
        var calendar = base
        calendar.firstWeekday = 2
        let today = Self.dayString(now, calendar: calendar)
        let weekStart = Self.dayString(calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now, calendar: calendar)
        let fourWeeksStart = Self.dayString(calendar.date(byAdding: .day, value: -27, to: now) ?? now, calendar: calendar)
        let byGuide = Dictionary(grouping: try guideDays(), by: \.guideID)
        return try guides().map { g in
            let days = (byGuide[g.id] ?? []).map(\.date).filter { $0 <= today }
            return GuideStats(guideID: g.id, title: g.title, thisWeek: days.filter { $0 >= weekStart }.count,
                              last4Weeks: days.filter { $0 >= fourWeeksStart }.count, lastDone: days.max(), doneToday: days.contains(today))
        }
    }
}
