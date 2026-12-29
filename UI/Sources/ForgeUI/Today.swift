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
        let sessions = oneEntryPerCardioSlot((planned + swapped + bodyweight).filter { r in doneIDs.contains(r.id) || !isSlotFilled(r, by: doneIDs) }, doneIDs: doneIDs)
        let items = sessions.map { TodayItem(source: .routine($0), kind: EntryKind(kind(of: $0)), isDone: doneIDs.contains($0.id), label: dayLabel($0, doneIDs: doneIDs)) }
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

    /// A bodyweight list is done for the day once each of its exercises has its sets logged that day (see `dailySets`).
    func isBodyweightDone(_ routine: Routine, on date: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard !routine.exercises.isEmpty, let log = Forge.bodyweightDay(routineID: routine.id, in: workouts, on: date, calendar: calendar) else { return false }
        return routine.exercises.allSatisfy { block in
            (log.exercises.first { $0.exerciseID == block.exerciseID }?.sets.count ?? 0) >= block.dailySets
        }
    }

    // MARK: one entry per cardio

    /// The cardio routines that are versions of one thing (an indoor and an outdoor run, linked as alternatives), in the
    /// Library's order; the routine alone when it has none. They show as one entry, and the choice of where is made on
    /// opening it.
    func cardioGroup(_ routine: Routine) -> [Routine] {
        // Only versions of the same thing: another cardio in the slot (cycling beside running) stays its own entry.
        let ids = routine.slot(in: routines), base = Self.sharedTitle([routine.title])
        let group = routines(.cardio).filter { ids.contains($0.id) && $0.place != nil && Self.sharedTitle([$0.title]) == base }
        return group.count > 1 && routine.place != nil ? group : [routine]
    }

    /// The version of this cardio done indoors or outdoors; the routine itself when it has no such version.
    func cardioMember(of routine: Routine, place: CardioPlace) -> Routine {
        cardioGroup(routine).first { $0.place == place } ?? routine
    }

    /// `list` with each group of cardio versions shown once: the one done today, else the first.
    func oneEntryPerCardio(_ list: [Routine], doneIDs: Set<String> = []) -> [Routine] {
        var seen = Set<String>()
        return list.compactMap { routine in
            guard kind(of: routine) == .cardio else { return routine }
            let group = cardioGroup(routine)
            guard group.count > 1 else { return routine }
            guard seen.isDisjoint(with: group.map(\.id)) else { return nil }
            seen.formUnion(group.map(\.id))
            return group.first { doneIDs.contains($0.id) && list.contains($0) } ?? routine
        }
    }

    // MARK: one Cardio entry for the day

    /// The different cardio one of which fills the day (running, cycling, a stair machine, linked as alternatives), in
    /// the Library's order, versions of one thing counted once; the routine alone when it is linked to no other.
    func cardioChoices(_ routine: Routine) -> [Routine] {
        let ids = routine.slot(in: routines)
        let choices = oneEntryPerCardio(routines(.cardio).filter { ids.contains($0.id) })
        return choices.count > 1 ? choices : [routine]
    }

    /// `list` with linked cardio shown once: the one done today, else the first. Which one is chosen on opening it.
    func oneEntryPerCardioSlot(_ list: [Routine], doneIDs: Set<String> = []) -> [Routine] {
        var seen = Set<String>()
        return oneEntryPerCardio(list, doneIDs: doneIDs).compactMap { routine in
            guard kind(of: routine) == .cardio else { return routine }
            let ids = routine.slot(in: routines)
            guard seen.isDisjoint(with: ids) else { return nil }
            seen.formUnion(ids)
            return list.first { ids.contains($0.id) && doneIDs.contains($0.id) && kind(of: $0) == .cardio } ?? routine
        }
    }

    /// Of linked cardio, the one done most recently, by a session or by a tick; nil when none ever was. It is the one
    /// already chosen when the entry is opened.
    func lastCardio(among choices: [Routine]) -> Routine? {
        let lastDay = choices.map { choice -> String? in
            let ids = Set(cardioGroup(choice).map(\.id))
            let sessions = workouts.filter { $0.endedAt != nil && $0.routineID.map(ids.contains) == true }.map { Forge.dayString(Format.date($0.startedAt)) }
            return (sessions + guideDays.filter { ids.contains($0.guideID) }.map(\.date)).max()
        }
        guard let latest = lastDay.compactMap(\.self).max() else { return nil }
        return zip(choices, lastDay).first { $0.1 == latest }?.0
    }

    /// True while the day's cardio is still a choice: several are linked and none is done.
    func isCardioChoice(_ routine: Routine, doneIDs: Set<String>) -> Bool {
        kind(of: routine) == .cardio && cardioChoices(routine).count > 1 && routine.slot(in: routines).isDisjoint(with: doneIDs)
    }

    /// How a routine reads in a day's list: "Cardio" while which cardio is still open, then the one done ("Cardio: Cycling").
    func dayLabel(_ routine: Routine, doneIDs: Set<String>) -> String {
        isCardioChoice(routine, doneIDs: doneIDs) ? EntryKind.cardio.title : entryName(routine)
    }

    /// "Running, Cycling or Stair Stepper · ~30 min" while the choice is open; "~30 min" for one cardio.
    func cardioSummary(_ routine: Routine, doneIDs: Set<String>) -> String {
        let time = "~\(Routine.cardioMinutes) min"
        guard isCardioChoice(routine, doneIDs: doneIDs) else { return time }
        let names = cardioChoices(routine).map(cardioTitle)
        return "\(names.dropLast().joined(separator: ", ")) or \(names.last ?? "") · \(time)"
    }

    /// The name a group of versions shares: "Running" for "Running (Indoor)" and "Running (Outdoor)". The first title
    /// when they share nothing.
    nonisolated static func sharedTitle(_ titles: [String]) -> String {
        let bases = titles.map { title -> String in
            guard title.hasSuffix(")"), let open = title.lastIndex(of: "(") else { return title }
            return title[..<open].trimmingCharacters(in: .whitespaces)
        }
        guard let first = bases.first, !first.isEmpty, bases.allSatisfy({ $0 == first }) else { return titles.first ?? "" }
        return first
    }

    /// The title a cardio routine is listed under: the shared one when it has versions.
    func cardioTitle(_ routine: Routine) -> String {
        let group = cardioGroup(routine)
        return group.count > 1 ? Self.sharedTitle(group.map(\.title)) : routine.title
    }

    /// The mobility routines due today, offered at the start of an open workout (and so left off the list at its foot).
    func startGuides(now: Date = Date(), calendar: Calendar = .current) -> [Guide] {
        today(now: now, calendar: calendar).items.compactMap { item in
            guard item.kind == .mobility, case let .guide(guide) = item.source else { return nil }
            return guide
        }
    }

    /// What an open workout offers beside its own exercises: the day's items that aren't strength sessions (a
    /// bodyweight list is there to open, since it is done by logging sets, not by a tick), and every cardio routine
    /// (a run can follow any workout), less any whose slot is already filled.
    func alsoToday(now: Date = Date(), calendar: Calendar = .current) -> [TodayItem] {
        let today = today(now: now, calendar: calendar)
        var items = today.items.filter { $0.kind != .strength }
        let listed = Set(items.flatMap { item -> [String] in
            guard case let .routine(r) = item.source, item.kind == .cardio else { return [item.id] }
            return Array(r.slot(in: routines)) + cardioGroup(r).map(\.id)
        })
        items += oneEntryPerCardioSlot(routines(.cardio).filter { !listed.contains($0.id) && !isSlotFilled($0, by: today.doneIDs) }, doneIDs: today.doneIDs)
            .map { TodayItem(source: .routine($0), kind: .cardio, isDone: today.doneIDs.contains($0.id), label: dayLabel($0, doneIDs: today.doneIDs)) }
        return Self.inDayOrder(items)
    }

    /// "Strength: Lower A": a routine, guide or workout named under its kind, as it reads everywhere it is listed.
    /// The one bodyweight list is just "Bodyweight"; with several, each keeps its name so they can be told apart.
    public func entryName(_ routine: Routine) -> String {
        let kind = EntryKind(kind(of: routine))
        if kind == .bodyweight, routines(.bodyweight).count == 1 { return kind.title }
        return kind.named(kind == .cardio ? cardioTitle(routine) : routine.title)
    }
    public func entryName(_ guide: Guide) -> String { EntryKind(guide.shownKind).named(guide.title) }
    public func entryName(_ workout: Workout) -> String { EntryKind(kind(of: workout)).named(workout.title) }

    /// The entry name of what a done mark is for (a guide or a cardio routine); nil once that has been deleted.
    public func entryName(ofMarked id: String) -> String? {
        guides.first { $0.id == id }.map(entryName) ?? routines.first { $0.id == id }.map(entryName)
    }
}

extension ExerciseBlock {
    /// How many sets of this exercise a bodyweight list asks for in a day: three, unless the list plans more.
    public static let defaultDailySets = 3
    public var dailySets: Int { max(Self.defaultDailySets, sets.count) }
}

extension Routine {
    /// Minutes a cardio session is taken to last, for the day's estimate.
    static let cardioMinutes = 30

    /// "4 moves · 3 sets each · ~12 min" for a bodyweight list (about a minute a set).
    var dailySummary: String {
        let sets = exercises.reduce(0) { $0 + $1.dailySets }
        let each = Set(exercises.map(\.dailySets)).count == 1 ? exercises.first.map { "\($0.dailySets) sets each" } : "\(sets) sets"
        return ["\(exercises.count) \(exercises.count == 1 ? "move" : "moves")", each, "~\(max(1, sets)) min"].compactMap(\.self).joined(separator: " · ")
    }
}
