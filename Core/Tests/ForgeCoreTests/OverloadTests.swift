import Foundation
import Testing
@testable import ForgeCore

@Suite struct OverloadTests {
    static let day: Int64 = 86_400_000
    static let now: Int64 = 1_000 * day
    static let step = 2.5

    /// A session `daysAgo` before now with working sets of (kg, reps).
    static func session(_ daysAgo: Int64, _ sets: [(Double, Int)], offDay: Bool = false, extra: [SetEntry] = []) -> ExerciseSession {
        ExerciseSession(workoutID: UUID().uuidString, startedAt: now - daysAgo * day,
                        sets: extra + sets.map { SetEntry(weightKg: $0.0, reps: $0.1, completed: true) }, offDay: offDay)
    }

    static func target(_ history: [ExerciseSession], range: ClosedRange<Int>? = 8...12, tracking: TrackingType = .weightReps) -> Overload.Target? {
        Overload.target(history: history, range: range, tracking: tracking, stepKg: step, now: now)
    }

    @Test func repsClimbUntilEverySetReachesTheTop() throws {
        let t = try #require(Self.target([Self.session(3, [(60, 10), (60, 9), (60, 8)])]))
        #expect(t.change == .addReps)
        #expect(t.sets == [SetTarget(weightKg: 60, reps: 11), SetTarget(weightKg: 60, reps: 10), SetTarget(weightKg: 60, reps: 9)])
        #expect(t.reason.contains("One more rep"))
    }

    @Test func theWeightStepsUpOnceEverySetIsAtTheTop() throws {
        let t = try #require(Self.target([Self.session(3, [(60, 12), (60, 12), (60, 12)])]))
        #expect(t.change == .stepUp)
        #expect(t.sets.allSatisfy { $0 == SetTarget(weightKg: 62.5, reps: 8) })
        #expect(t.reason == "Step up in weight today: every set reached 12 reps last time.")
    }

    @Test func aTougherDayHoldsTheSameNumbers() throws {
        let t = try #require(Self.target([Self.session(3, [(60, 8), (60, 7), (60, 6)]), Self.session(7, [(60, 11), (60, 10), (60, 10)])]))
        #expect(t.change == .same)
        #expect(t.sets == [SetTarget(weightKg: 60, reps: 8), SetTarget(weightKg: 60, reps: 7), SetTarget(weightKg: 60, reps: 6)])
    }

    @Test func threeFlatSessionsTakeASmallStepBack() throws {
        let flat = [(60.0, 9), (60.0, 9), (60.0, 8)]
        let t = try #require(Self.target([Self.session(3, flat), Self.session(7, flat), Self.session(11, flat)]))
        #expect(t.change == .easeBack)
        #expect(t.sets.map(\.weightKg) == [55, 55, 55])
        #expect(t.sets.map(\.reps) == [9, 9, 8])
        #expect(!t.reason.lowercased().contains("fail") && !t.reason.lowercased().contains("behind"))
    }

    @Test func twoFlatSessionsStillClimb() throws {
        let flat = [(60.0, 9), (60.0, 9)]
        #expect(try #require(Self.target([Self.session(3, flat), Self.session(7, flat)])).change == .addReps)
    }

    @Test func aBreakRepeatsThenEasesBack() throws {
        let three = try #require(Self.target([Self.session(25, [(60, 10), (60, 10)])]))
        #expect(three.change == .same)
        #expect(three.reason == "Same as last time: it's your first time in 3 weeks.")
        let seven = try #require(Self.target([Self.session(50, [(60, 10), (60, 10)])]))
        #expect(seven.change == .easeBack)
        #expect(seven.sets.map(\.weightKg) == [55, 55])
    }

    @Test func noHistoryOrNoRangeMeansNoTarget() {
        #expect(Self.target([]) == nil)
        #expect(Self.target([Self.session(3, [(60, 10)])], range: nil) == nil)
        #expect(Self.target([Self.session(3, [(60, 10)], offDay: true)]) == nil)
        #expect(Self.target([Self.session(3, [(60, 10)])], tracking: .duration) == nil)
    }

    @Test func rampAndWarmUpSetsAreLeftOut() throws {
        let ramps = [SetEntry(type: .warmup, weightKg: 30, reps: 8, completed: true, rampPercent: 0.5),
                     SetEntry(type: .warmup, weightKg: 20, reps: 12, completed: true)]
        let t = try #require(Self.target([Self.session(3, [(60, 12), (60, 12)], extra: ramps)]))
        #expect(t.change == .stepUp)
        #expect(t.sets.count == 2)
    }

    @Test func bodyweightAddsARepUpToTheTop() throws {
        let reps: (Int...) -> ExerciseSession = { counts in
            ExerciseSession(workoutID: "w", startedAt: Self.now - 2 * Self.day, sets: counts.map { SetEntry(reps: $0, completed: true) }, offDay: false)
        }
        let climb = try #require(Self.target([reps(12, 10)], range: 10...20, tracking: .repsOnly))
        #expect(climb.sets == [SetTarget(reps: 13), SetTarget(reps: 11)])
        let top = try #require(Self.target([reps(20)], range: 10...20, tracking: .repsOnly))
        #expect(top.change == .same && top.sets == [SetTarget(reps: 20)])
    }

    @Test func theStepIsLearnedFromHistory() {
        let lb5 = 2.27
        #expect(Overload.learnedStep([[40, 40 + lb5, 40 + 2 * lb5], [20, 20 + lb5, 20 + 2 * lb5 + 2 * lb5]]) == lb5)
        #expect(Overload.learnedStep([[40, 45]]) == nil)
        #expect(Overload.step(block: 1, learned: 2, fallback: 3) == 1)
        #expect(Overload.step(block: nil, learned: nil, fallback: 3) == 3)
    }

    @Test func hitsAreCountedPerExercise() {
        let target = SetTarget(weightKg: 60, reps: 10)
        #expect(Overload.hit(target, SetEntry(weightKg: 60, reps: 10, completed: true)))
        #expect(!Overload.hit(target, SetEntry(weightKg: 60, reps: 9, completed: true)))
        #expect(!Overload.hit(target, SetEntry(weightKg: 60, reps: 10, completed: false)))
        let done = ExerciseBlock(exerciseID: "a", sets: [SetEntry(weightKg: 60, reps: 10, completed: true, target: target)])
        let short = ExerciseBlock(exerciseID: "b", sets: [SetEntry(weightKg: 60, reps: 8, completed: true, target: target)])
        let none = ExerciseBlock(exerciseID: "c", sets: [SetEntry(weightKg: 60, reps: 8, completed: true)])
        #expect(Overload.tally([done, short, none]) == (1, 2))
    }

    @Test func targetsAndStepsAreStored() throws {
        let forge = try Forge.inMemory()
        try forge.perform([.putExercise(Exercise(id: "bench", name: "Bench"))], author: .me)
        let set = SetEntry(weightKg: 60, reps: 10, completed: true, target: SetTarget(weightKg: 60, reps: 11))
        let w = Workout(title: "W", startedAt: 1, endedAt: 2, exercises: [ExerciseBlock(exerciseID: "bench", sets: [set], stepKg: 1.25)])
        try forge.perform([.putWorkout(w)], author: .me)
        let back = try #require(try forge.workout(id: w.id))
        #expect(back.exercises[0].sets[0].target == SetTarget(weightKg: 60, reps: 11))
        #expect(back.exercises[0].stepKg == 1.25)
    }
}
