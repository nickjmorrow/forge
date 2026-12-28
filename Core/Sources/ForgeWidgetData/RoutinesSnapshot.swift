import Foundation

/// What the Routines home-screen widget shows, written by the iPhone app into the app group after each reload and read
/// by the widget, which can't open the database. It holds the whole week's sessions, so the widget turns to the next
/// day's at midnight without the app, and only today's done marks, so a new day always starts with clear circles.
public struct RoutinesSnapshot: Codable, Equatable, Sendable {
    /// A routine to start: today's strength workout (or cardio on a day without one).
    public struct Session: Codable, Equatable, Sendable {
        public var id: String
        public var title: String
        /// A short line under the title, such as "6 exercises".
        public var detail: String
        /// Other routines that fill the same slot (an indoor run for an outdoor one): one of them done is this done.
        /// Optional so a snapshot written before this existed still reads.
        public var alternatives: [String]?
        public init(id: String, title: String, detail: String, alternatives: [String]? = nil) {
            self.id = id; self.title = title; self.detail = detail; self.alternatives = alternatives
        }
    }

    /// A routine to check off (mobility, a stretch): marked done for the day with one tap.
    public struct Check: Codable, Equatable, Sendable {
        public var id: String
        public var title: String
        /// An SF Symbol name.
        public var icon: String
        /// True for one that shows only once it is done (a cardio session ticked off): the widget lists what is done,
        /// never a second thing to start. Optional so a snapshot written before this existed still reads.
        public var showsOnlyWhenDone: Bool?
        public init(id: String, title: String, icon: String, showsOnlyWhenDone: Bool? = nil) {
            self.id = id; self.title = title; self.icon = icon; self.showsOnlyWhenDone = showsOnlyWhenDone
        }
    }

    /// The session for each weekday, 1 (Monday) to 7 (Sunday); a day without one is an open day.
    public var sessions: [Int: Session]
    public var checks: [Check]
    /// The day (yyyy-MM-dd) the marks below are for.
    public var day: String
    /// Sessions and checks done on `day`, by id.
    public var done: Set<String>

    public init(sessions: [Int: Session], checks: [Check], day: String, done: Set<String>) {
        self.sessions = sessions; self.checks = checks; self.day = day; self.done = done
    }
}

/// A check-off tapped in the widget, waiting for the app to save it. It holds the wanted state, not a toggle, so a
/// second tap before the app opens simply replaces it.
public struct PendingMark: Codable, Equatable, Hashable, Sendable {
    public var id: String
    public var day: String
    public var done: Bool
    public init(id: String, day: String, done: Bool) {
        self.id = id; self.day = day; self.done = done
    }
}

/// What one widget entry draws.
public struct RoutinesWidgetState: Equatable, Sendable {
    public struct Row: Equatable, Sendable {
        public var check: RoutinesSnapshot.Check
        public var done: Bool
        public init(check: RoutinesSnapshot.Check, done: Bool) {
            self.check = check; self.done = done
        }
    }

    /// Nil on an open day: nothing planned, any routine is welcome.
    public var session: RoutinesSnapshot.Session?
    public var sessionDone: Bool
    public var rows: [Row]
    /// The day the rows' marks are for, which a tap in the widget records.
    public var day: String

    public init(session: RoutinesSnapshot.Session?, sessionDone: Bool, rows: [Row], day: String) {
        self.session = session; self.sessionDone = sessionDone; self.rows = rows; self.day = day
    }
}

public enum RoutinesWidget {
    public static let appGroup = "group.com.nicholai.forge"
    public static let kind = "ForgeRoutines"
    static let snapshotFile = "routines-widget.json"
    static let pendingFile = "routines-widget-pending.json"

    /// What to draw at `date`: the snapshot's session for that weekday, with its marks only if the snapshot is from that
    /// same day, and the widget's own taps laid over them. Nil when the app hasn't written anything yet.
    public static func state(_ snapshot: RoutinesSnapshot?, pending: [PendingMark], at date: Date,
                             calendar: Calendar = .current) -> RoutinesWidgetState? {
        guard let snapshot else { return nil }
        let day = dayString(date, calendar: calendar)
        var done = snapshot.day == day ? snapshot.done : []
        for mark in pending where mark.day == day {
            if mark.done { done.insert(mark.id) } else { done.remove(mark.id) }
        }
        let session = snapshot.sessions[weekday(of: date, calendar: calendar)]
        // The day's session has its own line, and a check that shows only when done stays out until it is.
        let checks = snapshot.checks.filter { $0.id != session?.id && ($0.showsOnlyWhenDone != true || done.contains($0.id)) }
        return RoutinesWidgetState(session: session, sessionDone: session.map { !done.isDisjoint(with: [$0.id] + ($0.alternatives ?? [])) } ?? false,
                                   rows: checks.map { .init(check: $0, done: done.contains($0.id)) }, day: day)
    }

    /// When the widget redraws on its own: now, and at the next midnight, when the session changes and marks clear.
    public static func entryDates(from now: Date, calendar: Calendar = .current) -> [Date] {
        let midnight = calendar.startOfDay(for: now).addingTimeInterval(36 * 3600)
        return [now, calendar.startOfDay(for: midnight)]
    }

    /// The weekday of `date`, 1 (Monday) to 7 (Sunday), the numbering `Routine.days` uses.
    public static func weekday(of date: Date, calendar: Calendar = .current) -> Int {
        (calendar.component(.weekday, from: date) + 5) % 7 + 1
    }

    /// yyyy-MM-dd in the calendar's time zone, the way Forge names a day.
    public static func dayString(_ date: Date, calendar: Calendar = .current) -> String {
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    /// The marks still waiting once `applied` are saved: any tapped again since (a different wanted state) stay.
    public static func remaining(_ pending: [PendingMark], after applied: [PendingMark]) -> [PendingMark] {
        let saved = Set(applied)
        return pending.filter { !saved.contains($0) }
    }

    /// `pending` with `mark` in place of any earlier mark for the same routine and day.
    public static func adding(_ mark: PendingMark, to pending: [PendingMark]) -> [PendingMark] {
        pending.filter { !($0.id == mark.id && $0.day == mark.day) } + [mark]
    }
}

/// Reads and writes the widget's two files in the app group (or any folder, for tests).
public struct RoutinesWidgetStore: Sendable {
    public let folder: URL

    public init(folder: URL) { self.folder = folder }

    /// The app group's folder; nil where the app group isn't set up (a test run, the Mac).
    public static var shared: RoutinesWidgetStore? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: RoutinesWidget.appGroup).map(RoutinesWidgetStore.init)
    }

    public func snapshot() -> RoutinesSnapshot? { read(RoutinesWidget.snapshotFile) }
    public func pending() -> [PendingMark] { read(RoutinesWidget.pendingFile) ?? [] }

    /// Writes the snapshot; returns false when it was already that, so the caller can skip asking for a redraw.
    @discardableResult
    public func write(_ snapshot: RoutinesSnapshot) throws -> Bool {
        guard snapshot != self.snapshot() else { return false }
        try save(snapshot, RoutinesWidget.snapshotFile)
        return true
    }

    public func setPending(_ marks: [PendingMark]) throws { try save(marks, RoutinesWidget.pendingFile) }

    private func read<T: Decodable>(_ name: String) -> T? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)) else { return nil }   // none yet
        return try? JSONDecoder().decode(T.self, from: data)   // unreadable reads as none: the next write replaces it
    }

    private func save(_ value: some Encodable, _ name: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: folder.appendingPathComponent(name), options: .atomic)
    }
}
