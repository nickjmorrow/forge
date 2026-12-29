import ForgeCore
import ForgeWidgetData
import Foundation

/// What the Routines home-screen widget is fed: the same Today the Workout tab opens with, for every day of the week.
public extension AppModel {
    /// Each weekday's session, the routines to check off, and what is done today.
    func routinesWidgetSnapshot(now: Date = Date(), calendar: Calendar = .current) -> RoutinesSnapshot {
        var sessions: [Int: RoutinesSnapshot.Session] = [:]
        let doneToday = today(now: now, calendar: calendar).doneIDs, thisWeekday = Self.weekday(of: now, calendar: calendar)
        for weekday in 1...7 {
            guard let r = Self.todaysRoutines(strength: routines(.strength), cardio: routines(.cardio), weekday: weekday).first else { continue }
            let alternatives = r.slot(in: routines).subtracting([r.id]).sorted()
            // Today's cardio reads as the one done once one is ("Cardio: Cycling"); every other day it is still a choice.
            let done = weekday == thisWeekday ? routines.first { $0.id != r.id && alternatives.contains($0.id) && doneToday.contains($0.id) } : nil
            let title = dayLabel(done ?? r, doneIDs: weekday == thisWeekday ? doneToday : [])
            sessions[weekday] = .init(id: r.id, title: title, detail: sessionDetail(done ?? r), alternatives: alternatives.isEmpty ? nil : alternatives)
        }
        let day = RoutinesWidget.dayString(now, calendar: calendar)
        let checksDone = guideDays.filter { $0.date == day }.map(\.guideID)
        let checks = listedGuides.map { RoutinesSnapshot.Check(id: $0.id, title: entryName($0), icon: $0.shownIcon) }
            + routines(.cardio).map { RoutinesSnapshot.Check(id: $0.id, title: entryName($0), icon: $0.shownIcon, showsOnlyWhenDone: true) }
        return RoutinesSnapshot(sessions: sessions, checks: checks, day: day, done: today(now: now, calendar: calendar).doneIDs.union(checksDone))
    }

    /// Saves check-offs tapped in the widget, each for the day it was tapped. Returns the marks dealt with, including
    /// any for a routine deleted since, so they can be cleared.
    func applyWidgetMarks(_ marks: [PendingMark]) async -> [PendingMark] {
        guard !marks.isEmpty else { return [] }
        let known = Set(guides.map(\.id)).union(routines(.cardio).map(\.id))
        await act {
            for mark in marks where known.contains(mark.id) {
                try forge.setGuideDone(guideID: mark.id, date: mark.day, done: mark.done, author: .me)
            }
        }
        return marks
    }

    /// Starts the routine a widget tap named, as tapping it in Today does. A workout already under way is left alone.
    func startRoutine(id: String) {
        guard session == nil, cardio == nil, let r = routines.first(where: { $0.id == id }) else { return }
        if kind(of: r) == .cardio { startCardio(r) } else { startWorkout(routine: r) }
    }

    private func sessionDetail(_ r: Routine) -> String {
        if kind(of: r) == .cardio { return r.place == .indoor ? "Indoors" : r.place == .outdoor ? "Outdoors" : "Session" }
        return r.exercises.count == 1 ? "1 exercise" : "\(r.exercises.count) exercises"
    }
}
