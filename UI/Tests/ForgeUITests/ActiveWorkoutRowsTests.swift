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

    @Test func theAimLineSaysTodaysGoalInNumbers() {
        let block = ExerciseBlock(exerciseID: "press", repsMin: 8, repsMax: 12)
        func done(_ w: Double, _ r: Int) -> SetEntry { SetEntry(weightKg: w, reps: r, completed: true) }
        #expect(Aim.text(block: block, previous: [done(60, 10), done(60, 9), done(60, 8)], tracking: .weightReps, stepKg: 2.5, unit: .kg)
            == "8–12 reps · goal 60 kg × 11, 10, 9")
        #expect(Aim.text(block: block, previous: [done(60, 12), done(60, 12)], tracking: .weightReps, stepKg: 2.5, unit: .kg)
            == "8–12 reps · up 2.5 kg: 62.5 kg × 8, 8")
        #expect(Aim.text(block: block, previous: [done(60, 9), done(50, 10)], tracking: .weightReps, stepKg: 2.5, unit: .kg)
            == "8–12 reps · goal 60 kg × 10 · 50 kg × 11")
        #expect(Aim.text(block: block, previous: [], tracking: .weightReps, stepKg: 2.5, unit: .kg) == "8–12 reps")
        #expect(Aim.text(block: block, previous: [done(60, 9)], tracking: .duration, stepKg: 2.5, unit: .kg) == nil)
    }
}
