import ForgeCore
import Foundation
import Testing
@testable import ForgeUI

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
