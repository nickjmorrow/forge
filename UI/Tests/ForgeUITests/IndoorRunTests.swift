import ForgeCore
import Foundation
import Testing
@testable import ForgeUI

@MainActor @Suite struct IndoorRunTests {
    private let run = Routine(id: "in", title: "Run (Indoor)", exercises: [ExerciseBlock(exerciseID: "running")], kind: .cardio, place: .indoor)
    private let outside = Routine(id: "out", title: "Run (Outdoor)", exercises: [ExerciseBlock(exerciseID: "running")], kind: .cardio, place: .outdoor)
    private let now = Date(timeIntervalSince1970: 1_797_000_000)

    private func model() async throws -> AppModel {
        let m = AppModel(forge: try Forge.inMemory(), draftStore: nil, defaults: UserDefaults(suiteName: "forge-test-\(UUID().uuidString)")!)
        try m.forge.perform([.putExercise(Exercise(id: "running", name: "Running", tracking: .distanceDuration)),
                             .putExercise(Exercise(id: "squat", name: "Squat"))], author: .me)
        await m.saveRoutine(run)
        await m.saveRoutine(outside)
        return m
    }

    @Test func aRunSavedBeforeSectionsExistedReadsAsOneSection() {
        let old = Workout(title: "Run (Indoor)", startedAt: 1000, endedAt: 1_801_000, routineID: "in",
                          exercises: [ExerciseBlock(exerciseID: "running", sets: [SetEntry(durationSeconds: 1800, distanceMeters: 3600, completed: true)])],
                          kind: .cardio, place: .indoor)
        let sections = IndoorRun.sections(of: old)
        #expect(sections.map(\.seconds) == [1800] && sections.map(\.meters) == [3600])
        #expect(WorkoutMath.seconds(old) == 1800 && WorkoutMath.load(old, unit: .kg) == "3.6 km")
    }

    @Test func twoSectionsAreOneRunWhoseTotalsAreTheirSum() throws {
        let sections = [RunSection(seconds: 600, meters: 1600), RunSection(), RunSection(seconds: 1200, meters: 3200)]
        let saved = try #require(IndoorRun.workout(routine: run, sections: sections, now: now))
        #expect(saved.exercises.count == 1 && saved.exercises[0].sets.count == 2)            // the empty section is left out
        #expect(saved.exercises[0].sets.filter(\.completed).count == 2)
        #expect(saved.kind == .cardio && saved.place == .indoor && saved.routineID == "in")
        #expect(saved.endedAt == Int64(now.timeIntervalSince1970 * 1000) && saved.startedAt == saved.endedAt! - 1_800_000)
        #expect(WorkoutMath.seconds(saved) == 1800 && WorkoutMath.load(saved, unit: .kg) == "4.8 km")
        #expect(IndoorRun.totalSeconds(sections) == 1800 && IndoorRun.totalMeters(sections) == 4800)
        #expect(IndoorRun.pace(seconds: 1800, meters: 4800, unit: .kg) == "6'15\"")
        #expect(IndoorRun.pace(seconds: 1800, meters: nil, unit: .kg) == nil)
        #expect(IndoorRun.workout(routine: run, sections: [RunSection()], now: now) == nil)   // nothing typed, nothing saved
    }

    @Test func whatIsTypedIsReadOrSaysItCannotBe() {
        typealias Row = RunEntryView.Row
        #expect(RunEntryView.section(Row(distance: "2.5", time: "25:30"), unit: .kg).seconds == 1530)
        #expect(RunEntryView.section(Row(distance: "2.5", time: "25"), unit: .kg).meters == 2500)
        #expect(!RunEntryView.isMalformed(Row(distance: "", time: ""), unit: .kg))
        #expect(RunEntryView.isMalformed(Row(distance: "1", time: "12:75"), unit: .kg))
        #expect(RunEntryView.isMalformed(Row(distance: "abc", time: ""), unit: .kg))
    }

    @Test func openingACardioEntryStartsNothingAndOutdoorsStartsOnlyWhenChosen() async throws {
        let m = try await model()
        await m.saveRoutine(Routine(id: "legs", title: "Lower A", exercises: [ExerciseBlock(exerciseID: "squat", sets: [SetEntry(weightKg: 20, reps: 5)])]))
        m.startWorkout(routine: m.routines.first { $0.id == "legs" })
        let started = try #require(m.session).workout.startedAt
        m.startCardio(run)
        #expect(m.cardio == nil && m.runEntry?.id == "in")
        #expect(m.session?.workout.startedAt == started)                                      // the workout carries on
        #expect(await m.saveRun(routine: run, sections: [RunSection(seconds: 600, meters: 1600)], now: Date()))
        #expect(m.session != nil && m.isCardioDone(run))
        m.discardWorkout()
        m.runEntry = nil
        m.startCardio(outside)
        #expect(m.cardio == nil && m.runEntry?.id == outside.id)                               // opening it starts nothing
        m.runEntry = nil
        m.startCardioTimer(outside, place: .outdoor)
        #expect(m.cardio?.place == .outdoor)
    }

    @Test func aSectionAddedLaterTheSameDayGoesIntoTheSameRun() async throws {
        let m = try await model()
        #expect(await !m.saveRun(routine: run, sections: [RunSection()], now: now))
        #expect(await m.saveRun(routine: run, sections: [RunSection(seconds: 600, meters: 1600)], now: now))
        let first = try #require(m.runToday(of: run, now: now))
        let later = now.addingTimeInterval(1200)
        #expect(await m.saveRun(routine: run, sections: [RunSection(seconds: 600, meters: 1600), RunSection(seconds: 900, meters: 2400)], now: later))
        #expect(m.workouts.count == 1)
        let saved = try #require(m.runToday(of: run, now: later))
        #expect(saved.id == first.id && saved.startedAt == first.startedAt)
        #expect(WorkoutMath.seconds(saved) == 1500 && WorkoutMath.load(saved, unit: .kg) == "4 km")
        #expect(m.isCardioDone(run, on: later))
        #expect(m.today(now: later).items.first { $0.id == "in" }?.isDone == true)
        // The week counts the day once, however many sections the run has.
        let item = PlanItem(id: "p", title: "Cardio", daysPerWeek: 2, routineIDs: ["in"], position: 0, createdAt: 0, updatedAt: 0)
        #expect(item.progress(workouts: m.workouts, now: later).doneDays.count == 1)
    }
}
