import Foundation
import Testing
@testable import ForgeCore

private let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}()

/// Wednesday 2026-12-09, midday UTC.
private let wednesday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 12))!

@Suite struct GuideLogTests {
    private func forge() throws -> Forge {
        let f = try Forge.inMemory()
        try f.perform([.putGuide(Guide(id: "g", title: "Mobility", position: 0)), .putGuide(Guide(id: "h", title: "Stretch", position: 1))], author: .me)
        return f
    }

    @Test func markingTwiceIsOnceAndUnmarkingRemovesIt() throws {
        let f = try forge()
        #expect(try f.setGuideDone(guideID: "g", date: "2026-12-09", done: true, author: .me) != nil)
        #expect(try f.setGuideDone(guideID: "g", date: "2026-12-09", done: true, author: .me) == nil)
        #expect(try f.guideDays().map(\.date) == ["2026-12-09"])
        #expect(try f.setGuideDone(guideID: "g", date: "2026-12-09", done: false, author: .me) != nil)
        #expect(try f.setGuideDone(guideID: "g", date: "2026-12-09", done: false, author: .me) == nil)
        #expect(try f.guideDays().isEmpty)
    }

    @Test func undoPutsTheMarkBack() throws {
        let f = try forge()
        try f.setGuideDone(guideID: "g", date: "2026-12-09", done: true, author: .me)
        try f.setGuideDone(guideID: "g", date: "2026-12-09", done: false, author: .claude)
        _ = try f.undo(author: .claude)
        #expect(try f.guideDays().map(\.guideID) == ["g"])
    }

    @Test func badInputIsRefused() throws {
        let f = try forge()
        #expect(throws: ForgeError.notFound("guide or cardio routine nope")) { try f.setGuideDone(guideID: "nope", date: "2026-12-09", done: true, author: .me) }
        #expect(throws: ForgeError.invalid("date must be a day like 2026-12-07")) { try f.setGuideDone(guideID: "g", date: "12/9", done: true, author: .me) }
    }

    @Test func aCardioRoutineIsMarkedDoneWithOnlyACompletionTime() throws {
        let f = try Forge.inMemory(clock: { 1_800_000_000_000 })
        try f.perform([.putRoutine(Routine(id: "run", title: "Treadmill", kind: .cardio, place: .indoor))], author: .me)
        #expect(try f.setGuideDone(guideID: "run", date: "2026-12-09", done: true, author: .me) != nil)
        #expect(try f.guideDays() == [GuideDone(guideID: "run", date: "2026-12-09", loggedAt: 1_800_000_000_000)])
        #expect(try f.workouts().isEmpty)   // nothing with a start or a length is invented
        #expect(try f.setGuideDone(guideID: "run", date: "2026-12-09", done: false, author: .me) != nil)
        #expect(try f.guideDays().isEmpty)
    }

    @Test func aStrengthRoutineCannotBeMarkedDone() throws {
        let f = try forge()
        try f.perform([.putRoutine(Routine(id: "push", title: "Push", kind: .strength))], author: .me)
        #expect(throws: ForgeError.invalid("Push is logged by its sets: only a guide or a cardio routine can be marked done")) {
            try f.setGuideDone(guideID: "push", date: "2026-12-09", done: true, author: .me)
        }
    }

    @Test func statsCountThisWeekTheLast28DaysAndTheLatestDay() throws {
        let f = try forge()
        for d in ["2026-11-10", "2026-11-12", "2026-11-30", "2026-12-07", "2026-12-09", "2026-12-12"] {   // 12-12 is after "now"
            try f.setGuideDone(guideID: "g", date: d, done: true, author: .me)
        }
        let stats = try f.guideStats(now: wednesday, calendar: calendar)
        #expect(stats.map(\.title) == ["Mobility", "Stretch"])
        #expect(stats[0].thisWeek == 2 && stats[0].last4Weeks == 4 && stats[0].lastDone == "2026-12-09" && stats[0].doneToday)
        #expect(stats[1].thisWeek == 0 && stats[1].lastDone == nil && !stats[1].doneToday)
    }

    @Test func exportCarriesGuideDays() throws {
        let f = try forge()
        try f.setGuideDone(guideID: "g", date: "2026-12-09", done: true, author: .me)
        let export = try JSONDecoder().decode(ForgeExport.self, from: try f.exportAll())
        #expect(export.guideDays.map(\.date) == ["2026-12-09"])
    }

    @Test func dayStringUsesTheCalendarsTimeZone() {
        var tokyo = calendar
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let lateEvening = calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 20))!   // 05:00 the next day in Tokyo
        #expect(Forge.dayString(lateEvening, calendar: calendar) == "2026-12-09")
        #expect(Forge.dayString(lateEvening, calendar: tokyo) == "2026-12-10")
    }
}
