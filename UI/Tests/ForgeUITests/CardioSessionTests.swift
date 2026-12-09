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

    @Test func todayOffersTheDaysStrengthElseCardio() {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        let monday = c.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 9))!
        let sunday = c.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 9))!
        #expect(AppModel.weekday(of: monday, calendar: c) == 1 && AppModel.weekday(of: sunday, calendar: c) == 7)
        let chest = Routine(title: "Chest", position: 0, days: [2]), legs = Routine(title: "Legs", position: 1, days: [1, 4])
        let run = Routine(title: "Run", position: 2, kind: .cardio), treadmill = Routine(title: "Treadmill", position: 3, kind: .cardio)
        #expect(AppModel.todaysRoutines(strength: [chest, legs], cardio: [run, treadmill], weekday: 1).map(\.title) == ["Legs"])
        // A day with no strength routine (Friday, the weekend) offers cardio: every cardio routine, or the ones set for the day.
        #expect(AppModel.todaysRoutines(strength: [chest, legs], cardio: [run, treadmill], weekday: 5).map(\.title) == ["Run", "Treadmill"])
        let sundayRun = Routine(title: "Long Run", position: 4, kind: .cardio, days: [7])
        #expect(AppModel.todaysRoutines(strength: [chest, legs], cardio: [run, sundayRun], weekday: 7).map(\.title) == ["Long Run"])
        // With no days set anywhere there is no plan to offer.
        #expect(AppModel.todaysRoutines(strength: [Routine(title: "Full Body")], cardio: [run], weekday: 1).isEmpty)
    }
}
