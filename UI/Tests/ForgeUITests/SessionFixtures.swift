import ForgeCore
import Foundation
@testable import ForgeUI

/// The library, routine and set shorthand the workout-session test files share.
let t0 = Date(timeIntervalSince1970: 1_800_000_000)

func lib() throws -> Forge {
    let f = try Forge.inMemory()
    try f.perform([
        .putExercise(Exercise(id: "bench", name: "Bench Press", primaryMuscle: "chest")),
        .putExercise(Exercise(id: "row", name: "Row", primaryMuscle: "lats")),
        .putExercise(Exercise(id: "fly", name: "Fly", primaryMuscle: "chest")),
    ], author: .me)
    return f
}

func chestRoutine() -> Routine {
    Routine(id: "r1", title: "Chest", exercises: [
        ExerciseBlock(exerciseID: "bench", restSeconds: 120, sets: [
            SetEntry(type: .warmup, weightKg: 40, reps: 10), SetEntry(weightKg: 80, reps: 6), SetEntry(weightKg: 80, reps: 6)]),
        ExerciseBlock(exerciseID: "fly", restSeconds: 0, sets: [SetEntry(weightKg: 20, reps: 12)]),
    ], createdAt: 1, updatedAt: 1)
}

func done(_ w: Double, _ r: Int) -> SetEntry { SetEntry(weightKg: w, reps: r, completed: true) }
