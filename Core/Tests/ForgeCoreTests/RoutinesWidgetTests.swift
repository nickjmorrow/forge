import ForgeWidgetData
import Foundation
import Testing

@Suite struct RoutinesWidgetTests {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }

    private func date(_ text: String) -> Date {
        let f = ISO8601DateFormatter()
        f.timeZone = calendar.timeZone
        f.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime]
        return f.date(from: text)!
    }

    private let upper = RoutinesSnapshot.Session(id: "upper", title: "Upper A", detail: "6 exercises")
    private let lower = RoutinesSnapshot.Session(id: "lower", title: "Lower B", detail: "5 exercises")
    private let stretch = RoutinesSnapshot.Check(id: "stretch", title: "Stretch", icon: "figure.flexibility")
    private let walk = RoutinesSnapshot.Check(id: "walk", title: "Evening walk", icon: "figure.walk")

    /// Monday upper, Wednesday lower; written on Monday 2030-01-07 with the stretch already done.
    private var snapshot: RoutinesSnapshot {
        RoutinesSnapshot(sessions: [1: upper, 3: lower], checks: [stretch, walk], day: "2030-01-07", done: ["stretch"])
    }

    @Test func aSessionIsDoneWhenAnAlternativeOfItIs() throws {
        let run = RoutinesSnapshot.Session(id: "outdoor", title: "Cardio: Easy Run", detail: "Outdoors", alternatives: ["treadmill"])
        let written = RoutinesSnapshot(sessions: [1: run], checks: [], day: "2030-01-07", done: ["treadmill"])
        #expect(try #require(RoutinesWidget.state(written, pending: [], at: date("2030-01-07T09:00:00"), calendar: calendar)).sessionDone)
        let none = RoutinesSnapshot(sessions: [1: run], checks: [], day: "2030-01-07", done: [])
        #expect(try !#require(RoutinesWidget.state(none, pending: [], at: date("2030-01-07T09:00:00"), calendar: calendar)).sessionDone)
    }

    @Test func showsTheDaysSessionAndItsMarks() throws {
        let state = try #require(RoutinesWidget.state(snapshot, pending: [], at: date("2030-01-07T09:00:00"), calendar: calendar))
        #expect(state.session == upper)
        #expect(!state.sessionDone)
        #expect(state.rows.map(\.done) == [true, false])
        #expect(state.day == "2030-01-07")
    }

    @Test func beforeTheAppHasWrittenAnythingThereIsNoState() {
        #expect(RoutinesWidget.state(nil, pending: [], at: date("2030-01-07T09:00:00"), calendar: calendar) == nil)
    }

    /// A day with nothing planned is an open day: no session, the check-offs still there, nothing about other days.
    @Test func aDayWithoutASessionIsAnOpenDay() throws {
        let tuesday = try #require(RoutinesWidget.state(snapshot, pending: [], at: date("2030-01-08T09:00:00"), calendar: calendar))
        #expect(tuesday.session == nil)
        #expect(tuesday.rows.count == 2)
    }

    /// The snapshot may be days old (the app not opened): the weekday still picks the session, and old marks don't carry over.
    @Test func anOldSnapshotStillShowsTheRightSessionWithClearMarks() throws {
        let wednesday = try #require(RoutinesWidget.state(snapshot, pending: [], at: date("2030-01-09T07:00:00"), calendar: calendar))
        #expect(wednesday.session == lower)
        #expect(wednesday.rows.allSatisfy { !$0.done })
    }

    @Test func aTapInTheWidgetShowsBeforeTheAppSavesIt() throws {
        let pending = [PendingMark(id: "walk", day: "2030-01-07", done: true), PendingMark(id: "stretch", day: "2030-01-07", done: false),
                       PendingMark(id: "upper", day: "2030-01-06", done: true)]   // yesterday's: not today's business
        let state = try #require(RoutinesWidget.state(snapshot, pending: pending, at: date("2030-01-07T20:00:00"), calendar: calendar))
        #expect(state.rows.map(\.done) == [false, true])
        #expect(!state.sessionDone)
    }

    /// A cardio routine ticked off shows as a done row; before that, and the next day, it isn't listed at all. One that
    /// is the day's session keeps to its own line.
    @Test func aCheckThatShowsOnlyWhenDoneAppearsOnceTicked() throws {
        let run = RoutinesSnapshot.Check(id: "run", title: "Easy run", icon: "figure.run", showsOnlyWhenDone: true)
        var s = RoutinesSnapshot(sessions: [1: upper, 2: .init(id: "run", title: "Easy run", detail: "Cardio")], checks: [stretch, run], day: "2030-01-07", done: [])
        let monday = date("2030-01-07T09:00:00")
        #expect(try #require(RoutinesWidget.state(s, pending: [], at: monday, calendar: calendar)).rows.map(\.check.id) == ["stretch"])
        let tapped = [PendingMark(id: "run", day: "2030-01-07", done: true)]
        #expect(try #require(RoutinesWidget.state(s, pending: tapped, at: monday, calendar: calendar)).rows.map(\.done) == [false, true])
        s.done = ["run"]
        #expect(try #require(RoutinesWidget.state(s, pending: [], at: monday, calendar: calendar)).rows.map(\.check.id) == ["stretch", "run"])
        let tuesday = try #require(RoutinesWidget.state(s, pending: [PendingMark(id: "run", day: "2030-01-08", done: true)], at: date("2030-01-08T09:00:00"), calendar: calendar))
        #expect(tuesday.session?.id == "run" && tuesday.sessionDone && tuesday.rows.map(\.check.id) == ["stretch"])
    }

    @Test func aSessionFinishedTodayReadsAsDone() throws {
        var s = snapshot
        s.done.insert("upper")
        #expect(try #require(RoutinesWidget.state(s, pending: [], at: date("2030-01-07T18:00:00"), calendar: calendar)).sessionDone)
    }

    /// The timeline redraws at the next midnight, including across a daylight-saving change.
    @Test func theTimelineTurnsOverAtMidnight() {
        let now = date("2030-01-07T15:30:00")
        #expect(RoutinesWidget.entryDates(from: now, calendar: calendar) == [now, date("2030-01-08T00:00:00")])
        let beforeSpringForward = date("2030-03-09T23:00:00")
        #expect(RoutinesWidget.entryDates(from: beforeSpringForward, calendar: calendar)[1] == date("2030-03-10T00:00:00"))
        let lateEvening = date("2030-11-02T23:59:00")   // the night before clocks go back
        #expect(RoutinesWidget.entryDates(from: lateEvening, calendar: calendar)[1] == date("2030-11-03T00:00:00"))
    }

    @Test func weekdaysCountFromMonday() {
        #expect(RoutinesWidget.weekday(of: date("2030-01-07T12:00:00"), calendar: calendar) == 1)   // a Monday
        #expect(RoutinesWidget.weekday(of: date("2030-01-13T12:00:00"), calendar: calendar) == 7)   // a Sunday
    }

    @Test func aSecondTapReplacesTheFirstAndOnlySavedMarksAreCleared() {
        let first = PendingMark(id: "walk", day: "2030-01-07", done: true)
        let again = PendingMark(id: "walk", day: "2030-01-07", done: false)
        #expect(RoutinesWidget.adding(again, to: [first]) == [again])
        // The app saved `first` while `again` was tapped: `again` still waits.
        #expect(RoutinesWidget.remaining([again], after: [first]) == [again])
        #expect(RoutinesWidget.remaining([first], after: [first]).isEmpty)
    }

    @Test func theStoreSkipsWritingTheSameSnapshotTwice() throws {
        let store = RoutinesWidgetStore(folder: FileManager.default.temporaryDirectory.appendingPathComponent("widget-\(UUID().uuidString)"))
        #expect(store.snapshot() == nil)
        #expect(try store.write(snapshot))
        #expect(try !store.write(snapshot))
        #expect(store.snapshot() == snapshot)
        try store.setPending([PendingMark(id: "walk", day: "2030-01-07", done: true)])
        #expect(store.pending().count == 1)
    }
}
