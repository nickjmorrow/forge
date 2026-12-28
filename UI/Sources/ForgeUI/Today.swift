import ForgeCore
import Foundation

/// The day's list: what Today shows on the Workout tab, the Mac dashboard, the widget and inside an open workout.
extension AppModel {
    /// The weekday of `date`, 1 (Monday) to 7 (Sunday), the numbering `Routine.days` uses.
    nonisolated static func weekday(of date: Date, calendar: Calendar = .current) -> Int {
        (calendar.component(.weekday, from: date) + 5) % 7 + 1
    }

    /// The sessions the Today section offers on `weekday`: the strength routines usually done that day; on a day with none
    /// of them (once any strength routine has days set), cardio instead, the cardio routines set for that day or else all
    /// of them. With no days set anywhere it offers none.
    nonisolated static func todaysRoutines(strength: [Routine], cardio: [Routine], weekday: Int) -> [Routine] {
        let strengthToday = strength.filter { $0.days?.contains(weekday) == true }
        if !strengthToday.isEmpty { return strengthToday }
        guard strength.contains(where: { !($0.days ?? []).isEmpty }) else { return [] }
        let cardioToday = cardio.filter { $0.days?.contains(weekday) == true }
        return cardioToday.isEmpty ? cardio : cardioToday
    }

    /// One line of a day's list: a routine to start or log, or a guide to tick off, filed under its kind.
    struct TodayItem: Identifiable {
        enum Source { case routine(Routine), guide(Guide) }

        let source: Source
        let kind: EntryKind
        let isDone: Bool

        var id: String {
            switch source {
            case let .routine(r): r.id
            case let .guide(g): g.id
            }
        }

        var name: String {
            switch source {
            case let .routine(r): r.title
            case let .guide(g): g.title
            }
        }

        /// "Strength: Lower A", as `AppModel.entryName` gives it.
        let label: String

        var icon: String {
            switch source {
            case let .routine(r): r.shownIcon
            case let .guide(g): g.shownIcon
            }
        }
    }

    /// What the Today section shows, in the order a day runs (mobility, strength, bodyweight, cardio, flexibility, other):
    /// today's sessions and any other routine done today (so a swap reads as done, in place), the bodyweight lists due
    /// today, and the guides to tick off. A session is done when a workout from it was finished today or it was ticked; a
    /// bodyweight list once every exercise in it has a set today. A routine whose alternative was done today is left out:
    /// its slot is filled. `otherWorkoutDone` is a workout done today that belongs to no routine at all.
    struct Today {
        var items: [TodayItem]
        var doneIDs: Set<String>
        var otherWorkoutDone: Bool

        /// The sessions among the items (strength and cardio), in order.
        var routines: [Routine] {
            items.compactMap { item in
                guard item.kind == .strength || item.kind == .cardio, case let .routine(r) = item.source else { return nil }
                return r
            }
        }

        /// True once there is something for the day and all of it is done.
        var allDone: Bool { !items.isEmpty && items.allSatisfy(\.isDone) }
    }

    func today(now: Date = Date(), calendar: Calendar = .current) -> Today {
        let done = workouts.filter { $0.endedAt != nil && calendar.isDate(Format.date($0.startedAt), inSameDayAs: now) && kind(of: $0) != .bodyweight }
        let day = Forge.dayString(now, calendar: calendar)
        let weekday = Self.weekday(of: now, calendar: calendar)
        // A cardio routine ticked done counts like a session from it.
        var doneIDs = Set(done.compactMap(\.routineID)).union(guideDays.filter { $0.date == day }.map(\.guideID))
        let planned = Self.todaysRoutines(strength: routines(.strength), cardio: routines(.cardio), weekday: weekday)
        let swapped = routines.filter { doneIDs.contains($0.id) && !planned.contains($0) && kind(of: $0) != .bodyweight }
        let bodyweight = routines(.bodyweight).filter { $0.days?.contains(weekday) ?? true }
        for r in bodyweight where isBodyweightDone(r, on: now, calendar: calendar) { doneIDs.insert(r.id) }
        let sessions = (planned + swapped + bodyweight).filter { r in doneIDs.contains(r.id) || !isSlotFilled(r, by: doneIDs) }
        let items = sessions.map { TodayItem(source: .routine($0), kind: EntryKind(kind(of: $0)), isDone: doneIDs.contains($0.id), label: entryName($0)) }
            + listedGuides.map { TodayItem(source: .guide($0), kind: EntryKind($0.shownKind), isDone: doneIDs.contains($0.id), label: entryName($0)) }
        return Today(items: Self.inDayOrder(items), doneIDs: doneIDs,
                     otherWorkoutDone: done.contains { w in !routines.contains { $0.id == w.routineID } })
    }

    /// Items by kind, in the order a day runs; within a kind they keep the order given.
    nonisolated static func inDayOrder(_ items: [TodayItem]) -> [TodayItem] {
        items.enumerated().sorted { a, b in a.element.kind != b.element.kind ? a.element.kind < b.element.kind : a.offset < b.offset }.map(\.element)
    }

    /// True when another routine in this one's slot (an alternative, see `Routine.slot`) is among `doneIDs`.
    func isSlotFilled(_ routine: Routine, by doneIDs: Set<String>) -> Bool {
        guard routine.alternatives != nil || routines.contains(where: { $0.alternatives?.contains(routine.id) == true }) else { return false }
        return !routine.slot(in: routines).subtracting([routine.id]).isDisjoint(with: doneIDs)
    }

    /// A bodyweight list is done for the day once each of its exercises has a set logged that day.
    func isBodyweightDone(_ routine: Routine, on date: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard !routine.exercises.isEmpty, let log = Forge.bodyweightDay(routineID: routine.id, in: workouts, on: date, calendar: calendar) else { return false }
        let logged = Set(log.exercises.map(\.exerciseID))
        return routine.exercises.allSatisfy { logged.contains($0.exerciseID) }
    }

    /// What an open workout offers beside its own exercises: the day's items that aren't strength sessions (a
    /// bodyweight list is there to open, since it is done by logging sets, not by a tick), and every cardio routine
    /// (a run can follow any workout), less any whose slot is already filled.
    func alsoToday(now: Date = Date(), calendar: Calendar = .current) -> [TodayItem] {
        let today = today(now: now, calendar: calendar)
        var items = today.items.filter { $0.kind != .strength }
        let listed = Set(items.map(\.id))
        items += routines(.cardio).filter { !listed.contains($0.id) && !isSlotFilled($0, by: today.doneIDs) }
            .map { TodayItem(source: .routine($0), kind: .cardio, isDone: today.doneIDs.contains($0.id), label: entryName($0)) }
        return Self.inDayOrder(items)
    }

    /// "Strength: Lower A": a routine, guide or workout named under its kind, as it reads everywhere it is listed.
    /// The one bodyweight list is just "Bodyweight"; with several, each keeps its name so they can be told apart.
    public func entryName(_ routine: Routine) -> String {
        let kind = EntryKind(kind(of: routine))
        if kind == .bodyweight, routines(.bodyweight).count == 1 { return kind.title }
        return kind.named(routine.title)
    }
    public func entryName(_ guide: Guide) -> String { EntryKind(guide.shownKind).named(guide.title) }
    public func entryName(_ workout: Workout) -> String { EntryKind(kind(of: workout)).named(workout.title) }

    /// The entry name of what a done mark is for (a guide or a cardio routine); nil once that has been deleted.
    public func entryName(ofMarked id: String) -> String? {
        guides.first { $0.id == id }.map(entryName) ?? routines.first { $0.id == id }.map(entryName)
    }
}
