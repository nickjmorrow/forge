import ForgeCore
import Foundation

/// The five kinds of training History tells apart: strength and cardio sessions, the day's bodyweight sets, and the
/// mobility and flexibility routines marked done.
public enum TrainingKind: String, CaseIterable, Sendable, Hashable {
    case strength, cardio, bodyweight, mobility, flexibility

    public var title: String { rawValue.capitalized }

    /// What one of it is called in a month's count: sessions for what is started, days for what is marked or logged.
    public func countLabel(_ n: Int) -> String {
        switch self {
        case .strength, .cardio: "\(n) \(n == 1 ? "session" : "sessions")"
        case .bodyweight, .mobility, .flexibility: "\(n) \(n == 1 ? "day" : "days")"
        }
    }

    init(_ kind: RoutineKind) {
        switch kind {
        case .strength: self = .strength
        case .cardio: self = .cardio
        case .bodyweight: self = .bodyweight
        }
    }

    /// A guide's kind, read from its title ("Mobility", "Evening flexibility", "Hip stretches"); nil for any other guide.
    public static func of(guide: Guide) -> TrainingKind? {
        let title = guide.title.lowercased()
        if title.contains("mobility") { return .mobility }
        if title.contains("flexib") || title.contains("stretch") { return .flexibility }
        return nil
    }
}

/// Which kinds of training happened on each day, and how many of each in a month.
public struct MonthActivity: Sendable {
    /// Each day (start of day) and the kinds done on it.
    public let days: [Date: Set<TrainingKind>]
    /// Days with any done mark, of a kind or not, so History can open a day that has only those.
    public let markedDays: Set<Date>
    private let sessions: [Date: [TrainingKind: Int]]

    /// `cardioRoutineIDs`: a done mark for one of these is a cardio session simply ticked off. It counts as a session,
    /// unless a session from the same routine was also logged that day (then that one already counts).
    public init(workouts: [Workout], kind: (Workout) -> RoutineKind, guideDays: [GuideDone], guides: [Guide],
                cardioRoutineIDs: Set<String> = [], calendar: Calendar) {
        var days: [Date: Set<TrainingKind>] = [:]
        var sessions: [Date: [TrainingKind: Int]] = [:]
        var markedDays = Set<Date>()
        var loggedRoutines: [Date: Set<String>] = [:]
        for w in workouts {
            let day = calendar.startOfDay(for: Date(timeIntervalSince1970: Double(w.startedAt) / 1000))
            let activity = TrainingKind(kind(w))
            days[day, default: []].insert(activity)
            sessions[day, default: [:]][activity, default: 0] += 1
            if let routine = w.routineID { loggedRoutines[day, default: []].insert(routine) }
        }
        let guideKinds = Dictionary(guides.compactMap { g in TrainingKind.of(guide: g).map { (g.id, $0) } }, uniquingKeysWith: { a, _ in a })
        let parse = DateFormatter()
        parse.calendar = calendar
        parse.timeZone = calendar.timeZone
        parse.locale = Locale(identifier: "en_US_POSIX")
        parse.dateFormat = "yyyy-MM-dd"
        for done in guideDays {
            guard let day = parse.date(from: done.date).map(calendar.startOfDay(for:)) else { continue }
            markedDays.insert(day)
            if cardioRoutineIDs.contains(done.guideID) {
                days[day, default: []].insert(.cardio)
                if loggedRoutines[day]?.contains(done.guideID) != true { sessions[day, default: [:]][.cardio, default: 0] += 1 }
            } else if let activity = guideKinds[done.guideID] {
                days[day, default: []].insert(activity)
            }
        }
        self.days = days
        self.markedDays = markedDays
        self.sessions = sessions
    }

    /// The month's count of each kind that happened at least once: sessions for strength and cardio, days for the rest.
    public func counts(inMonthOf month: Date, calendar: Calendar) -> [(TrainingKind, Int)] {
        guard let range = calendar.dateInterval(of: .month, for: month) else { return [] }
        var counts: [TrainingKind: Int] = [:]
        for (day, kinds) in days where range.contains(day) {
            for kind in kinds {
                switch kind {
                case .strength, .cardio: counts[kind, default: 0] += sessions[day]?[kind] ?? 0
                case .bodyweight, .mobility, .flexibility: counts[kind, default: 0] += 1
                }
            }
        }
        return TrainingKind.allCases.compactMap { a in counts[a].map { (a, $0) } }
    }
}
