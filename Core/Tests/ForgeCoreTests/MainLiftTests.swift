import Foundation
import Testing
@testable import ForgeCore

@Suite struct MainLiftTests {
    @Test func aMainLiftIsSavedKeptWhenLeftOutAndCleared() throws {
        let f = try Forge.inMemory()
        let squat = try f.putExercise(ExerciseInput(name: "Squat (Barbell)", isMainLift: true), author: .me)
        #expect(try f.exercise(id: squat.id)?.isMainLift == true)
        // Another field changed: still a main lift.
        try f.putExercise(ExerciseInput(id: squat.id, equipment: "barbell"), author: .me)
        #expect(try f.exercise(id: squat.id)?.isMainLift == true)
        try f.putExercise(ExerciseInput(id: squat.id, isMainLift: false), author: .me)
        #expect(try f.exercise(id: squat.id)?.isMainLift == nil)
        // Undone, it is a main lift again.
        _ = try f.undo(author: .me)
        #expect(try f.exercise(id: squat.id)?.isMainLift == true)
    }

    @Test func anExerciseNotMarkedIsNot() throws {
        let f = try Forge.inMemory()
        let curl = try f.putExercise(ExerciseInput(name: "Curl"), author: .me)
        #expect(try f.exercise(id: curl.id)?.isMainLift == nil)
    }
}
