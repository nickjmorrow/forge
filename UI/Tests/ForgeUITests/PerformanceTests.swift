import ForgeCore
import Foundation
import Testing
@testable import ForgeUI

/// Timings with a few years of data. The bounds are generous guards against regressions, not targets.
@MainActor @Suite(.serialized) struct PerformanceTests {
    static func bigDatabase(workouts: Int = 1500, into forge: Forge? = nil) throws -> Forge {
        let f = try forge ?? Forge.inMemory()
        var ops: [Op] = (0..<60).map { .putExercise(Exercise(id: "e\($0)", name: "Exercise \($0)", primaryMuscle: ["chest", "lats", "quadriceps"][$0 % 3])) }
        for w in 0..<workouts {
            let blocks = (0..<5).map { b in
                ExerciseBlock(exerciseID: "e\((w + b * 7) % 60)", restSeconds: 90,
                              sets: (0..<4).map { SetEntry(weightKg: Double(40 + $0 * 5), reps: 8, completed: true) })
            }
            ops.append(.putWorkout(Workout(id: "w\(w)", title: "Workout \(w)", startedAt: Int64(1_700_000_000_000 + w * 86_400_000), endedAt: nil, exercises: blocks)))
        }
        try f.perform(ops, author: .importer)
        return f
    }

    private func time(_ label: String, _ body: () throws -> Void) rethrows -> Double {
        let start = ContinuousClock.now
        try body()
        let elapsed = ContinuousClock.now - start
        let ms = Double(elapsed.components.attoseconds) / 1e15 + Double(elapsed.components.seconds) * 1000
        print("PERF \(label): \(String(format: "%.0f", ms)) ms")
        return ms
    }

    @Test func loadingAThousandWorkouts() throws {
        let f = try Self.bigDatabase()
        let ms = try time("forge.workouts(limit: 1000)") { _ = try f.workouts(limit: 1000) }
        #expect(ms < 2000)
    }

    @Test func reloadingTheWholeAppModel() async throws {
        let f = try Self.bigDatabase()
        let m = AppModel(forge: f, draftStore: nil, defaults: UserDefaults(suiteName: "perf-\(UUID().uuidString)")!)
        let start = ContinuousClock.now
        await m.reload()
        let ms = Double(AppModel.milliseconds(since: start))
        #expect(ms < 2000)
    }

    /// A measurement, not a check: how long a full reload takes as history grows, now read off the main thread, and how
    /// much main-thread time one ordinary action (checking off a routine) costs: its write plus showing the result.
    /// Run on purpose with FORGE_PERF=1; best of five each.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FORGE_PERF"] != nil))
    func reloadAndActionTimings() async throws {
        for count in [1000, 5000] {
            let f = try Self.bigDatabase(workouts: count)
            try f.perform([.putGuide(Guide(id: "g", title: "Mobility", sections: [GuideSection(steps: [GuideStep(name: "step")])]))], author: .me)
            let m = AppModel(forge: f, draftStore: nil, defaults: UserDefaults(suiteName: "perf-\(UUID().uuidString)")!)
            var whole: [Int64] = [], main: [Int64] = []
            for _ in 0..<5 {
                let start = ContinuousClock.now
                await m.toggleGuideDone("g")
                whole.append(AppModel.milliseconds(since: start))
                main.append(m.lastWriteMilliseconds + m.lastShowMilliseconds)
            }
            print("PERF \(count) workouts: action until its change shows \(whole.min()!) ms, of which on the main thread \(main.min()!) ms")
        }
        // On a file, as in the app: a tap's write while a reload (the watcher's, sync's, an earlier tap's) is still reading.
        let path = NSTemporaryDirectory() + "forge-perf-\(UUID().uuidString)/forge.sqlite"
        let f = try Self.bigDatabase(workouts: 1000, into: Forge.open(path: path, device: "perf"))
        try f.perform([.putGuide(Guide(id: "g", title: "Mobility", sections: [GuideSection(steps: [GuideStep(name: "step")])]))], author: .me)
        let m = AppModel(forge: f, draftStore: nil, defaults: UserDefaults(suiteName: "perf-\(UUID().uuidString)")!)
        var writes: [Int64] = []
        for _ in 0..<5 {
            let reading = Task { await m.reload() }
            try await Task.sleep(for: .milliseconds(5))   // the reload is reading now
            await m.toggleGuideDone("g")
            writes.append(m.lastWriteMilliseconds)
            await reading.value
        }
        print("PERF file, 1000 workouts: a tap's write on the main thread while a reload reads \(writes.min()!)–\(writes.max()!) ms")
    }

    @Test func typingIntoAWorkoutWritesTheDraftEveryTime() throws {
        let f = try Self.bigDatabase(workouts: 5)
        final class CountingStore: DraftStore, @unchecked Sendable {
            var saves = 0
            func save(_: WorkoutDraft) { saves += 1; Thread.sleep(forTimeInterval: 0.002) }   // a draft write costs a couple of ms
            func load() -> WorkoutDraft? { nil }
            func clear() {}
        }
        let store = CountingStore()
        let routine = Routine(id: "r", title: "R", exercises: (0..<5).map { ExerciseBlock(exerciseID: "e\($0)", sets: (0..<4).map { _ in SetEntry(weightKg: 50, reps: 8) }) })
        let s = try WorkoutSession.start(routine: routine, forge: f, store: store)
        store.saves = 0
        let ms = time("200 keystrokes in a workout") { for i in 0..<200 { s.update(exercise: i % 5, set: i % 4) { $0.reps = i % 15 } } }
        print("PERF draft writes during 200 keystrokes: \(store.saves)")
        #expect(ms < 5000)
    }
}
