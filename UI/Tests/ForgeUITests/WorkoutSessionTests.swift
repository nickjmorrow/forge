import ForgeCore
import Foundation
import Testing
@testable import ForgeUI

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private func lib() throws -> Forge {
    let f = try Forge.inMemory()
    try f.perform([
        .putExercise(Exercise(id: "bench", name: "Bench Press", primaryMuscle: "chest")),
        .putExercise(Exercise(id: "row", name: "Row", primaryMuscle: "lats")),
        .putExercise(Exercise(id: "fly", name: "Fly", primaryMuscle: "chest")),
    ], author: .me)
    return f
}

private func chestRoutine() -> Routine {
    Routine(id: "r1", title: "Chest", exercises: [
        ExerciseBlock(exerciseID: "bench", restSeconds: 120, sets: [
            SetEntry(type: .warmup, weightKg: 40, reps: 10), SetEntry(weightKg: 80, reps: 6), SetEntry(weightKg: 80, reps: 6)]),
        ExerciseBlock(exerciseID: "fly", restSeconds: 0, sets: [SetEntry(weightKg: 20, reps: 12)]),
    ], createdAt: 1, updatedAt: 1)
}

private func done(_ w: Double, _ r: Int) -> SetEntry { SetEntry(weightKg: w, reps: r, completed: true) }

@MainActor @Suite struct WorkoutSessionTests {
    @Test func startFromRoutinePrefillsPlannedSetsUncompleted() throws {
        let f = try lib()
        let s = try WorkoutSession.start(routine: chestRoutine(), forge: f, store: nil, now: t0)
        #expect(s.workout.title == "Chest" && s.workout.routineID == "r1")
        #expect(s.workout.startedAt == Int64(t0.timeIntervalSince1970 * 1000))
        #expect(s.workout.exercises.count == 2 && s.workout.exercises[0].sets.count == 3)
        #expect(s.workout.exercises[0].sets.allSatisfy { !$0.completed })
        #expect(s.workout.exercises[0].sets[1].weightKg == 80)
    }

    @Test func emptyStartHasNoExercises() throws {
        let s = try WorkoutSession.start(routine: nil, forge: try lib(), store: nil, now: t0)
        #expect(s.workout.exercises.isEmpty && s.workout.routineID == nil && s.workout.title.hasSuffix("Workout"))
    }

    @Test func previousSetsComeFromLastPerformance() throws {
        let f = try lib()
        try f.perform([.putWorkout(Workout(id: "old", title: "Old", startedAt: 1000, exercises: [ExerciseBlock(exerciseID: "bench", sets: [done(75, 8)])]))], author: .me)
        let s = try WorkoutSession.start(routine: chestRoutine(), forge: f, store: nil, now: t0)
        #expect(s.previous["bench"]?.first?.weightKg == 75)
        #expect(s.previous["fly"] == nil)
    }

    @Test func completingASetStartsRestWithTheBlocksRest() throws {
        let s = try WorkoutSession.start(routine: chestRoutine(), forge: try lib(), store: nil, now: t0)
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        #expect(s.workout.exercises[0].sets[1].completed)
        #expect(s.rest.remaining(at: t0) == 120)
        s.toggleComplete(exercise: 1, set: 0, now: t0)             // rest 0 -> default
        #expect(s.rest.remaining(at: t0) == 90)
    }

    @Test func uncompletingDoesNotStartTheTimer() throws {
        let s = try WorkoutSession.start(routine: chestRoutine(), forge: try lib(), store: nil, now: t0)
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        s.skipRest()
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        #expect(!s.workout.exercises[0].sets[1].completed)
        #expect(!s.rest.isRunning(at: t0))
    }

    @Test func warmupSetsStartRestToo() throws {
        let s = try WorkoutSession.start(routine: chestRoutine(), forge: try lib(), store: nil, now: t0)
        s.toggleComplete(exercise: 0, set: 0, now: t0)
        #expect(s.rest.isRunning(at: t0))
    }

    @Test func addExerciseGetsOneEmptySetAndDefaultRest() throws {
        let s = try WorkoutSession.start(routine: nil, forge: try lib(), store: nil, now: t0)
        s.addExercise("row")
        #expect(s.workout.exercises.count == 1 && s.workout.exercises[0].sets.count == 1)
        #expect(s.workout.exercises[0].restSeconds == 90)
    }

    @Test func addSetCopiesTheLastSetsValues() throws {
        let s = try WorkoutSession.start(routine: chestRoutine(), forge: try lib(), store: nil, now: t0)
        s.addSet(toExercise: 0)
        let last = s.workout.exercises[0].sets.last!
        #expect(s.workout.exercises[0].sets.count == 4 && last.weightKg == 80 && last.reps == 6 && !last.completed && last.type == .normal)
    }

    @Test func removeSetAndExerciseAndMove() throws {
        let s = try WorkoutSession.start(routine: chestRoutine(), forge: try lib(), store: nil, now: t0)
        s.removeSet(exercise: 0, set: 0)
        #expect(s.workout.exercises[0].sets.count == 2)
        s.moveExercise(from: 1, to: 0)
        #expect(s.workout.exercises.map(\.exerciseID) == ["fly", "bench"])
        s.removeExercise(at: 0)
        #expect(s.workout.exercises.map(\.exerciseID) == ["bench"])
    }

    @Test func swapKeepsPlannedValuesButClearsCompletion() throws {
        let s = try WorkoutSession.start(routine: chestRoutine(), forge: try lib(), store: nil, now: t0)
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        s.swapExercise(at: 0, with: "row")
        #expect(s.workout.exercises[0].exerciseID == "row")
        #expect(s.workout.exercises[0].sets[1].weightKg == 80 && !s.workout.exercises[0].sets[1].completed)
        #expect(s.previous["row"] == nil)
    }

    @Test func updateEditsASet() throws {
        let s = try WorkoutSession.start(routine: chestRoutine(), forge: try lib(), store: nil, now: t0)
        s.update(exercise: 0, set: 1) { $0.weightKg = 85; $0.reps = 5 }
        #expect(s.workout.exercises[0].sets[1].weightKg == 85 && s.workout.exercises[0].sets[1].reps == 5)
    }

    @Test func finishDropsIncompleteSetsAndEmptyExercisesThenSaves() throws {
        let f = try lib()
        let s = try WorkoutSession.start(routine: chestRoutine(), forge: f, store: nil, now: t0)
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        let summary = try s.finish(now: t0.addingTimeInterval(3600))
        let saved = try #require(try f.workout(id: s.workout.id))
        #expect(saved.exercises.count == 1 && saved.exercises[0].sets.count == 1 && saved.exercises[0].sets[0].completed)
        #expect(saved.endedAt == Int64(t0.addingTimeInterval(3600).timeIntervalSince1970 * 1000))
        #expect(summary.durationSeconds == 3600)
        #expect(abs(summary.volumeKg - 480) < 0.001)
        #expect(summary.setCount == 1)
        #expect(try f.changes(since: 0).last?.author == .me)
    }

    @Test func finishWithNothingCompletedSavesNothing() throws {
        let f = try lib()
        let s = try WorkoutSession.start(routine: chestRoutine(), forge: f, store: nil, now: t0)
        #expect(throws: WorkoutSessionError.nothingToSave) { try s.finish(now: t0) }
        #expect(try f.workouts().isEmpty)
    }

    @Test func finishReportsNewPersonalRecords() throws {
        let f = try lib()
        try f.perform([.putWorkout(Workout(id: "old", title: "Old", startedAt: 1000, exercises: [ExerciseBlock(exerciseID: "bench", sets: [done(80, 5)])]))], author: .me)
        let s = try WorkoutSession.start(routine: nil, forge: f, store: nil, now: t0)
        s.addExercise("bench")
        s.update(exercise: 0, set: 0) { $0.weightKg = 90; $0.reps = 5 }
        s.toggleComplete(exercise: 0, set: 0, now: t0)
        let summary = try s.finish(now: t0.addingTimeInterval(600))
        #expect(summary.newRecords == [NewRecord(exerciseName: "Bench Press", weightKg: 90, reps: 5, kind: .heaviest)])
    }

    @Test func moreRepsAtTheSameWeightIsAnEstimatedMaxRecord() throws {
        let f = try lib()
        try f.perform([.putWorkout(Workout(id: "old", title: "Old", startedAt: 1000, exercises: [ExerciseBlock(exerciseID: "bench", sets: [done(80, 5)])]))], author: .me)
        let s = try WorkoutSession.start(routine: nil, forge: f, store: nil, now: t0)
        s.addExercise("bench")
        s.update(exercise: 0, set: 0) { $0.weightKg = 80; $0.reps = 8 }
        s.toggleComplete(exercise: 0, set: 0, now: t0)
        let record = try #require(try s.finish(now: t0.addingTimeInterval(600)).newRecords.first)
        #expect(record.reps == 8 && record.weightKg == 80)
        #expect(record.kind == .estimatedMax(kg: e1RM(weightKg: 80, reps: 8)))
        #expect(RecordText.detail(record, unit: .kg) == "80 kg × 8 · best est. 1-rep max (101 kg)")
    }

    @Test func aRecordSaysWhichSetSetIt() {
        let record = NewRecord(exerciseName: "Bench Press", weightKg: Units.kg(fromPounds: 185), reps: 5, kind: .heaviest)
        #expect(RecordText.detail(record, unit: .lb) == "185 lb × 5 · heaviest yet")
    }

    @Test func firstEverWorkoutOfAnExerciseIsNotCalledARecord() throws {
        let f = try lib()
        let s = try WorkoutSession.start(routine: nil, forge: f, store: nil, now: t0)
        s.addExercise("bench")
        s.update(exercise: 0, set: 0) { $0.weightKg = 90; $0.reps = 5 }
        s.toggleComplete(exercise: 0, set: 0, now: t0)
        #expect(try s.finish(now: t0.addingTimeInterval(60)).newRecords.isEmpty)
    }

    @Test func finishingUpdatesTheRoutinesNumbersWithoutRemovingAnything() throws {
        let f = try lib()
        try f.perform([.putRoutine(chestRoutine())], author: .me)
        let s = try WorkoutSession.start(routine: chestRoutine(), forge: f, store: nil, now: t0)
        s.update(exercise: 0, set: 1) { $0.weightKg = 85 }
        s.toggleComplete(exercise: 0, set: 1, now: t0)                       // only one of three bench sets, and nothing on the fly
        let summary = try s.finish(now: t0.addingTimeInterval(60))
        let routine = try #require(try f.routine(id: "r1"))
        #expect(routine.exercises.map(\.exerciseID) == ["bench", "fly"])       // no exercise removed
        #expect(routine.exercises[0].sets.count == 3)                        // no set removed
        #expect(routine.exercises[0].sets[1].weightKg == 85)                 // the value used is now the plan
        #expect(routine.exercises[0].sets[2].weightKg == 80)                 // sets not done keep their plan
        #expect(routine.exercises[1].sets[0].weightKg == 20)                 // an exercise not done is untouched
        #expect(summary.routineUpdate?.id == "r1")
    }

    @Test func aWorkoutAsPlannedLeavesTheRoutineAlone() throws {
        let f = try lib()
        try f.perform([.putRoutine(chestRoutine())], author: .me)
        let before = try f.routine(id: "r1")
        let s = try WorkoutSession.start(routine: chestRoutine(), forge: f, store: nil, now: t0)
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        let summary = try s.finish(now: t0.addingTimeInterval(60))
        let after = try f.routine(id: "r1")
        #expect(summary.routineUpdate == nil && after == before)
    }

    @Test func extraSetsDoneAreAddedToThePlan() throws {
        let f = try lib()
        try f.perform([.putRoutine(chestRoutine())], author: .me)
        let s = try WorkoutSession.start(routine: chestRoutine(), forge: f, store: nil, now: t0)
        s.addSet(toExercise: 1)
        s.update(exercise: 1, set: 1) { $0.weightKg = 22; $0.reps = 10 }
        s.toggleComplete(exercise: 1, set: 1, now: t0)
        _ = try s.finish(now: t0.addingTimeInterval(60))
        #expect(try f.routine(id: "r1")?.exercises[1].sets.count == 2)
        #expect(try f.routine(id: "r1")?.exercises[1].sets[1].weightKg == 22)
    }

    @Test func theWorkoutAndTheRoutineUpdateUndoTogether() throws {
        let f = try lib()
        try f.perform([.putRoutine(chestRoutine())], author: .me)
        let s = try WorkoutSession.start(routine: chestRoutine(), forge: f, store: nil, now: t0)
        s.update(exercise: 0, set: 1) { $0.weightKg = 85 }
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        _ = try s.finish(now: t0.addingTimeInterval(60))
        #expect(try f.workouts().count == 1)
        try f.undo(author: .me)
        #expect(try f.workouts().isEmpty)
        #expect(try f.routine(id: "r1")?.exercises[0].sets[1].weightKg == 80)
    }

    @Test func draftSurvivesARestart() throws {
        let f = try lib()
        let url = URL(fileURLWithPath: NSTemporaryDirectory() + "draft-\(UUID().uuidString).json")
        let store = FileDraftStore(url: url)
        let s = try WorkoutSession.start(routine: chestRoutine(), forge: f, store: store, now: t0)
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        s.flushDraft()
        let restored = try #require(WorkoutSession.restore(forge: f, store: FileDraftStore(url: url)))
        #expect(restored.workout == s.workout)
        _ = try restored.finish(now: t0.addingTimeInterval(60))
        restored.flushDraft()
        #expect(WorkoutSession.restore(forge: f, store: FileDraftStore(url: url)) == nil)
    }

    @Test func discardClearsTheDraft() throws {
        let url = URL(fileURLWithPath: NSTemporaryDirectory() + "draft-\(UUID().uuidString).json")
        let store = FileDraftStore(url: url)
        let s = try WorkoutSession.start(routine: chestRoutine(), forge: try lib(), store: store, now: t0)
        s.discard()
        s.flushDraft()
        #expect(WorkoutSession.restore(forge: try lib(), store: store) == nil)
    }
}

@MainActor @Suite struct SessionConvenienceTests {
    private func sessionWithHistory() throws -> WorkoutSession {
        let f = try lib()
        try f.perform([.putWorkout(Workout(id: "old", title: "Old", startedAt: 1000, exercises: [ExerciseBlock(exerciseID: "bench", sets: [done(75, 8), done(70, 10)])]))], author: .me)
        let s = try WorkoutSession.start(routine: nil, forge: f, store: nil, now: t0)
        s.addExercise("bench")
        s.addSet(toExercise: 0)
        s.addSet(toExercise: 0)
        for j in 0..<3 { s.update(exercise: 0, set: j) { $0.weightKg = nil; $0.reps = nil } }
        return s
    }

    @Test func completingAnEmptySetFillsItFromTheSameSetLastTime() throws {
        let s = try sessionWithHistory()
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        #expect(s.workout.exercises[0].sets[1].weightKg == 70 && s.workout.exercises[0].sets[1].reps == 10)
    }

    @Test func pastTheLastPreviousSetItUsesTheLastOne() throws {
        let s = try sessionWithHistory()
        s.toggleComplete(exercise: 0, set: 2, now: t0)
        #expect(s.workout.exercises[0].sets[2].weightKg == 70)
    }

    @Test func typedValuesAreNeverOverwritten() throws {
        let s = try sessionWithHistory()
        s.update(exercise: 0, set: 0) { $0.weightKg = 100 }
        s.toggleComplete(exercise: 0, set: 0, now: t0)
        #expect(s.workout.exercises[0].sets[0].weightKg == 100 && s.workout.exercises[0].sets[0].reps == nil)
    }

    @Test func structuralChangesBumpTheRevisionButTypingDoesNot() throws {
        let s = try sessionWithHistory()
        let r0 = s.revision
        s.update(exercise: 0, set: 0) { $0.weightKg = 1 }
        s.toggleComplete(exercise: 0, set: 0, now: t0)
        #expect(s.revision == r0)
        s.removeSet(exercise: 0, set: 2)
        #expect(s.revision == r0 + 1)
        s.moveExercise(from: 0, to: 0)
        s.addExercise("row")
        #expect(s.revision >= r0 + 2)
    }
}

@Suite struct TitleAndFormatTests {
    private func date(hour: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: 30, second: 0, of: Date(timeIntervalSince1970: 1_800_000_000))!
    }

    @Test func emptyWorkoutsAreNamedByTimeOfDay() {
        #expect(WorkoutSession.defaultTitle(at: date(hour: 7)) == "Morning Workout")
        #expect(WorkoutSession.defaultTitle(at: date(hour: 13)) == "Afternoon Workout")
        #expect(WorkoutSession.defaultTitle(at: date(hour: 18)) == "Evening Workout")
        #expect(WorkoutSession.defaultTitle(at: date(hour: 23)) == "Night Workout")
        #expect(WorkoutSession.defaultTitle(at: date(hour: 2)) == "Night Workout")
    }
}

private final class SpyAlerts: RestAlerting {
    var updates: [Date?] = []
    func update(rest: RestTimer) { updates.append(rest.endsAt) }
}

@MainActor @Suite struct RestAlertsTests {
    private func session(_ spy: SpyAlerts) throws -> WorkoutSession {
        let s = try WorkoutSession.start(routine: chestRoutine(), forge: try lib(), store: nil, now: t0, restAlerts: spy)
        spy.updates.removeAll()
        return s
    }

    @Test func completingASetSchedulesTheAlertForTheRestEnd() throws {
        let spy = SpyAlerts()
        let s = try session(spy)
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        #expect(spy.updates == [t0.addingTimeInterval(120)])
    }

    @Test func adjustingAndSkippingUpdateIt() throws {
        let spy = SpyAlerts()
        let s = try session(spy)
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        s.adjustRest(by: 15, now: t0)
        #expect(spy.updates.last == t0.addingTimeInterval(135))
        s.skipRest()
        #expect(spy.updates.last == .some(nil))
    }

    @Test func finishingAndDiscardingClearIt() throws {
        let spy = SpyAlerts()
        let s = try session(spy)
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        _ = try s.finish(now: t0.addingTimeInterval(60))
        #expect(spy.updates.last == .some(nil))
        let spy2 = SpyAlerts()
        let s2 = try session(spy2)
        s2.toggleComplete(exercise: 0, set: 1, now: t0)
        s2.discard()
        #expect(spy2.updates.last == .some(nil))
    }

    @Test func uncompletingASetDoesNotScheduleAnything() throws {
        let spy = SpyAlerts()
        let s = try session(spy)
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        spy.updates.removeAll()
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        #expect(spy.updates.isEmpty)
    }
}

@MainActor @Suite struct LeavingAWorkoutTests {
    @Test func aFreshWorkoutHasNothingToLose() throws {
        let s = try WorkoutSession.start(routine: chestRoutine(), forge: try lib(), store: nil, now: t0)
        #expect(!s.hasLoggedSets)
        s.update(exercise: 0, set: 1) { $0.weightKg = 85 }                  // editing a number is not logging a set
        #expect(!s.hasLoggedSets)
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        #expect(s.hasLoggedSets)
    }

    @Test func leavingWritesNothingAnywhere() throws {
        let f = try lib()
        try f.perform([.putRoutine(chestRoutine())], author: .me)
        let url = URL(fileURLWithPath: NSTemporaryDirectory() + "draft-\(UUID().uuidString).json")
        let s = try WorkoutSession.start(routine: chestRoutine(), forge: f, store: FileDraftStore(url: url), now: t0)
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        let routineBefore = try f.routine(id: "r1")
        let changesBefore = try f.changes(since: 0).count
        s.discard()
        s.flushDraft()
        #expect(try f.workouts().isEmpty)
        #expect(try f.routine(id: "r1") == routineBefore)
        #expect(try f.changes(since: 0).count == changesBefore)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}

@MainActor @Suite struct PerExerciseRestTests {
    private func session() throws -> (WorkoutSession, Forge) {
        let f = try lib()
        try f.perform([.putRoutine(chestRoutine())], author: .me)
        return (try WorkoutSession.start(routine: chestRoutine(), forge: f, store: nil, now: t0), f)
    }

    @Test func eachExerciseCanHaveItsOwnRest() throws {
        let (s, _) = try session()
        s.setRest(exercise: 0, seconds: 45)
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        #expect(s.rest.remaining(at: t0) == 45)
        s.toggleComplete(exercise: 1, set: 0, now: t0)                      // the second exercise keeps its own (default) rest
        #expect(s.rest.remaining(at: t0) == 90)
    }

    @Test func restCanBeTurnedOffForAnExercise() throws {
        let (s, _) = try session()
        s.setRest(exercise: 0, seconds: ExerciseBlock.restOff)
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        #expect(!s.rest.isRunning(at: t0))
        #expect(s.workout.exercises[0].sets[1].completed)
    }

    @Test func aRestChangeBecomesThePlanWhenTheWorkoutFinishes() throws {
        let (s, f) = try session()
        s.setRest(exercise: 0, seconds: 150)
        s.toggleComplete(exercise: 0, set: 1, now: t0)                       // done exactly as planned
        let summary = try s.finish(now: t0.addingTimeInterval(60))
        #expect(summary.routineUpdate != nil)
        #expect(try f.routine(id: "r1")?.exercises[0].restSeconds == 150)
        #expect(try f.routine(id: "r1")?.exercises[0].sets.count == 3)       // nothing removed
    }

    @Test func offIsRememberedInTheRoutineToo() throws {
        let (s, f) = try session()
        s.setRest(exercise: 1, seconds: ExerciseBlock.restOff)
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        _ = try s.finish(now: t0.addingTimeInterval(60))
        #expect(try f.routine(id: "r1")?.exercises[1].restSeconds == ExerciseBlock.restOff)
    }

    @Test func restChoicesAreLabelledForHumans() {
        #expect(RestOptions.label(for: ExerciseBlock.restOff, defaultSeconds: 90) == "Off")
        #expect(RestOptions.label(for: 0, defaultSeconds: 90) == "Default (1:30)")
        #expect(RestOptions.label(for: 150, defaultSeconds: 90) == "2:30")
        #expect(RestOptions.choices.first == ExerciseBlock.restOff && RestOptions.choices.contains(0) && RestOptions.choices.contains(90))
        #expect(RestOptions.choices == RestOptions.choices.sorted())
    }

    @Test func customRestsSnapAndShowAsTheirOwnTime() {
        #expect(RestOptions.label(for: 95, defaultSeconds: 90) == "1:35")
        #expect(RestOptions.isQuickChoice(90) && !RestOptions.isQuickChoice(95))
        #expect(RestOptions.clampedCustom(0) == 5 && RestOptions.clampedCustom(7) == 5 && RestOptions.clampedCustom(8) == 10)
        #expect(RestOptions.clampedCustom(601) == 600 && RestOptions.clampedCustom(1000) == 600)
        #expect(RestOptions.customStart(for: 0, defaultSeconds: 90) == 90)
        #expect(RestOptions.customStart(for: ExerciseBlock.restOff, defaultSeconds: 90) == 90)
        #expect(RestOptions.customStart(for: 125, defaultSeconds: 90) == 125)
    }
}

private final class RecordingStore: DraftStore, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var saves: [WorkoutDraft] = []
    private(set) var clears = 0
    private(set) var savedOnMainThread = false
    func save(_ draft: WorkoutDraft) {
        lock.lock(); defer { lock.unlock() }
        saves.append(draft)
        if Thread.isMainThread { savedOnMainThread = true }
    }
    func load() -> WorkoutDraft? { lock.lock(); defer { lock.unlock() }; return saves.last }
    func clear() { lock.lock(); defer { lock.unlock() }; clears += 1; saves.removeAll() }
    var saveCount: Int { lock.lock(); defer { lock.unlock() }; return saves.count }
}

@MainActor @Suite struct DraftSavingTests {
    private func started(_ store: DraftStore) throws -> WorkoutSession {
        try WorkoutSession.start(routine: chestRoutine(), forge: try lib(), store: store, now: t0)
    }

    @Test func typingIsCoalescedIntoFewWrites() throws {
        let store = RecordingStore()
        let s = try started(store)
        s.flushDraft()
        let before = store.saveCount
        for i in 0..<200 { s.update(exercise: 0, set: i % 3) { $0.reps = i % 15 } }
        s.flushDraft()
        #expect(store.saveCount - before <= 2)                          // not 200
        #expect(store.load()?.workout == s.workout)                             // and the last one is the latest state
    }

    @Test func tickingASetIsSavedWithoutWaitingForTheTypingDelay() throws {
        let store = RecordingStore()
        let s = try started(store)
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        s.flushDraft()
        #expect(store.load()?.workout.exercises[0].sets[1].completed == true)
    }

    @Test func writesNeverHappenOnTheMainThread() throws {
        let store = RecordingStore()
        let s = try started(store)
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        s.update(exercise: 0, set: 0) { $0.reps = 9 }
        s.flushDraft()
        #expect(store.saveCount > 0 && !store.savedOnMainThread)
    }

    @Test func discardingBeatsAPendingWrite() throws {
        let store = RecordingStore()
        let s = try started(store)
        s.update(exercise: 0, set: 0) { $0.reps = 11 }                  // a typing write is still waiting
        s.discard()
        s.flushDraft()
        #expect(store.load() == nil && store.clears >= 1)
    }

    @Test func finishingClearsTheDraftEvenWithAWritePending() throws {
        let store = RecordingStore()
        let s = try started(store)
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        s.update(exercise: 0, set: 1) { $0.reps = 7 }
        _ = try s.finish(now: t0.addingTimeInterval(60))
        s.flushDraft()
        #expect(store.load() == nil)
    }
}

@MainActor @Suite struct StableIdentityTests {
    private func session() throws -> WorkoutSession {
        try WorkoutSession.start(routine: chestRoutine(), forge: try lib(), store: nil, now: t0)
    }

    private func aligned(_ s: WorkoutSession) -> Bool {
        s.blockIDs.count == s.workout.exercises.count
            && zip(s.setIDs, s.workout.exercises).allSatisfy { $0.count == $1.sets.count }
            && s.setIDs.count == s.workout.exercises.count
    }

    @Test func everyExerciseAndSetGetsAnIdAndTheyStayAligned() throws {
        let s = try session()
        #expect(aligned(s) && Set(s.blockIDs).count == 2 && Set(s.setIDs.flatMap { $0 }).count == 4)
        s.addExercise("row"); s.addSet(toExercise: 0); s.removeSet(exercise: 0, set: 0); s.moveExercise(from: 2, to: 0)
        s.swapExercise(at: 1, with: "fly"); s.removeExercise(at: 2)
        #expect(aligned(s))
    }

    @Test func movingAnExerciseMovesItsIdsWithIt() throws {
        let s = try session()
        let (a, b) = (s.blockIDs[0], s.blockIDs[1])
        let firstSets = s.setIDs[0]
        s.moveExercise(from: 0, to: 1)
        #expect(s.blockIDs == [b, a] && s.setIDs[1] == firstSets)
        #expect(s.blockIndex(a) == 1 && s.blockIndex(b) == 0)
    }

    @Test func removingASetRemovesThatSetsId() throws {
        let s = try session()
        let ids = s.setIDs[0]
        s.removeSet(exercise: 0, set: 1)
        #expect(s.setIDs[0] == [ids[0], ids[2]])
        #expect(s.setIndex(block: s.blockIDs[0], set: ids[2]) == 1 && s.setIndex(block: s.blockIDs[0], set: ids[1]) == nil)
    }

    @Test func newExercisesAndSetsGetFreshIds() throws {
        let s = try session()
        let before = Set(s.blockIDs + s.setIDs.flatMap { $0 })
        s.addExercise("row"); s.addSet(toExercise: 0)
        let after = Set(s.blockIDs + s.setIDs.flatMap { $0 })
        #expect(after.count == before.count + 3 && before.isSubset(of: after))      // one block, its first set, one more set
    }

    @Test func swappingAnExerciseKeepsItsRowIdentity() throws {
        let s = try session()
        let (block, sets) = (s.blockIDs[0], s.setIDs[0])
        s.swapExercise(at: 0, with: "row")
        #expect(s.blockIDs[0] == block && s.setIDs[0] == sets)
    }

    @Test func aRestoredWorkoutGetsConsistentIds() throws {
        let f = try lib()
        let w = Workout(title: "x", startedAt: 1, exercises: chestRoutine().exercises)
        let s = WorkoutSession(forge: f, workout: w, store: nil)
        #expect(aligned(s))
    }
}

@MainActor @Suite struct StopwatchTests {
    private func holdSession(store: DraftStore? = nil) throws -> (Forge, WorkoutSession) {
        let f = try lib()
        try f.perform([.putExercise(Exercise(id: "hold", name: "Hold", tracking: .weightDuration)),
                       .putRoutine(Routine(id: "r2", title: "Holds", exercises: [
                           ExerciseBlock(exerciseID: "hold", sets: [SetEntry(weightKg: 50, durationSeconds: 30), SetEntry(weightKg: 50, durationSeconds: 30)])],
                           createdAt: 1, updatedAt: 1))], author: .me)
        return (f, try WorkoutSession.start(routine: try f.routine(id: "r2"), forge: f, store: store, now: t0))
    }

    @Test func stoppingWritesElapsedTimeIntoTheFirstSetNotDone() throws {
        let (_, s) = try holdSession()
        s.toggleComplete(exercise: 0, set: 0, now: t0)
        s.startStopwatch(exercise: 0, now: t0)
        #expect(s.stopwatch != nil)
        s.stopStopwatch(now: t0.addingTimeInterval(42))
        #expect(s.stopwatch == nil)
        #expect(s.workout.exercises[0].sets[0].durationSeconds == 30)
        #expect(s.workout.exercises[0].sets[1].durationSeconds == 42 && !s.workout.exercises[0].sets[1].completed)
    }

    @Test func stoppingWithEverySetDoneAddsASet() throws {
        let (_, s) = try holdSession()
        s.toggleComplete(exercise: 0, set: 0, now: t0)
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        s.startStopwatch(exercise: 0, now: t0)
        s.stopStopwatch(now: t0.addingTimeInterval(5))
        #expect(s.workout.exercises[0].sets.count == 3 && s.setIDs[0].count == 3)
        #expect(s.workout.exercises[0].sets[2].durationSeconds == 5)
    }

    @Test func removingTheExerciseDropsItsStopwatch() throws {
        let (_, s) = try holdSession()
        s.startStopwatch(exercise: 0, now: t0)
        s.removeExercise(at: 0)
        #expect(s.stopwatch == nil)
    }

    @Test func pausedTimeIsNotCounted() throws {
        let (_, s) = try holdSession()
        s.startStopwatch(exercise: 0, now: t0)
        s.pauseStopwatch(now: t0.addingTimeInterval(10))
        #expect(s.stopwatch?.isPaused == true)
        #expect(s.stopwatch?.elapsedSeconds(now: t0.addingTimeInterval(100)) == 10)
        s.resumeStopwatch(now: t0.addingTimeInterval(100))
        #expect(s.stopwatch?.isPaused == false)
        s.pauseStopwatch(now: t0.addingTimeInterval(105))
        s.resumeStopwatch(now: t0.addingTimeInterval(200))
        s.stopStopwatch(now: t0.addingTimeInterval(207))
        #expect(s.workout.exercises[0].sets[0].durationSeconds == 22)
    }

    @Test func stoppingWhilePausedKeepsTheTimeSoFar() throws {
        let (_, s) = try holdSession()
        s.startStopwatch(exercise: 0, now: t0)
        s.pauseStopwatch(now: t0.addingTimeInterval(10))
        s.stopStopwatch(now: t0.addingTimeInterval(500))
        #expect(s.stopwatch == nil)
        #expect(s.workout.exercises[0].sets[0].durationSeconds == 10)
    }

    @Test func pausingTwiceOrResumingWhileRunningChangesNothing() throws {
        let (_, s) = try holdSession()
        s.startStopwatch(exercise: 0, now: t0)
        s.resumeStopwatch(now: t0.addingTimeInterval(5))
        s.pauseStopwatch(now: t0.addingTimeInterval(10))
        s.pauseStopwatch(now: t0.addingTimeInterval(50))
        #expect(s.stopwatch?.elapsedSeconds(now: t0.addingTimeInterval(60)) == 10)
    }

    @Test func aRunningStopwatchSurvivesARestart() throws {
        let url = URL(fileURLWithPath: NSTemporaryDirectory() + "draft-\(UUID().uuidString).json")
        let (f, s) = try holdSession(store: FileDraftStore(url: url))
        s.startStopwatch(exercise: 0, now: t0)
        s.flushDraft()
        let restored = try #require(WorkoutSession.restore(forge: f, store: FileDraftStore(url: url)))
        #expect(restored.stopwatch?.blockID == restored.blockIDs[0])
        restored.stopStopwatch(now: t0.addingTimeInterval(300))
        #expect(restored.workout.exercises[0].sets[0].durationSeconds == 300)
        restored.flushDraft()
        #expect(WorkoutSession.restore(forge: f, store: FileDraftStore(url: url))?.stopwatch == nil)
    }

    @Test func aPausedStopwatchSurvivesARestart() throws {
        let url = URL(fileURLWithPath: NSTemporaryDirectory() + "draft-\(UUID().uuidString).json")
        let (f, s) = try holdSession(store: FileDraftStore(url: url))
        s.startStopwatch(exercise: 0, now: t0)
        s.pauseStopwatch(now: t0.addingTimeInterval(10))
        s.flushDraft()
        let restored = try #require(WorkoutSession.restore(forge: f, store: FileDraftStore(url: url)))
        #expect(restored.stopwatch?.isPaused == true)
        #expect(restored.stopwatch?.elapsedSeconds(now: t0.addingTimeInterval(900)) == 10)
    }

    @Test func aDraftSavedBeforeStopwatchesWereKeptStillLoads() throws {
        let url = URL(fileURLWithPath: NSTemporaryDirectory() + "draft-\(UUID().uuidString).json")
        let (f, s) = try holdSession()
        try JSONEncoder().encode(s.workout).write(to: url)
        let restored = try #require(WorkoutSession.restore(forge: f, store: FileDraftStore(url: url)))
        #expect(restored.workout == s.workout && restored.stopwatch == nil)
    }

    @Test func finishingWritesAChangedHoldTimeIntoTheRoutine() throws {
        let (f, s) = try holdSession()
        s.update(exercise: 0, set: 0) { $0.durationSeconds = 45 }
        s.toggleComplete(exercise: 0, set: 0, now: t0)
        _ = try s.finish(now: t0.addingTimeInterval(600))
        #expect(try f.routine(id: "r2")?.exercises[0].sets.map(\.durationSeconds) == [45, 30])
    }
}

@MainActor @Suite struct ProgressionSessionTests {
    /// Milliseconds `days` before t0.
    private func ago(_ days: Int64) -> Int64 { Int64(t0.timeIntervalSince1970 * 1000) - days * 86_400_000 }

    private func rangedRoutine() -> Routine {
        Routine(id: "r1", title: "Chest", exercises: [
            ExerciseBlock(exerciseID: "bench", repsMin: 8, repsMax: 12, alternatives: ["fly"], sets: [
                SetEntry(type: .warmup, weightKg: 40, reps: 10), SetEntry(weightKg: 80, reps: 9), SetEntry(weightKg: 80, reps: 9)]),
            ExerciseBlock(exerciseID: "fly", sets: [SetEntry(weightKg: 20, reps: 12)]),
        ], createdAt: 1, updatedAt: 1)
    }

    private func log(_ f: Forge, at ms: Int64, bench: [SetEntry], fly: [SetEntry] = [done(20, 12)], offDay: Bool = false) throws {
        try f.perform([.putWorkout(Workout(title: "Chest", startedAt: ms, routineID: "r1",
                                           exercises: [ExerciseBlock(exerciseID: "bench", sets: bench), ExerciseBlock(exerciseID: "fly", sets: fly)],
                                           offDay: offDay ? true : nil))], author: .me)
    }

    @Test func aRangedExerciseStartsWithGhostTargetsOneRepUp() throws {
        let f = try lib()
        try f.perform([.putRoutine(rangedRoutine())], author: .me)
        try log(f, at: ago(3), bench: [done(80, 10), done(80, 9)])
        let s = try WorkoutSession.start(routine: rangedRoutine(), forge: f, store: nil, now: t0, weightStepKg: 2.5)
        let bench = s.workout.exercises[0].sets
        #expect(bench[0].weightKg == 40 && bench[0].target == nil)                 // the warm-up keeps its plan
        #expect(bench.dropFirst().map(\.target) == [SetTarget(weightKg: 80, reps: 11), SetTarget(weightKg: 80, reps: 10)])
        #expect(bench.dropFirst().allSatisfy { $0.weightKg == nil && $0.reps == nil })  // ghost numbers until typed or ticked
        #expect(s.workout.exercises[1].sets.map(\.reps) == [12] && s.workout.exercises[1].sets[0].target == nil)   // no range
        #expect(s.target(exercise: 0)?.change == .addReps)
        #expect(s.target(exercise: 1) == nil)
    }

    @Test func tickingAnUntouchedSetAcceptsItsTarget() throws {
        let f = try lib()
        try log(f, at: ago(3), bench: [done(80, 12), done(80, 12)])
        let s = try WorkoutSession.start(routine: rangedRoutine(), forge: f, store: nil, now: t0, weightStepKg: 2.5)
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        #expect(s.workout.exercises[0].sets[1].weightKg == 82.5 && s.workout.exercises[0].sets[1].reps == 8)
        #expect(Overload.tally(s.workout.exercises).total == 1)
    }

    @Test func rampSetsFollowTheTargetWeight() throws {
        let f = try lib()
        try log(f, at: ago(3), bench: [done(80, 12), done(80, 12)])
        var routine = rangedRoutine()
        routine.exercises[0].sets[0] = SetEntry(type: .warmup, reps: 8, rampPercent: 0.5)
        let s = try WorkoutSession.start(routine: routine, forge: f, store: nil, now: t0, weightStepKg: 2.5)
        #expect(s.workout.exercises[0].sets[0].weightKg == 42.5)                   // half of 82.5, to the nearest 2.5
    }

    @Test func anOffDayNeverFeedsTheTargetAndSetsTargetsAside() throws {
        let f = try lib()
        try f.perform([.putRoutine(rangedRoutine())], author: .me)
        try log(f, at: ago(5), bench: [done(80, 10), done(80, 9)])
        try log(f, at: ago(2), bench: [done(65, 12), done(65, 12)], offDay: true)
        let s = try WorkoutSession.start(routine: rangedRoutine(), forge: f, store: nil, now: t0, weightStepKg: 2.5)
        #expect(s.workout.exercises[0].sets[1].target?.weightKg == 80)
        s.setOffDay(true)
        #expect(s.workout.exercises[0].sets.dropFirst().allSatisfy { $0.target == nil })
        #expect(s.workout.exercises[0].sets.dropFirst().map(\.weightKg) == [65, 65])
        s.setOffDay(false)
        #expect(s.workout.exercises[0].sets[1].target?.reps == 11 && s.workout.exercises[0].sets[1].weightKg == nil)
    }

    @Test func aSwappedExerciseUsesItsOwnHistory() throws {
        let f = try lib()
        try log(f, at: ago(3), bench: [done(80, 10), done(80, 10)], fly: [done(20, 15), done(20, 15)])   // 2.5 is over 10% of 20: reps go to 15 first
        let s = try WorkoutSession.start(routine: rangedRoutine(), forge: f, store: nil, now: t0, weightStepKg: 2.5)
        s.chooseAlternative(exercise: 0, "fly")
        let sets = s.workout.exercises[0].sets.dropFirst()
        #expect(sets.map(\.target) == [SetTarget(weightKg: 22.5, reps: 8), SetTarget(weightKg: 22.5, reps: 8)])
        #expect(s.target(exercise: 0)?.change == .stepUp)
    }

    @Test func targetsCanBeTurnedOffEverywhereOrPerExercise() throws {
        let f = try lib()
        try log(f, at: ago(3), bench: [done(80, 10), done(80, 9)])
        let off = try WorkoutSession.start(routine: rangedRoutine(), forge: f, store: nil, now: t0, weightStepKg: 2.5, targetsOn: false)
        #expect(off.workout.exercises[0].sets.map(\.reps) == [10, 9, 9] && off.workout.exercises[0].sets.allSatisfy { $0.target == nil })
        var noRange = rangedRoutine()
        noRange.exercises[0].repsMin = nil; noRange.exercises[0].repsMax = nil
        let perExercise = try WorkoutSession.start(routine: noRange, forge: f, store: nil, now: t0, weightStepKg: 2.5)
        #expect(perExercise.workout.exercises[0].sets.allSatisfy { $0.target == nil })
    }

    @Test func aWeightTypedOnAnOffDayStaysWhenItEnds() throws {
        let f = try lib()
        try f.perform([.putRoutine(rangedRoutine())], author: .me)
        try log(f, at: ago(3), bench: [done(80, 10), done(80, 9)])
        let s = try WorkoutSession.start(routine: rangedRoutine(), forge: f, store: nil, now: t0, weightStepKg: 2.5)
        s.setOffDay(true)
        s.update(exercise: 0, set: 1) { $0.weightKg = 50; $0.reps = 12 }
        s.setOffDay(false)
        #expect(s.workout.exercises[0].sets[1].weightKg == 50 && s.workout.exercises[0].sets[1].reps == 12)
        #expect(s.workout.exercises[0].sets[2].weightKg == nil && s.workout.exercises[0].sets[2].target?.reps == 10)
    }

    @Test func swappingFromAnExerciseWithoutHistoryStillGivesTheOtherItsTargets() throws {
        let f = try lib()
        try log(f, at: ago(3), bench: [], fly: [done(20, 15), done(20, 15)])
        let s = try WorkoutSession.start(routine: rangedRoutine(), forge: f, store: nil, now: t0, weightStepKg: 2.5)
        #expect(s.workout.exercises[0].sets.allSatisfy { $0.target == nil })
        s.chooseAlternative(exercise: 0, "fly")
        #expect(s.workout.exercises[0].sets[1].target == SetTarget(weightKg: 22.5, reps: 8))
    }

    @Test func finishingKeepsTargetsInHistoryButNotInTheRoutine() throws {
        let f = try lib()
        try f.perform([.putRoutine(rangedRoutine())], author: .me)
        try log(f, at: ago(3), bench: [done(80, 10), done(80, 9)])
        let s = try WorkoutSession.start(routine: rangedRoutine(), forge: f, store: nil, now: t0, weightStepKg: 2.5)
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        let summary = try s.finish(now: t0.addingTimeInterval(600))
        #expect(summary.targets == (1, 1))                                         // the unticked set doesn't count against it
        #expect(try f.workout(id: summary.workoutID)?.exercises[0].sets[0].target == SetTarget(weightKg: 80, reps: 11))
        #expect(try f.routine(id: "r1")?.exercises[0].sets.allSatisfy { $0.target == nil } == true)
    }

    @Test func aRangedExerciseWithNoHistoryKeepsItsPlan() throws {
        let f = try lib()
        let s = try WorkoutSession.start(routine: rangedRoutine(), forge: f, store: nil, now: t0, weightStepKg: 2.5)
        #expect(s.workout.exercises[0].sets.map(\.reps) == [10, 9, 9])
    }
}

@MainActor @Suite struct OffDaySessionTests {
    @Test func turningItOnLightensSetsNotYetDoneAndTurningItOffRestoresThePlan() throws {
        let f = try lib()
        try f.perform([.putRoutine(chestRoutine())], author: .me)
        let s = try WorkoutSession.start(routine: chestRoutine(), forge: f, store: nil, now: t0, weightStepKg: 2.5)
        s.toggleComplete(exercise: 0, set: 0, now: t0)
        s.setOffDay(true)
        #expect(s.workout.isOffDay)
        #expect(s.workout.exercises[0].sets.map(\.weightKg) == [40, 65, 65])       // the ticked warm-up is left; 64 rounds to 65
        #expect(s.workout.exercises[1].sets.map(\.weightKg) == [15])               // 16 rounds to 15
        #expect(s.workout.exercises[0].sets.map(\.reps) == [10, 6, 6])
        s.setOffDay(false)
        #expect(!s.workout.isOffDay)
        #expect(s.workout.exercises[0].sets.map(\.weightKg) == [40, 80, 80])
        #expect(s.workout.exercises[1].sets.map(\.weightKg) == [20])
    }

    @Test func turningItOffKeepsATypedWeightTheRoutineHasNoPlanFor() throws {
        let f = try lib()
        let routine = Routine(id: "r3", title: "Blank", exercises: [ExerciseBlock(exerciseID: "bench", sets: [SetEntry()])])
        try f.perform([.putRoutine(routine)], author: .me)
        let s = try WorkoutSession.start(routine: routine, forge: f, store: nil, now: t0, weightStepKg: 2.5)
        s.update(exercise: 0, set: 0) { $0.weightKg = 100 }
        s.setOffDay(true)
        #expect(s.workout.exercises[0].sets[0].weightKg == 80)
        s.setOffDay(false)
        #expect(s.workout.exercises[0].sets[0].weightKg == 80)
    }

    @Test func finishingAnOffDaySavesItButLeavesTheRoutineAlone() throws {
        let f = try lib()
        try f.perform([.putRoutine(chestRoutine())], author: .me)
        let s = try WorkoutSession.start(routine: chestRoutine(), forge: f, store: nil, now: t0, weightStepKg: 2.5)
        s.setOffDay(true)
        s.toggleComplete(exercise: 0, set: 1, now: t0)
        let summary = try s.finish(now: t0.addingTimeInterval(600))
        #expect(summary.routineUpdate == nil)
        #expect(try f.routine(id: "r1") == chestRoutine())
        #expect(try f.workout(id: summary.workoutID)?.isOffDay == true)
        #expect(try f.lastPerformance(exerciseID: "bench", before: .max) == nil)
    }

    @Test func anEmptySetTickedOnAnOffDayFillsAtEightyPercentOfLastTime() throws {
        let f = try lib()
        try f.perform([.putWorkout(Workout(title: "A", startedAt: 1000, exercises: [ExerciseBlock(exerciseID: "bench", sets: [done(100, 5)])]))], author: .me)
        let s = try WorkoutSession.start(routine: nil, forge: f, store: nil, now: t0, weightStepKg: 2.5)
        s.addExercise("bench")
        s.setOffDay(true)
        s.toggleComplete(exercise: 0, set: 0, now: t0)
        #expect(s.workout.exercises[0].sets[0].weightKg == 80)
        #expect(s.workout.exercises[0].sets[0].reps == 5)
    }

    @Test func assistanceIsNotReducedOnAnOffDay() throws {
        let f = try lib()
        try f.perform([.putExercise(Exercise(id: "dip", name: "Assisted Dip", tracking: .assistedBodyweight))], author: .me)
        let routine = Routine(id: "r2", title: "Dips", exercises: [ExerciseBlock(exerciseID: "dip", sets: [SetEntry(weightKg: 30, reps: 8)])])
        let s = try WorkoutSession.start(routine: routine, forge: f, store: nil, now: t0, weightStepKg: 2.5)
        s.setOffDay(true)
        #expect(s.workout.exercises[0].sets[0].weightKg == 30)
    }
}

@MainActor @Suite struct AlternativeSessionTests {
    private func routine() -> Routine {
        Routine(id: "r1", title: "Chest", exercises: [
            ExerciseBlock(exerciseID: "bench", alternatives: ["fly"], sets: [SetEntry(weightKg: 80, reps: 6), SetEntry(weightKg: 80, reps: 6)]),
        ], createdAt: 1, updatedAt: 1)
    }

    @Test func choosingAnAlternativeTradesPlacesAndTakesItsLastNumbers() throws {
        let f = try lib()
        try f.perform([.putRoutine(routine()),
                       .putWorkout(Workout(title: "A", startedAt: 1000, exercises: [ExerciseBlock(exerciseID: "fly", sets: [done(20, 12)])]))], author: .me)
        let s = try WorkoutSession.start(routine: routine(), forge: f, store: nil, now: t0)
        s.chooseAlternative(exercise: 0, "fly")
        #expect(s.workout.exercises[0].exerciseID == "fly" && s.workout.exercises[0].alternatives == ["bench"])
        #expect(s.workout.exercises[0].sets.map(\.weightKg) == [20, 20])            // a second set repeats the last one done
        #expect(s.workout.exercises[0].sets.map(\.reps) == [12, 12])
        #expect(s.previous["fly"]?.count == 1)
    }

    @Test func anAlternativeNeverDoneStartsBlankAndOneNotOfferedIsRefused() throws {
        let f = try lib()
        let s = try WorkoutSession.start(routine: routine(), forge: f, store: nil, now: t0)
        s.chooseAlternative(exercise: 0, "row")
        #expect(s.workout.exercises[0].exerciseID == "bench")
        s.chooseAlternative(exercise: 0, "fly")
        #expect(s.workout.exercises[0].sets.allSatisfy { $0.weightKg == nil && $0.reps == nil })
    }

    @Test func switchingIsRefusedOnceASetIsDone() throws {
        let f = try lib()
        let s = try WorkoutSession.start(routine: routine(), forge: f, store: nil, now: t0)
        s.toggleComplete(exercise: 0, set: 0, now: t0)
        s.chooseAlternative(exercise: 0, "fly")
        #expect(s.workout.exercises[0].exerciseID == "bench")
    }

    @Test func finishingOnAnAlternativeLeavesTheSlotsOwnPlanAlone() throws {
        let f = try lib()
        try f.perform([.putRoutine(routine())], author: .me)
        let s = try WorkoutSession.start(routine: routine(), forge: f, store: nil, now: t0)
        s.chooseAlternative(exercise: 0, "fly")
        s.update(exercise: 0, set: 0) { $0.weightKg = 25; $0.reps = 10 }
        s.toggleComplete(exercise: 0, set: 0, now: t0)
        let summary = try s.finish(now: t0.addingTimeInterval(60))
        #expect(summary.routineUpdate == nil)
        #expect(try f.routine(id: "r1") == routine())
        #expect(try f.lastPerformance(exerciseID: "fly", before: .max)?.map(\.weightKg) == [25])
    }
}
