import ForgeCore
import Foundation
import Testing
@testable import ForgeUI

@Suite struct MonthActivityTests {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    private func ms(_ day: Int, _ hour: Int = 12) -> Int64 {
        Int64(calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour))!.timeIntervalSince1970 * 1000)
    }

    @Test func countsSessionsForStartedKindsAndDaysForTheRest() {
        let workouts = [
            Workout(title: "Legs", startedAt: ms(2, 8), kind: .strength),
            Workout(title: "Back", startedAt: ms(2, 18), kind: .strength),
            Workout(title: "Run", startedAt: ms(3), kind: .cardio),
            Workout(title: "Bodyweight", startedAt: ms(3, 0), kind: .bodyweight),
            Workout(title: "Old", startedAt: ms(1) - 86_400_000, kind: .strength),   // February
        ]
        let mobility = Guide(title: "Mobility", position: 0), stretch = Guide(title: "Evening stretches", position: 1), other = Guide(title: "Breathing", position: 2)
        let done = [GuideDone(guideID: mobility.id, date: "2026-03-02"), GuideDone(guideID: mobility.id, date: "2026-03-04"),
                    GuideDone(guideID: stretch.id, date: "2026-03-04"), GuideDone(guideID: other.id, date: "2026-03-05")]
        let activity = MonthActivity(workouts: workouts, kind: { $0.kind ?? .strength }, guideDays: done, guides: [mobility, stretch, other], calendar: calendar)
        let counts = activity.counts(inMonthOf: Date(timeIntervalSince1970: Double(ms(10)) / 1000), calendar: calendar)
        #expect(counts.map(\.0) == [.strength, .cardio, .bodyweight, .mobility, .flexibility])
        #expect(counts.map(\.1) == [2, 1, 1, 2, 1])
        let day2 = calendar.startOfDay(for: Date(timeIntervalSince1970: Double(ms(2)) / 1000))
        #expect(activity.days[day2] == [.strength, .mobility])
        #expect(TrainingKind.cardio.countLabel(1) == "1 session" && TrainingKind.mobility.countLabel(2) == "2 days")
    }

    @Test func aCardioRoutineTickedOffIsACardioSessionUnlessOneWasAlsoLoggedThatDay() {
        let workouts = [Workout(title: "Run", startedAt: ms(3), routineID: "run", kind: .cardio)]
        let done = [GuideDone(guideID: "run", date: "2026-03-03"), GuideDone(guideID: "run", date: "2026-03-05")]
        let activity = MonthActivity(workouts: workouts, kind: { $0.kind ?? .strength }, guideDays: done, guides: [], cardioRoutineIDs: ["run"], calendar: calendar)
        let counts = activity.counts(inMonthOf: Date(timeIntervalSince1970: Double(ms(10)) / 1000), calendar: calendar)
        #expect(counts.map(\.0) == [.cardio] && counts.map(\.1) == [2])   // the 3rd once, the 5th once
        let day5 = calendar.startOfDay(for: Date(timeIntervalSince1970: Double(ms(5)) / 1000))
        #expect(activity.days[day5] == [.cardio] && activity.markedDays.contains(day5))
    }

    @Test func aDaysMarksComeInTheOrderTheyWereTickedWithATimeOnlyWhenTickedThatDay() {
        let day = Date(timeIntervalSince1970: Double(ms(4)) / 1000)
        let late = GuideDone(guideID: "stretch", date: "2026-03-04", loggedAt: ms(4, 19)), early = GuideDone(guideID: "mobility", date: "2026-03-04", loggedAt: ms(4, 7))
        let filledInLater = GuideDone(guideID: "run", date: "2026-03-04", loggedAt: ms(6, 9)), otherDay = GuideDone(guideID: "run", date: "2026-03-05", loggedAt: ms(5, 9))
        let marks = HistoryCalendar.marks(on: day, in: [late, otherDay, filledInLater, early], calendar: calendar)
        #expect(marks == [early, late, filledInLater])
        #expect(HistoryCalendar.completionTime(of: early, calendar: calendar) == Date(timeIntervalSince1970: Double(ms(4, 7)) / 1000))
        #expect(HistoryCalendar.completionTime(of: filledInLater, calendar: calendar) == nil)
    }

    @Test func movingWithinAGroupKeepsTheOtherGroupsInPlace() {
        // Strength routines a, c, e are interleaved with cardio b and d; moving e to the top of Strength leaves b and d put.
        #expect(AppModel.merging(["e", "a", "c"], into: ["a", "b", "c", "d", "e"]) == ["e", "b", "a", "d", "c"])
    }
}

@Suite struct BodyweightStatsTests {
    @Test func aDayOfBodyweightSetsIsNotAWorkoutInTheWeeklyCharts() {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        let now = c.date(from: DateComponents(year: 2026, month: 3, day: 4, hour: 20))!
        let morning = Int64(c.date(from: DateComponents(year: 2026, month: 3, day: 4))!.timeIntervalSince1970 * 1000)
        let workouts = [Workout(title: "Legs", startedAt: morning + 3_600_000, endedAt: morning + 7_200_000, kind: .strength),
                        Workout(title: "Bodyweight", startedAt: morning, endedAt: morning + 18 * 3_600_000, kind: .bodyweight)]
        let week = DashboardStats.weekly(workouts: workouts, weeks: 1, now: now, calendar: c)[0]
        #expect(week.workouts == 1 && week.seconds == 3600)
        #expect(DashboardStats.workoutDays(workouts: workouts, weeks: 1, now: now, calendar: c).values.reduce(0, +) == 1)
    }
}
