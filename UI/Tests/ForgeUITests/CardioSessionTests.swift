import ForgeCore
import Foundation
import Testing
@testable import ForgeUI

@MainActor
private final class FakeFeed: LocationFeed {
    var send: (@MainActor (TrackPoint) -> Void)?
    var stopped = false
    func start(_ onPoint: @escaping @MainActor (TrackPoint) -> Void) { send = onPoint }
    func stop() { stopped = true }
}

@MainActor @Suite struct CardioSessionTests {
    private let routine = Routine(title: "Running (Outdoor)", exercises: [ExerciseBlock(exerciseID: "run")], kind: .cardio, place: .outdoor)

    @Test func anOutdoorSessionSavesTimeAndDistanceUnderItsRoutine() {
        let feed = FakeFeed()
        let start = Date(timeIntervalSince1970: 1_000_000)
        let s = CardioSession(routine: routine, place: .outdoor, feed: feed, now: start)
        feed.send?(TrackPoint(latitude: 0, longitude: 0, at: 1_000_000_000))
        feed.send?(TrackPoint(latitude: 300 / 111_195, longitude: 0, at: 1_000_100_000))
        s.pause(now: start.addingTimeInterval(100))
        s.resume(now: start.addingTimeInterval(160))
        let w = s.end(now: start.addingTimeInterval(400))
        #expect(feed.stopped)
        #expect(w.title == "Running (Outdoor)" && w.routineID == routine.id && w.kind == .cardio && w.place == .outdoor)
        #expect(w.exercises.map(\.exerciseID) == ["run"])
        #expect(w.exercises[0].sets[0].durationSeconds == 340)
        #expect(abs((w.exercises[0].sets[0].distanceMeters ?? 0) - 300) < 1)
        #expect(w.exercises[0].sets[0].completed)
        #expect(WorkoutMath.seconds(w) == 340)
    }

    @Test func anIndoorSessionUsesNoGPSAndSavesTimeOnly() {
        let feed = FakeFeed()
        let start = Date(timeIntervalSince1970: 1_000_000)
        let s = CardioSession(routine: routine, place: .indoor, feed: feed, now: start)
        #expect(feed.send == nil)
        let w = s.end(now: start.addingTimeInterval(600))
        #expect(w.place == .indoor && w.exercises[0].sets[0].durationSeconds == 600 && w.exercises[0].sets[0].distanceMeters == nil && w.route == nil)
    }

    @Test func historyShowsARunsDistanceNotAWeightTotal() {
        let feed = FakeFeed()
        let start = Date(timeIntervalSince1970: 1_000_000)
        let s = CardioSession(routine: routine, place: .outdoor, feed: feed, now: start)
        feed.send?(TrackPoint(latitude: 0, longitude: 0, at: 1_000_000_000))
        feed.send?(TrackPoint(latitude: 1609.344 / 111_195, longitude: 0, at: 1_000_400_000))
        #expect(WorkoutMath.load(s.end(now: start.addingTimeInterval(400)), unit: .lb) == "1 mi")
        let indoor = CardioSession(routine: routine, place: .indoor, feed: FakeFeed(), now: start)
        #expect(WorkoutMath.load(indoor.end(now: start.addingTimeInterval(600)), unit: .kg) == nil)
    }

    @Test func todaysRoutineComesFirstOnlyOnItsDay() {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        let monday = c.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 9))!
        let sunday = c.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 9))!
        #expect(AppModel.weekday(of: monday, calendar: c) == 1 && AppModel.weekday(of: sunday, calendar: c) == 7)
        let chest = Routine(title: "Chest", position: 0, days: [2]), legs = Routine(title: "Legs", position: 1, days: [1, 4]), back = Routine(title: "Back", position: 2, days: [3])
        #expect(AppModel.suggestedFirst([chest, legs, back], on: monday, calendar: c).map(\.title) == ["Legs", "Chest", "Back"])
        #expect(AppModel.suggestedFirst([chest, legs, back], on: sunday, calendar: c).map(\.title) == ["Chest", "Legs", "Back"])
    }

    @Test func onceStrengthIsDoneTodayTheSuggestionBecomesDone() {
        let legs = Routine(id: "legs", title: "Legs", days: [1]), back = Routine(id: "back", title: "Back", days: [3])
        #expect(AppModel.dayMark(legs, weekday: 1, doneRoutineIDs: [], strengthDone: false) == .suggested)
        #expect(AppModel.dayMark(back, weekday: 1, doneRoutineIDs: [], strengthDone: false) == nil)
        // Legs done: it reads Done.
        #expect(AppModel.dayMark(legs, weekday: 1, doneRoutineIDs: ["legs"], strengthDone: true) == .done)
        // Back done on a Legs day: Back reads Done, and Legs is no longer suggested.
        #expect(AppModel.dayMark(back, weekday: 1, doneRoutineIDs: ["back"], strengthDone: true) == .done)
        #expect(AppModel.dayMark(legs, weekday: 1, doneRoutineIDs: ["back"], strengthDone: true) == nil)
    }
}
