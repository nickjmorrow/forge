import ForgeCore
import Foundation
import Testing
@testable import ForgeUI

/// Rows carry their own data, so a row SwiftUI is still animating out can never index past the end of a shorter list.
@Suite struct ActiveWorkoutRowsTests {
    @Test func setRowsCarryTheirEntryLabelAndPrevious() {
        let ids = [UUID(), UUID(), UUID(), UUID()]
        let sets = [SetEntry(type: .warmup, reps: 10), SetEntry(reps: 8), SetEntry(type: .drop, reps: 6), SetEntry(reps: 5)]
        let rows = SetRowItem.items(sets: sets, ids: ids, previous: [SetEntry(reps: 9), SetEntry(reps: 7)])
        #expect(rows.map(\.id) == ids)
        #expect(rows.map(\.label) == ["W", "1", "D", "2"])
        #expect(rows.map(\.entry) == sets)
        #expect(rows.map(\.previous) == [SetEntry(reps: 9), SetEntry(reps: 7), nil, nil])
    }

    @Test func rampSetsCompareWithRampSetsAndWorkingSetsWithWorkingSets() {
        let ramp = SetEntry(type: .warmup, weightKg: 30, reps: 8, rampPercent: 0.5)
        let today = [ramp, SetEntry(reps: 8), SetEntry(reps: 8)]
        let rows = SetRowItem.items(sets: today, ids: today.map { _ in UUID() }, previous: [SetEntry(weightKg: 60, reps: 10), SetEntry(weightKg: 60, reps: 9)])
        #expect(rows.map(\.previous?.reps) == [nil, 10, 9])
        let withRamps = SetRowItem.items(sets: [SetEntry(reps: 8)], ids: [UUID()], previous: [ramp, SetEntry(weightKg: 60, reps: 10)])
        #expect(withRamps.first?.previous?.reps == 10)
    }

    @Test func setRowsNeverOutrunTheSets() {
        let rows = SetRowItem.items(sets: [SetEntry(reps: 8)], ids: [UUID(), UUID()], previous: [])
        #expect(rows.count == 1)
    }

    @Test func exerciseRowsNeverOutrunTheExercises() {
        let workout = Workout(title: "W", startedAt: 0, exercises: [ExerciseBlock(exerciseID: "a", sets: [SetEntry()])])
        let rows = BlockRowItem.items(workout: workout, ids: [UUID(), UUID()], setIDs: [[UUID()], [UUID()]])
        #expect(rows.count == 1)
        #expect(rows.first?.block.exerciseID == "a" && rows.first?.index == 0)
    }

    private let last = [SetEntry(type: .warmup, weightKg: 20, reps: 10), SetEntry(weightKg: 60, reps: 8), SetEntry(weightKg: 60, reps: 8), SetEntry(weightKg: 60, reps: 7)]
    private let ranged = ExerciseBlock(exerciseID: "a", repsMin: 6, repsMax: 8)

    @Test func guidanceShowsLastTimeBesideTheSuggestionAndHowItDiffers() throws {
        let addReps = Overload.Target(sets: [SetTarget(weightKg: 60, reps: 8), SetTarget(weightKg: 60, reps: 8), SetTarget(weightKg: 60, reps: 8)],
                                      change: .addReps, reason: "One more rep on sets under 8: the weight goes up once every set gets there.")
        let g = try #require(Guidance.make(block: ranged, previous: last, target: addReps, tracking: .weightReps, unit: .kg, offDay: false, targetsOn: true))
        #expect(g.lastTime == "60 kg × 8, 8, 7")                       // the warm-up is left out
        #expect(g.suggested == "60 kg × 8, 8, 8")
        #expect(g.change == "+1 rep" && !g.stepsUp)
        #expect(g.note == "Aim for 6–8 reps. One more rep on sets under 8: the weight goes up once every set gets there.")

        let stepUp = Overload.Target(sets: [SetTarget(weightKg: 62.5, reps: 6)], change: .stepUp, reason: "Step up in weight today: every set reached 8 reps last time.")
        let up = try #require(Guidance.make(block: ranged, previous: last, target: stepUp, tracking: .weightReps, unit: .kg, offDay: false, targetsOn: true))
        #expect(up.change == "+2.5 kg" && up.stepsUp)
        #expect(Guidance.change(from: last, to: [SetTarget(weightKg: 60, reps: 8), SetTarget(weightKg: 60, reps: 8), SetTarget(weightKg: 60, reps: 7)], unit: .kg) == "Same")
        #expect(Guidance.change(from: last, to: [SetTarget(weightKg: 55, reps: 8)], unit: .kg) == "−5 kg")
    }

    @Test func anInputShowsTheSuggestionAsItsGhostNumberAndSaysLastTimeToo() {
        let before = SetEntry(weightKg: 60, reps: 8)
        let stepUp = SetEntry(target: SetTarget(weightKg: 62.5, reps: 6))
        let weight = SetFieldHint.make(column: .weight, entry: stepUp, previous: before, unit: .kg)
        #expect(weight.placeholder == "62.5" && weight.stepsUp)
        #expect(weight.spoken == "Weight, suggested 62.5, last time 60")
        let reps = SetFieldHint.make(column: .reps, entry: stepUp, previous: before, unit: .kg)
        #expect(reps.placeholder == "6" && !reps.stepsUp)                  // fewer reps at the new weight is not a step up
        // With no suggestion the ghost number is last time's; with neither, the input is plain.
        let plain = SetFieldHint.make(column: .reps, entry: SetEntry(), previous: before, unit: .kg)
        #expect(plain.placeholder == "8" && !plain.stepsUp && plain.spoken == "Reps, last time 8")
        #expect(SetFieldHint.make(column: .reps, entry: SetEntry(), previous: nil, unit: .kg) == SetFieldHint(placeholder: "", stepsUp: false, spoken: "Reps"))
    }

    @MainActor @Test func tickingAnUntouchedSetTakesTheSuggestedNumbersAndTypingWins() throws {
        let f = try lib()
        var routine = chestRoutine()
        routine.exercises[0].repsMin = 6
        routine.exercises[0].repsMax = 8
        try f.perform([.putRoutine(routine)], author: .me)
        let first = try WorkoutSession.start(routine: routine, forge: f, store: nil, now: t0)
        for j in first.workout.exercises[0].sets.indices { first.toggleComplete(exercise: 0, set: j, now: t0) }
        _ = try first.finish(now: t0.addingTimeInterval(60))

        let saved = try #require(try f.routine(id: "r1"))
        let s = try WorkoutSession.start(routine: saved, forge: f, store: nil, now: t0.addingTimeInterval(86400))
        let j = try #require(s.workout.exercises[0].sets.firstIndex { $0.target != nil })
        let target = try #require(s.workout.exercises[0].sets[j].target)
        #expect(s.workout.exercises[0].sets[j].weightKg == nil && s.workout.exercises[0].sets[j].reps == nil)    // a ghost number, not a typed one
        s.toggleComplete(exercise: 0, set: j, now: t0)
        #expect(s.workout.exercises[0].sets[j].weightKg == target.weightKg && s.workout.exercises[0].sets[j].reps == target.reps)
        let k = try #require(s.workout.exercises[0].sets.lastIndex { $0.target != nil })
        s.update(exercise: 0, set: k) { $0.reps = 3 }
        s.toggleComplete(exercise: 0, set: k, now: t0)
        #expect(s.workout.exercises[0].sets[k].reps == 3)                   // what was typed stays
        #expect(s.workout.exercises[0].sets[k].weightKg == s.workout.exercises[0].sets[k].target?.weightKg)
    }

    @Test func withNoSuggestionTheCardSaysWhy() {
        func note(_ block: ExerciseBlock, previous: [SetEntry] = [], tracking: TrackingType = .weightReps, offDay: Bool = false, targetsOn: Bool = true) -> String? {
            let g = Guidance.make(block: block, previous: previous, target: nil, tracking: tracking, unit: .kg, offDay: offDay, targetsOn: targetsOn)
            #expect(g?.suggested == nil)
            return g?.note
        }
        #expect(note(ExerciseBlock(exerciseID: "a"), previous: last) == "No suggestion: give it a rep range in the routine to get one.")
        #expect(note(ranged) == "No suggestion yet: it starts after your first session.")
        #expect(note(ranged, previous: last, offDay: true) == "No suggestion on an off day: lighter numbers instead.")
        #expect(note(ranged, previous: last, targetsOn: false) == "Suggestions are off in Settings.")
        #expect(note(ExerciseBlock(exerciseID: "a"), tracking: .duration) == nil)           // a first-time hold: nothing to say
        #expect(Guidance.describe([SetEntry(reps: 12), SetEntry(reps: 10)], tracking: .repsOnly, unit: .kg) == "12, 10 reps")
        #expect(Guidance.describe([SetEntry(weightKg: 60, reps: 8), SetEntry(weightKg: 65, reps: 6)], tracking: .weightReps, unit: .kg) == "60 × 8 · 65 × 6 kg")
    }

    @Test func progressPointsFollowTheMeasure() {
        let sessions = [ExerciseSession(workoutID: "2", startedAt: 2000, sets: [SetEntry(weightKg: 62.5, reps: 6), SetEntry(weightKg: 60, reps: 8)], offDay: false),
                        ExerciseSession(workoutID: "off", startedAt: 1500, sets: [SetEntry(weightKg: 40, reps: 8)], offDay: true),
                        ExerciseSession(workoutID: "1", startedAt: 1000, sets: [SetEntry(type: .warmup, weightKg: 100, reps: 1), SetEntry(weightKg: 60, reps: 8)], offDay: false)]
        #expect(ExerciseProgress.points(sessions, metric: .topWeight).map(\.value) == [60, 62.5])   // oldest first, no warm-up, no off day
        #expect(ExerciseProgress.points(sessions, metric: .reps).map(\.value) == [8, 14])
        #expect(ExerciseProgress.points(sessions, metric: .longest).isEmpty)
        #expect(ExerciseProgress.Metric.available(for: .repsOnly) == [.reps])
    }

    @Test func anInputsCornerSaysHowMuchMoreThanLastTime() {
        let last = SetEntry(weightKg: 60, reps: 5, completed: true)
        var set = SetEntry()
        set.target = SetTarget(weightKg: 62.5, reps: 5)
        func mark(_ column: SetColumn, _ entry: SetEntry, _ previous: SetEntry? = last) -> FieldMark? {
            SetFieldHint.make(column: column, entry: entry, previous: previous, unit: .kg).mark(column: column, entry: entry, previous: previous, unit: .kg)
        }
        #expect(mark(.weight, set) == FieldMark(text: "+2.5"))      // the number to aim for is a step up
        #expect(mark(.reps, set) == nil)                            // the same reps: nothing
        set.weightKg = 65                                           // typed: the corner follows what was typed
        #expect(mark(.weight, set) == FieldMark(text: "+5"))
        set.weightKg = 55
        #expect(mark(.weight, set) == nil)                          // typed lower: nothing said
        var eased = SetEntry()
        eased.target = SetTarget(weightKg: 55, reps: 5)
        #expect(mark(.weight, eased) == FieldMark(text: "−5", rises: false))   // a target that eases back shows a minus
        var stepped = SetEntry()
        stepped.target = SetTarget(weightKg: 62.5, reps: 3)
        #expect(mark(.reps, stepped) == nil)                        // fewer reps at more weight is the step up, not a minus
        #expect(mark(.weight, SetEntry(), nil) == nil)              // no last time, nothing to compare with
        var ramp = SetEntry(type: .warmup)
        ramp.rampPercent = 0.7
        ramp.target = SetTarget(weightKg: 70, reps: 5)
        #expect(mark(.weight, ramp) == nil)                         // a ramp set is not compared
    }

    @Test func aRampSetReadsAsAWarmUp() {
        let sets = [SetEntry(type: .warmup, reps: 8, rampPercent: 0.5), SetEntry(type: .warmup, weightKg: 40, reps: 5), SetEntry(weightKg: 60, reps: 8)]
        let rows = SetRowItem.items(sets: sets, ids: sets.map { _ in UUID() }, previous: [])
        #expect(rows.map(\.label) == ["W", "W", "1"])
        #expect(SetType.warmup.title == "Warm-up set")
    }

    /// The range set from the exercise card: targets follow it at once, ticked sets are left alone, and the routine keeps it.
    @Test func aBracketThatOnlyRepeatsTheEquipmentIsLeftOffTheCardsTitle() {
        let shown: [(name: String, equipment: String?)] = [("Chest Fly (Machine)", "machine"), ("Row (Cable)", "machine"), ("Squat (Barbell)", "barbell"),
                                                           ("Squat (Dumbbell)", "dumbbell"), ("Band Pull Apart (Resistance Band)", "resistance_band")]
        #expect(ExerciseNaming.short("Chest Fly (Machine)", equipment: "machine", among: shown) == "Chest Fly")
        #expect(ExerciseNaming.short("Row (Cable)", equipment: "machine", among: shown) == "Row (Cable)")           // the bracket says more than the caption
        #expect(ExerciseNaming.short("Squat (Barbell)", equipment: "barbell", among: shown) == "Squat (Barbell)")   // two squats on screen: kept apart
        #expect(ExerciseNaming.short("Band Pull Apart (Resistance Band)", equipment: "resistance_band", among: shown) == "Band Pull Apart")
        #expect(ExerciseNaming.short("Plank", equipment: nil, among: shown) == "Plank")
        #expect(ExerciseNaming.symbol(for: "dumbbell") == "dumbbell.fill" && ExerciseNaming.symbol(for: "machine") == nil)
    }

    /// A step up can be asked for by hand when the rules only added a rep: one step above last time on every open set.
    @MainActor @Test func aStepUpAskedForByHandRaisesEveryOpenSetAndCanBeTakenBack() throws {
        let forge = try Forge.inMemory()
        let day: Int64 = 86_400_000, now = Date(timeIntervalSince1970: 1_800_000_000), ms = Int64(1_800_000_000) * 1000
        let done = [SetEntry(weightKg: 60, reps: 8, completed: true), SetEntry(weightKg: 50, reps: 4, completed: true)]
        let block = ExerciseBlock(exerciseID: "bench", repsMin: 6, repsMax: 10, sets: [SetEntry(weightKg: 60, reps: 8), SetEntry(weightKg: 50, reps: 4)])
        let routine = Routine(id: "r", title: "Push", exercises: [block], createdAt: 1, updatedAt: 1)
        try forge.perform([.putExercise(Exercise(id: "bench", name: "Bench Press (Barbell)", equipment: "barbell", primaryMuscle: "chest")),
                           .putWorkout(Workout(title: "Push", startedAt: ms - 3 * day, endedAt: ms - 3 * day + 3_000_000, exercises: [ExerciseBlock(exerciseID: "bench", sets: done)])),
                           .putRoutine(routine)], author: .me)
        let session = try WorkoutSession.start(routine: routine, forge: forge, store: nil, now: now, weightStepKg: 2.5)
        #expect(session.workout.exercises[0].sets.map(\.target) == [SetTarget(weightKg: 60, reps: 9), SetTarget(weightKg: 50, reps: 5)])   // the rules: a rep more
        #expect(session.canStepUp(exercise: 0))
        session.setStepUp(exercise: 0, true)
        // One step over last time; reps at the bottom of the range, or last time's when that was fewer.
        #expect(session.workout.exercises[0].sets.map(\.target) == [SetTarget(weightKg: 62.5, reps: 6), SetTarget(weightKg: 52.5, reps: 4)])
        #expect(session.steppedUp == [session.blockIDs[0]])
        session.setStepUp(exercise: 0, true)                                                  // asked twice: still one step
        #expect(session.workout.exercises[0].sets[0].target == SetTarget(weightKg: 62.5, reps: 6))
        let said = Guidance(lastTime: "x", suggested: "y", change: "+1 rep", note: "One more rep.", stepsUp: false)
            .steppingUp(to: [SetTarget(weightKg: 62.5, reps: 6)], previous: done, tracking: .weightReps, unit: .kg)
        #expect(said.isChosen && said.stepsUp && said.note == "Stepping up today because you chose to. The rules said: One more rep.")
        session.setStepUp(exercise: 0, false)
        #expect(session.workout.exercises[0].sets.map(\.target) == [SetTarget(weightKg: 60, reps: 9), SetTarget(weightKg: 50, reps: 5)])
        #expect(session.steppedUp.isEmpty)
    }

    @MainActor @Test func aRepRangeChangedInAWorkoutRetargetsTheOpenSetsAndIsKeptByTheRoutine() throws {
        let forge = try Forge.inMemory()
        let day: Int64 = 86_400_000, now = Date(timeIntervalSince1970: 1_800_000_000), ms = Int64(1_800_000_000) * 1000
        let done = [SetEntry(weightKg: 60, reps: 10, completed: true), SetEntry(weightKg: 60, reps: 10, completed: true)]
        let routine = Routine(id: "r", title: "Push", exercises: [ExerciseBlock(exerciseID: "bench", sets: [SetEntry(weightKg: 60, reps: 10), SetEntry(weightKg: 60, reps: 10)])],
                              createdAt: 1, updatedAt: 1)
        try forge.perform([.putExercise(Exercise(id: "bench", name: "Bench Press (Barbell)", equipment: "barbell", primaryMuscle: "chest")),
                           .putWorkout(Workout(title: "Push", startedAt: ms - 3 * day, endedAt: ms - 3 * day + 3_000_000, exercises: [ExerciseBlock(exerciseID: "bench", sets: done)])),
                           .putRoutine(routine)], author: .me)
        let session = try WorkoutSession.start(routine: routine, forge: forge, store: nil, now: now, weightStepKg: 2.5)
        #expect(session.workout.exercises[0].sets.allSatisfy { $0.target == nil })          // no range, no targets
        session.toggleComplete(exercise: 0, set: 0, now: now)
        session.setRepRange(exercise: 0, 6...10)
        let sets = session.workout.exercises[0].sets
        #expect(sets[0].completed && sets[0].target == nil && sets[0].weightKg == 60)       // the ticked set is as it was
        #expect(sets[1].target == SetTarget(weightKg: 62.5, reps: 6) && sets[1].weightKg == nil)   // every set reached 10: step up
        session.setRepRange(exercise: 0, nil)
        #expect(session.workout.exercises[0].sets[1].target == nil)
        #expect(session.workout.exercises[0].sets[1].weightKg == 60 && session.workout.exercises[0].sets[1].reps == 10)   // back to last time's
        session.setRepRange(exercise: 0, 8...12)
        _ = try session.finish(now: now.addingTimeInterval(600))
        #expect(try forge.routine(id: "r")?.exercises[0].repRange == 8...12)
    }

    /// The working behind a target: the rule that decided, and each of last time's sets against the reps it needs.
    @Test func guidanceSaysWhichRuleDecidedAndHowFarEachSetIsFromAStepUp() throws {
        let done = last.map { set in var s = set; s.completed = true; return s }
        let session = ExerciseSession(workoutID: "w", startedAt: 1_000, sets: done, offDay: false)
        let target = try #require(Overload.target(history: [session], range: 6...8, tracking: .weightReps, stepKg: 2.5, now: 2_000))
        #expect(target.rule == .addReps && target.repsToStep == 8)
        let g = try #require(Guidance.make(block: ranged, previous: done, target: target, tracking: .weightReps, unit: .kg, offDay: false, targetsOn: true))
        #expect(g.rule == .addReps && g.repsToStep == 8)
        #expect(g.setChecks.map(\.repsShort) == [0, 0, 1])              // the warm-up is left out; the last set is one rep short
        let none = try #require(Guidance.make(block: ExerciseBlock(exerciseID: "a"), previous: done, target: nil, tracking: .weightReps, unit: .kg, offDay: false, targetsOn: true))
        #expect(none.rule == nil && none.note == "No suggestion: give it a rep range in the routine to get one.")
    }
}
