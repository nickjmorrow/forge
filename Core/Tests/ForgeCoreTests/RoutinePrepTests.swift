import Foundation
import Testing
@testable import ForgeCore

@Suite struct RoutinePrepTests {
    private func forge() throws -> (Forge, Guide) {
        let f = try Forge.inMemory()
        for name in ["Hip Circles", "Squat (Barbell)", "Easy Walk"] {
            try f.putExercise(ExerciseInput(name: name), author: .me)
        }
        let g = try f.putGuide(GuideInput(title: "Warm-up", sections: []), author: .me)
        return (f, g)
    }

    private func legDay(_ g: Guide, id: String? = nil) -> RoutineInput {
        RoutineInput(id: id, title: "Leg Day", exercises: [
            BlockInput(exercise: "Hip Circles", sets: [SetInput(durationSeconds: 180)], phase: "before"),
            BlockInput(exercise: "Squat (Barbell)", sets: [SetInput(weightKg: 60, reps: 8)]),
            BlockInput(exercise: "Easy Walk", sets: [SetInput(durationSeconds: 600)], phase: "after"),
        ], before: RoutinePrep(steps: [PrepStep(text: " Warm-up, 3 min ", guideID: g.id), PrepStep(text: "Ramp sets on the first lift")],
                               note: "Save long stretches for after"),
        after: RoutinePrep(steps: [PrepStep(text: "Easy walk")]))
    }

    @Test func sectionsAndPhasesAreSavedAndReadBack() throws {
        let (f, g) = try forge()
        let r = try f.putRoutine(legDay(g), author: .me)
        let saved = try #require(try f.routine(id: r.id))
        #expect(saved.exercises.map(\.phase) == [.before, nil, .after])
        #expect(saved.before?.steps.first == PrepStep(text: "Warm-up, 3 min", guideID: g.id))
        #expect(saved.before?.note == "Save long stretches for after")
        #expect(saved.after?.steps.map(\.text) == ["Easy walk"])
    }

    @Test func leftOutKeepsAndEmptyClears() throws {
        let (f, g) = try forge()
        let r = try f.putRoutine(legDay(g), author: .me)
        var again = legDay(g, id: r.id)
        again.before = nil
        again.after = RoutinePrep(steps: [])
        try f.putRoutine(again, author: .claude)
        let saved = try #require(try f.routine(id: r.id))
        #expect(saved.before?.steps.count == 2)
        #expect(saved.after == nil)
    }

    @Test func badSectionsAreRefused() throws {
        let (f, g) = try forge()
        var blank = legDay(g)
        blank.before = RoutinePrep(steps: [PrepStep(text: "  ")])
        #expect(throws: ForgeError.self) { try f.putRoutine(blank, author: .me) }
        var missingGuide = legDay(g)
        missingGuide.before = RoutinePrep(steps: [PrepStep(text: "Warm-up", guideID: "nope")])
        #expect(throws: ForgeError.self) { try f.putRoutine(missingGuide, author: .me) }
        var badPhase = legDay(g)
        badPhase.exercises?[0].phase = "during"
        #expect(throws: ForgeError.self) { try f.putRoutine(badPhase, author: .me) }
    }

    @Test func aWorkoutKeepsItsExercisesPhases() throws {
        let (f, _) = try forge()
        let w = try f.putWorkout(WorkoutInput(title: "Leg Day", startedAt: "2026-12-07T17:00:00Z", exercises: [
            BlockInput(exercise: "Hip Circles", sets: [SetInput(durationSeconds: 180)], phase: "before"),
            BlockInput(exercise: "Squat (Barbell)", sets: [SetInput(weightKg: 60, reps: 8)]),
        ]), author: .me)
        #expect(try f.workout(id: w.id)?.exercises.map(\.phase) == [.before, nil])
        #expect(try f.workouts().first?.exercises.map(\.phase) == [.before, nil])   // the batched reader too
    }

    @Test func aRoutineFromAnOlderCopyReadsWithNoSections() throws {
        let json = #"{"id":"r","title":"Leg Day","position":0,"exercises":[{"exerciseID":"e","restSeconds":0,"sets":[]}],"createdAt":1,"updatedAt":1}"#
        let r = try JSONDecoder().decode(Routine.self, from: Data(json.utf8))
        #expect(r.before == nil && r.after == nil && r.exercises.first?.phase == nil)
    }
}
