import Foundation
import Testing
@testable import ForgeCore

@Suite struct KindsTests {
    @Test func suggestedKindReadsTheTitleThenTheExercises() {
        #expect(RoutineKind.suggested(title: "Leg Day", tracking: [.weightReps]) == .strength)
        #expect(RoutineKind.suggested(title: "Cardio: Easy Run", tracking: []) == .cardio)
        #expect(RoutineKind.suggested(title: "Saturday", tracking: [.distanceDuration]) == .cardio)
        #expect(RoutineKind.suggested(title: "Daily Bodyweight (4 min)", tracking: [.repsOnly]) == .bodyweight)
        #expect(RoutineKind.suggested(title: "Mixed", tracking: [.distance, .weightReps]) == .strength)
        #expect(RoutineKind.suggested(title: "Barbell Rows", tracking: [.weightReps]) == .strength)
        #expect(RoutineKind.suggested(title: "Walking Lunges", tracking: [.weightReps]) == .strength)
        #expect(RoutineKind.suggested(title: "Morning run", tracking: []) == .cardio)
    }

    @Test func kindAndPlaceAreSavedAndKeptWhenLeftOut() throws {
        let f = try Forge.inMemory()
        try f.putExercise(ExerciseInput(name: "Treadmill"), author: .me)
        let r = try f.putRoutine(RoutineInput(title: "Intervals", exercises: [BlockInput(exercise: "Treadmill", sets: [SetInput(reps: 1)])], kind: "cardio"),
                                 author: .me)
        #expect(try f.routine(id: r.id)?.kind == .cardio)
        let again = try f.putRoutine(RoutineInput(id: r.id, title: "Intervals", exercises: []), author: .me)
        #expect(again.kind == .cardio)
        #expect(throws: ForgeError.self) { try f.putRoutine(RoutineInput(title: "X", kind: "yoga"), author: .me) }

        let w = try f.putWorkout(WorkoutInput(title: "Intervals", startedAt: "2026-01-05T17:00:00Z", routineID: r.id, place: "indoor"), author: .me)
        let saved = try #require(try f.workout(id: w.id))
        #expect(saved.kind == .cardio)
        #expect(saved.place == .indoor)
        let kept = try f.putWorkout(WorkoutInput(id: w.id, title: "Intervals", startedAt: "2026-01-05T17:00:00Z"), author: .me)
        #expect(kept.kind == .cardio && kept.place == .indoor)
    }

    @Test func aRunKeepsItsRouteThroughSavingAndEditing() throws {
        let f = try Forge.inMemory()
        let route = [TrackPoint(latitude: 0, longitude: 0, at: 0), TrackPoint(latitude: 0.001, longitude: 0, at: 30000, resumed: true)]
        let run = Workout(title: "Run", startedAt: 0, endedAt: 60000, kind: .cardio, place: .outdoor, route: route)
        try f.perform([.putWorkout(run)], author: .me)
        #expect(try f.workout(id: run.id)?.route == route)
        let edited = try f.putWorkout(WorkoutInput(id: run.id, title: "Morning run", startedAt: "1970-01-01T00:00:00Z"), author: .me)
        #expect(edited.route == route && edited.title == "Morning run")
        #expect(try f.workout(id: Workout(title: "Lift", startedAt: 0).id)?.route == nil)
    }

    @Test func oldWorkoutsGetTheirKindFromTheirRoutineOrExercises() {
        let tracking: (String) -> TrackingType? = { ["run": .distanceDuration, "squat": .weightReps][$0] }
        let run = Workout(title: "Run", startedAt: 0, exercises: [ExerciseBlock(exerciseID: "run")])
        let mixed = Workout(title: "Legs", startedAt: 0, exercises: [ExerciseBlock(exerciseID: "squat"), ExerciseBlock(exerciseID: "run")])
        #expect(run.shownKind(routine: nil, tracking: tracking) == .cardio)
        #expect(mixed.shownKind(routine: nil, tracking: tracking) == .strength)
        let bw = Routine(title: "Daily Bodyweight", kind: .bodyweight)
        #expect(mixed.shownKind(routine: bw, tracking: tracking) == .bodyweight)
    }

    @Test func bodyweightSetsCollectIntoOneLogPerDay() throws {
        let f = try Forge.inMemory()
        for name in ["Push Up", "Squat (Bodyweight)"] { try f.putExercise(ExerciseInput(name: name), author: .me) }
        let r = try f.putRoutine(RoutineInput(title: "Bodyweight", exercises: [BlockInput(exercise: "Push Up"), BlockInput(exercise: "Squat (Bodyweight)")],
                                              kind: "bodyweight"), author: .me)
        let push = r.exercises[0].exerciseID, squat = r.exercises[1].exerciseID
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let morning = try #require(cal.date(from: DateComponents(year: 2026, month: 3, day: 2, hour: 8)))
        let evening = try #require(cal.date(from: DateComponents(year: 2026, month: 3, day: 2, hour: 21)))
        let nextDay = try #require(cal.date(from: DateComponents(year: 2026, month: 3, day: 3, hour: 7)))

        try f.logBodyweightSet(routine: r, exerciseID: squat, set: SetEntry(reps: 20), now: morning, calendar: cal, author: .me)
        try f.logBodyweightSet(routine: r, exerciseID: push, set: SetEntry(reps: 25), now: morning, calendar: cal, author: .me)
        let day = try f.logBodyweightSet(routine: r, exerciseID: push, set: SetEntry(reps: 32), now: evening, calendar: cal, author: .me)
        #expect(day.exercises.map(\.exerciseID) == [push, squat])   // the routine's order
        #expect(day.exercises[0].sets.map(\.reps) == [25, 32])
        #expect(day.kind == .bodyweight && day.endedAt != nil)

        let tomorrow = try f.logBodyweightSet(routine: r, exerciseID: push, set: SetEntry(reps: 10), now: nextDay, calendar: cal, author: .me)
        #expect(tomorrow.id != day.id)
        #expect(tomorrow.exercises.map { $0.sets.count } == [1])

        let all = try f.workouts(limit: 10)
        #expect(Forge.bestSets(exerciseIDs: [push, squat], in: all)[push]?.reps == 32)
        #expect(Forge.bodyweightDay(routineID: r.id, in: all, on: evening, calendar: cal)?.id == day.id)

        try f.removeBodyweightSet(workoutID: tomorrow.id, exerciseID: push, at: 0, author: .me)
        #expect(try f.workout(id: tomorrow.id) == nil)
    }

    @Test func aRoutineKeepsItsPlaceAndWeekdaysAndASessionFromItTakesThePlace() throws {
        let f = try Forge.inMemory()
        try f.putExercise(ExerciseInput(name: "Run"), author: .me)
        let r = try f.putRoutine(RoutineInput(title: "Running (Indoor)", exercises: [BlockInput(exercise: "Run")], kind: "cardio", place: "indoor",
                                              days: [4, 1, 1]), author: .me)
        let saved = try #require(try f.routine(id: r.id))
        #expect(saved.place == .indoor && saved.days == [1, 4])
        let kept = try f.putRoutine(RoutineInput(id: r.id, title: "Running (Indoor)"), author: .me)
        #expect(kept.place == .indoor && kept.days == [1, 4])
        let cleared = try f.putRoutine(RoutineInput(id: r.id, title: "Running (Indoor)", place: "", days: []), author: .me)
        #expect(cleared.place == nil && cleared.days == nil)
        #expect(throws: ForgeError.self) { try f.putRoutine(RoutineInput(title: "X", days: [0]), author: .me) }
        #expect(throws: ForgeError.self) { try f.putRoutine(RoutineInput(title: "X", place: "moon"), author: .me) }

        try f.putRoutine(RoutineInput(id: r.id, title: "Running (Indoor)", place: "indoor"), author: .me)
        let w = try f.putWorkout(WorkoutInput(title: "Run", startedAt: "2026-01-05T17:00:00Z", routineID: r.id), author: .me)
        #expect(w.kind == .cardio && w.place == .indoor)
    }
}
