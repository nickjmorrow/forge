import ForgeCore
import ForgeWidgetData
import Foundation
import Testing
@testable import ForgeUI

@MainActor @Suite struct RoutinesWidgetFeedTests {
    private func model() async throws -> AppModel {
        let m = AppModel(forge: try Forge.inMemory(), draftStore: nil, defaults: UserDefaults(suiteName: "widget-\(UUID().uuidString)")!)
        try m.forge.perform([.putExercise(Exercise(id: "squat", name: "Squat")), .putExercise(Exercise(id: "row", name: "Row"))], author: .me)
        let blocks = [ExerciseBlock(exerciseID: "squat", sets: [SetEntry(reps: 5)]), ExerciseBlock(exerciseID: "row", sets: [SetEntry(reps: 8)])]
        await m.saveRoutine(Routine(id: "upper", title: "Upper A", position: 0, exercises: blocks, kind: .strength, days: [1, 4]))
        await m.saveRoutine(Routine(id: "run", title: "Easy run", position: 1, kind: .cardio))
        await m.saveGuide(Guide(id: "stretch", title: "Stretch", sections: [GuideSection(steps: [GuideStep(name: "Reach")])]))
        return m
    }

    /// Each weekday gets what Today would offer: the strength routine on its days, cardio on the others.
    @Test func theSnapshotHoldsTheWeekAndTodaysMarks() async throws {
        let m = try await model()
        await m.toggleGuideDone("stretch")
        let s = m.routinesWidgetSnapshot()
        #expect(s.sessions[1] == .init(id: "upper", title: "Strength: Upper A", detail: "2 exercises"))
        #expect(s.sessions[2]?.id == "run")
        #expect(s.sessions[2]?.detail == "Session")
        #expect(s.checks.map(\.id) == ["stretch", "run"])
        #expect(s.checks.map(\.showsOnlyWhenDone) == [nil, true])   // cardio shows in the widget only once ticked
        #expect(s.done == ["stretch"])
        #expect(s.day == RoutinesWidget.dayString(Date()))
    }

    /// The widget names a day the way the database does, so a tap is saved for the day it shows.
    @Test func theWidgetAndTheDatabaseNameDaysAlike() {
        for offset in stride(from: 0.0, to: 400 * 86_400, by: 86_400 * 7 + 3_917) {
            let date = Date(timeIntervalSince1970: 1_900_000_000 + offset)
            #expect(RoutinesWidget.dayString(date) == Forge.dayString(date))
        }
    }

    @Test func withNoDaysSetEveryDayIsOpen() async throws {
        let m = AppModel(forge: try Forge.inMemory(), draftStore: nil, defaults: UserDefaults(suiteName: "widget-\(UUID().uuidString)")!)
        await m.saveRoutine(Routine(id: "upper", title: "Upper A"))
        #expect(m.routinesWidgetSnapshot().sessions.isEmpty)
    }

    @Test func checkOffsTappedInTheWidgetAreSavedForTheirDay() async throws {
        let m = try await model()
        let today = RoutinesWidget.dayString(Date())
        let marks = [PendingMark(id: "stretch", day: today, done: true), PendingMark(id: "gone", day: today, done: true)]
        let handled = await m.applyWidgetMarks(marks)
        #expect(handled == marks)                                  // the deleted routine's mark is dropped too
        #expect(m.isGuideDone("stretch"))
        #expect(m.lastError == nil)
        _ = await m.applyWidgetMarks([PendingMark(id: "stretch", day: today, done: false)])
        #expect(!m.isGuideDone("stretch"))
    }

    @Test func aCardioRoutineTickedDoneIsDoneTodayWithNoWorkoutSaved() async throws {
        let m = try await model()
        let run = try #require(m.routines.first { $0.id == "run" })
        await m.toggleCardioDone(run)
        #expect(m.isCardioDone(run) && m.workouts.isEmpty)
        #expect(m.today().doneIDs.contains("run") && m.today().routines.contains(run))   // reads as done in Today
        #expect(m.routinesWidgetSnapshot().done.contains("run"))
        #expect(m.lastError == nil)
        await m.toggleCardioDone(run)
        #expect(!m.isCardioDone(run) && m.guideDays.isEmpty)
    }

    @Test func aSessionFinishedTodayIsDoneAndATapLeavesItAlone() async throws {
        let m = try await model()
        let run = try #require(m.routines.first { $0.id == "run" })
        let now = Forge.nowMillis()
        await m.saveCardio(Workout(title: "Easy run", startedAt: now - 60_000, endedAt: now, routineID: "run", kind: .cardio))
        #expect(m.isCardioDone(run))
        await m.toggleCardioDone(run)
        #expect(m.isCardioDone(run) && m.guideDays.isEmpty && m.workouts.count == 1)   // no mark added beside the session
    }

    @Test func aCardioTickFromTheWidgetIsSavedAndAStrengthOneIsNot() async throws {
        let m = try await model()
        let today = RoutinesWidget.dayString(Date())
        _ = await m.applyWidgetMarks([PendingMark(id: "upper", day: today, done: true), PendingMark(id: "run", day: today, done: false)])
        #expect(m.guideDays.isEmpty && m.lastError == nil)
        _ = await m.applyWidgetMarks([PendingMark(id: "run", day: today, done: true)])
        #expect(m.guideDays.map(\.guideID) == ["run"])
    }

    @Test func aWidgetTapStartsTheRoutineButNeverInterruptsOne() async throws {
        let m = try await model()
        m.startRoutine(id: "upper")
        #expect(m.session?.workout.routineID == "upper")
        m.startRoutine(id: "run")
        #expect(m.cardio == nil)                                   // the workout under way stays
    }

    @Test func eachReloadHandsTheWidgetAFreshSnapshot() async throws {
        let m = try await model()
        var seen: [RoutinesSnapshot] = []
        m.afterShow = { seen.append(m.routinesWidgetSnapshot()) }
        await m.saveGuide(Guide(id: "walk", title: "Walk", sections: [GuideSection(steps: [GuideStep(name: "Go")])]))
        #expect(seen.last?.checks.map(\.id).contains("walk") == true)
    }
}
