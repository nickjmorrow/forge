import ForgeCore
import Foundation
import Testing
@testable import ForgeUI

@MainActor private func model(draft: DraftStore? = nil) throws -> AppModel {
    AppModel(forge: try Forge.inMemory(), draftStore: draft, defaults: UserDefaults(suiteName: "forge-test-\(UUID().uuidString)")!)
}

private final class Flag: @unchecked Sendable { var raised = false }

/// Whether `action` would make a screen that reads what `read` reads redraw.
@MainActor func redraws(_ read: @escaping () -> Void, after action: () async throws -> Void) async rethrows -> Bool {
    let flag = Flag()
    withObservationTracking(read) { flag.raised = true }
    try await action()
    return flag.raised
}

/// Numbers calls from any thread.
final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func next() -> Int { lock.withLock { count += 1; return count } }
}

/// Holds a background read until the test lets it go, without blocking a thread.
final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var read = false, isReleased = false
    private var waiting: CheckedContinuation<Void, Never>?
    var hasRead: Bool { lock.withLock { read } }
    func readDone() { lock.withLock { read = true } }
    func waitForRelease() async {
        await withCheckedContinuation { c in
            let now = lock.withLock { isReleased ? true : { waiting = c; return false }() }
            if now { c.resume() }
        }
    }
    func release() {
        let c = lock.withLock { isReleased = true; defer { waiting = nil }; return waiting }
        c?.resume()
    }
}

@MainActor @Suite struct AppModelTests {
    @Test func reloadPicksUpChangesMadeThroughTheDatabase() async throws {
        let m = try model()
        #expect(m.exercises.isEmpty)
        try m.forge.perform([.putExercise(Exercise(id: "e", name: "Squat"))], author: .claude)
        await m.reload()
        #expect(m.exercises.map(\.name) == ["Squat"])
        #expect(m.name(for: "e") == "Squat")
        #expect(m.name(for: "gone") == "Deleted exercise")
    }

    private func guide(_ id: String, _ title: String, position: Int = 0) -> Guide {
        Guide(id: id, title: title, position: position, sections: [GuideSection(title: "Arms", steps: [GuideStep(name: "Wrist circles")])], createdAt: 1, updatedAt: 1)
    }

    @Test func savingAGuideReloadsItTrimmed() async throws {
        let m = try model()
        #expect(await m.saveGuide(Guide(id: "g", title: "  Warm-up ", notes: " ", sections: [GuideSection(title: "A", steps: [GuideStep(name: " One ", cue: "")])])))
        #expect(m.guides.map(\.title) == ["Warm-up"])
        #expect(m.guides[0].notes == nil && m.guides[0].sections[0].steps == [GuideStep(name: "One")])
        #expect(m.lastError == nil)
    }

    @Test func savingAGuideWithABlankTitleOrStepSetsLastErrorAndSavesNothing() async throws {
        let m = try model()
        #expect(await m.saveGuide(Guide(id: "g", title: " ")) == false)
        #expect(m.lastError == "a guide needs a title")
        #expect(await m.saveGuide(Guide(id: "g", title: "Ok", sections: [GuideSection(steps: [GuideStep(name: "")])])) == false)
        #expect(m.guides.isEmpty)
    }

    @Test func duplicateGuideAppendsACopy() async throws {
        let m = try model()
        await m.saveGuide(guide("g", "Warm-up"))
        await m.duplicateGuide(id: "g")
        #expect(m.guides.map(\.title) == ["Warm-up", "Warm-up copy"])
        #expect(m.guides[1].id != "g" && m.guides[1].position == 1 && m.guides[1].sections == m.guides[0].sections)
    }

    @Test func deleteAndReorderGuides() async throws {
        let m = try model()
        await m.saveGuide(guide("a", "A", position: 0)); await m.saveGuide(guide("b", "B", position: 1)); await m.saveGuide(guide("c", "C", position: 2))
        await m.reorderGuides(["c", "a", "b"])
        #expect(m.guides.map(\.id) == ["c", "a", "b"])
        await m.deleteGuide(id: "a")
        #expect(m.guides.map(\.id) == ["c", "b"])
    }

    @Test func aGuideSavedElsewhereAppearsOnReload() async throws {
        let m = try model()
        try m.forge.perform([.putGuide(guide("g", "From Claude"))], author: .claude)
        await m.reload()
        #expect(m.guides.map(\.title) == ["From Claude"])
    }

    @Test func starterLibraryHasUniqueNamesMusclesAndLoadsOnce() async throws {
        let names = StarterLibrary.exercises.map(\.name)
        #expect(names.count >= 40 && Set(names).count == names.count)
        #expect(StarterLibrary.exercises.allSatisfy { $0.primaryMuscle != nil })
        let m = try model()
        await m.addStarterLibrary()
        let first = m.exercises.count
        await m.addStarterLibrary()
        #expect(first == names.count && m.exercises.count == first)
    }

    @Test func unitDefaultsToPoundsAndIsRemembered() throws {
        let defaults = UserDefaults(suiteName: "forge-test-\(UUID().uuidString)")!
        let m = AppModel(forge: try Forge.inMemory(), draftStore: nil, defaults: defaults)
        #expect(m.unit == .lb)
        m.unit = .kg
        #expect(AppModel(forge: try Forge.inMemory(), draftStore: nil, defaults: defaults).unit == .kg)
    }

    @Test func finishingAWorkoutSavesItAndRefreshesHistory() async throws {
        let m = try model()
        try m.forge.perform([.putExercise(Exercise(id: "e", name: "Squat"))], author: .me)
        await m.reload()
        m.startWorkout(routine: nil)
        let s = try #require(m.session)
        s.addExercise("e")
        s.update(exercise: 0, set: 0) { $0.weightKg = 100; $0.reps = 5 }
        s.toggleComplete(exercise: 0, set: 0)
        let summary = try await m.finishWorkout()
        #expect(m.session == nil && m.lastSummary == summary)
        #expect(m.workouts.count == 1)
    }

    @Test func aForgottenWorkoutsEndCanBeMovedBackButNotBeforeItStarted() async throws {
        let m = try model()
        try m.forge.perform([.putWorkout(Workout(id: "w", title: "Legs", startedAt: 1_000_000, endedAt: 90_000_000))], author: .me)
        await m.reload()
        await m.setWorkoutEnd(id: "w", to: Date(timeIntervalSince1970: 4_600))
        #expect(m.workouts.first?.endedAt == 4_600_000)
        await m.setWorkoutEnd(id: "w", to: Date(timeIntervalSince1970: 0))
        #expect(m.workouts.first?.endedAt == 1_000_000)
    }

    @Test func startingAWorkoutDoesNotReReadTheDatabase() async throws {
        let m = try model()
        try m.forge.perform([.putExercise(Exercise(id: "e", name: "Squat"))], author: .me)
        await m.reload()
        try m.forge.perform([.putExercise(Exercise(id: "f", name: "Bench"))], author: .claude)   // not yet picked up
        m.startWorkout(routine: nil)
        #expect(m.session != nil)
        #expect(m.exercises.map(\.id) == ["e"])          // the tap that starts a workout skips the full reload
    }

    /// A reload that read before an action but finishes after it must not put the old lists back over the new ones.
    @Test func anOlderReloadFinishingLateNeverOverwritesANewerOne() async throws {
        let m = try model()
        await m.saveRoutine(Routine(id: "r", title: "Before"))
        let gate = Gate()
        m.readSnapshot = { forge in
            let snapshot = try AppModel.Snapshot.read(forge)   // reads "Before"
            gate.readDone()
            await gate.waitForRelease()                         // and is held until the newer reload has been shown
            return snapshot
        }
        let late = Task { await m.reload() }
        while !gate.hasRead { await Task.yield() }
        m.readSnapshot = { try AppModel.Snapshot.read($0) }
        await m.saveRoutine(Routine(id: "r", title: "After"))
        #expect(m.routines.map(\.title) == ["After"])           // the action's own change shows when it returns
        gate.release()
        await late.value
        #expect(m.routines.map(\.title) == ["After"])           // the late, older read was dropped
    }

    /// Two quick taps on a check circle: the second reads the first one's result, so it takes the mark away again
    /// instead of marking it twice. The first shows before its reload, so the circle fills on the tap.
    @Test func twoQuickTapsOnACheckCircleUndoEachOther() async throws {
        let m = try model()
        await m.saveGuide(Guide(id: "g", title: "Mobility", sections: [GuideSection(steps: [GuideStep(name: "One")])]))
        let first = Task { await m.toggleGuideDone("g") }
        let second = Task { await m.toggleGuideDone("g") }
        await first.value
        await second.value
        #expect(!m.isGuideDone("g"))
        #expect(try m.forge.guideDays().isEmpty)
    }

    /// A reload already reading when a check circle is tapped can't empty the circle again when it lands, even if it
    /// finishes before the tap's own reload.
    @Test func aReloadThatReadBeforeAWriteIsNeverShown() async throws {
        let m = try model()
        await m.saveGuide(Guide(id: "g", title: "Mobility", sections: [GuideSection(steps: [GuideStep(name: "One")])]))
        let early = Gate(), own = Gate()
        let calls = Counter()
        m.readSnapshot = { forge in
            let gate = calls.next() == 1 ? early : own
            let snapshot = try AppModel.Snapshot.read(forge)
            gate.readDone()
            await gate.waitForRelease()
            return snapshot
        }
        let before = Task { await m.reload() }                    // reads "not done"
        while !early.hasRead { await Task.yield() }
        let tap = Task { await m.toggleGuideDone("g") }           // writes, shows the mark, then reloads
        while !own.hasRead { await Task.yield() }
        #expect(m.isGuideDone("g"))                               // filled on the tap
        early.release()
        await before.value                                        // the older read lands first
        #expect(m.isGuideDone("g"))                               // and is dropped: no flash back to empty
        own.release()
        await tap.value
        #expect(m.isGuideDone("g"))
    }

    /// A dragged row stays where it was dropped as soon as the move returns, and a second drag starts from there.
    @Test func twoQuickDragsBothLand() async throws {
        let m = try model()
        for (i, t) in ["A", "B", "C"].enumerated() { await m.saveRoutine(Routine(id: t, title: t, position: i)) }
        let first = Task { await m.moveRoutines(in: ["A", "B", "C"], from: [0], to: 3) }    // A to the end
        await Task.yield()
        #expect(m.routines.map(\.id) == ["B", "C", "A"])
        let second = Task { await m.moveRoutines(in: m.routines.map(\.id), from: [0], to: 2) }   // B after C
        await first.value; await second.value
        #expect(m.routines.map(\.id) == ["C", "B", "A"])
        #expect(try m.forge.routines().map(\.id) == ["C", "B", "A"])
    }

    /// Reloading reassigns every list; screens must only redraw for the lists whose contents changed.
    @Test func aChangeRedrawsOnlyTheScreensShowingWhatChanged() async throws {
        let m = try model()
        try m.forge.perform([.putExercise(Exercise(id: "e", name: "Squat"))], author: .me)
        await m.reload()
        let library = await redraws({ _ = (m.workouts, m.exercises, m.bodyweights) }) { await m.saveRoutine(Routine(id: "r", title: "Legs")) }
        #expect(!library)
        let routines = await redraws({ _ = m.routines }) { await m.saveRoutine(Routine(id: "r", title: "Legs and more")) }
        #expect(routines)
        #expect(m.routines.map(\.title) == ["Legs and more"])
    }

    @Test func anInterruptedWorkoutIsRestoredOnLaunch() throws {
        let url = URL(fileURLWithPath: NSTemporaryDirectory() + "draft-\(UUID().uuidString).json")
        let first = try model(draft: FileDraftStore(url: url))
        first.startWorkout(routine: nil)
        first.session?.addExercise("anything")
        first.flushWorkoutDraft()                                   // what the app does when it goes to the background
        let second = AppModel(forge: first.forge, draftStore: FileDraftStore(url: url), defaults: UserDefaults(suiteName: "forge-test-\(UUID().uuidString)")!)
        #expect(second.session?.workout.exercises.map(\.exerciseID) == ["anything"])
        second.discardWorkout()
        #expect(second.session == nil)
    }

    @Test func applyingARoutineUpdateRewritesTheRoutine() async throws {
        let m = try model()
        let routine = Routine(id: "r", title: "Push", exercises: [ExerciseBlock(exerciseID: "e", sets: [SetEntry(weightKg: 50, reps: 5)])])
        try m.forge.perform([.putExercise(Exercise(id: "e", name: "Press")), .putRoutine(routine)], author: .me)
        await m.reload()
        var updated = routine
        updated.exercises[0].sets[0].weightKg = 55
        await m.saveRoutine(updated)
        #expect(m.routines.first?.exercises[0].sets[0].weightKg == 55)
    }

    @Test func deletingAnExerciseWithHistoryReportsInsteadOfDeleting() async throws {
        let m = try model()
        let block = ExerciseBlock(exerciseID: "e", sets: [SetEntry(weightKg: 1, reps: 1, completed: true)])
        try m.forge.perform([.putExercise(Exercise(id: "e", name: "X")), .putWorkout(Workout(id: "w", title: "w", startedAt: 1, exercises: [block]))], author: .me)
        await m.reload()
        await #expect(throws: ForgeError.self) { try await m.deleteExercise(id: "e", mergeInto: nil, force: false) }
        #expect(m.exercises.count == 1)
        try await m.deleteExercise(id: "e", mergeInto: nil, force: true)
        #expect(m.exercises.isEmpty)
    }

    @Test func routineOrderCanBeChanged() async throws {
        let m = try model()
        try m.forge.perform([.putRoutine(Routine(id: "a", title: "A", position: 0)), .putRoutine(Routine(id: "b", title: "B", position: 1))], author: .me)
        await m.reload()
        await m.reorderRoutines(["b", "a"])
        #expect(m.routines.map(\.id) == ["b", "a"])
    }

    @Test func externalWritesAreDetectedByThePoller() async throws {
        let path = NSTemporaryDirectory() + "forge-app-\(UUID().uuidString)/forge.sqlite"
        let m = AppModel(forge: try Forge.open(path: path, device: "app"), draftStore: nil, defaults: UserDefaults(suiteName: "forge-test-\(UUID().uuidString)")!)
        m.startWatching(interval: 0.05)
        let cli = try Forge.open(path: path, device: "cli")
        try cli.perform([.putExercise(Exercise(name: "From the CLI"))], author: .claude)
        for _ in 0..<40 where m.exercises.isEmpty { try await Task.sleep(nanoseconds: 50_000_000) }
        #expect(m.exercises.map(\.name) == ["From the CLI"])
        m.stopWatching()
    }

    @Test func everyInstallGetsItsOwnSyncDeviceName() throws {
        let one = try AppModel.open(path: NSTemporaryDirectory() + "forge-install-\(UUID().uuidString)/forge.sqlite")
        let two = try AppModel.open(path: NSTemporaryDirectory() + "forge-install-\(UUID().uuidString)/forge.sqlite")
        #expect(one.forge.device != two.forge.device)
        #expect(!one.forge.device.isEmpty)
    }

    @Test func starterExercisesHaveTheSameIdsOnEveryDevice() async throws {
        let a = try model(), b = try model()
        await a.addStarterLibrary(); await b.addStarterLibrary()
        #expect(Set(a.exercises.map(\.id)) == Set(b.exercises.map(\.id)))
        #expect(a.exercises.count == StarterLibrary.exercises.count)
    }
}

@MainActor @Suite struct AppModelBasicsTests {
    @Test func bodyweightIsStoredInKilogramsListedAndDeletable() async throws {
        let m = try model()
        let day = Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 20, hour: 9))!
        await m.addBodyweight(on: day, value: 165)                         // pounds, the default unit
        #expect(m.bodyweights.count == 1)
        #expect(m.bodyweights[0].date == "2026-10-20" && abs(m.bodyweights[0].kg - 74.8427) < 0.001)
        await m.deleteBodyweight(date: "2026-10-20")
        #expect(m.bodyweights.isEmpty)
    }

    @Test func aRoutineCanBeDuplicated() async throws {
        let m = try model()
        let routine = Routine(id: "r", title: "Push", position: 0, exercises: [ExerciseBlock(exerciseID: "e", restSeconds: 90, sets: [SetEntry(weightKg: 50, reps: 8)])])
        try m.forge.perform([.putExercise(Exercise(id: "e", name: "Press")), .putRoutine(routine)], author: .me)
        await m.reload()
        await m.duplicateRoutine(id: "r")
        #expect(m.routines.count == 2)
        let copy = try #require(m.routines.first { $0.id != "r" })
        #expect(copy.title == "Push copy" && copy.exercises == routine.exercises && copy.position == 1)
    }

    @Test func aFinishedWorkoutCanBecomeARoutine() async throws {
        let m = try model()
        let w = Workout(id: "w", title: "Leg day", startedAt: 1000, exercises: [
            ExerciseBlock(exerciseID: "e", notes: "slow", restSeconds: 120, sets: [SetEntry(weightKg: 100, reps: 5, completed: true), SetEntry(type: .warmup, weightKg: 40, reps: 10, completed: true)])])
        try m.forge.perform([.putWorkout(w)], author: .me)
        await m.reload()
        let routine = try #require(await m.saveWorkoutAsRoutine(id: "w"))
        #expect(routine.title == "Leg day" && m.routines.contains { $0.id == routine.id })
        #expect(routine.exercises[0].sets.count == 2 && routine.exercises[0].sets.allSatisfy { !$0.completed })
        #expect(routine.exercises[0].sets[0].weightKg == 100 && routine.exercises[0].restSeconds == 120 && routine.exercises[0].notes == "slow")
    }

    @Test func theDefaultRestTimeIsRememberedAndUsed() async throws {
        let defaults = UserDefaults(suiteName: "forge-test-\(UUID().uuidString)")!
        let m = AppModel(forge: try Forge.inMemory(), draftStore: nil, defaults: defaults)
        #expect(m.defaultRestSeconds == 90)
        m.defaultRestSeconds = 120
        #expect(AppModel(forge: try Forge.inMemory(), draftStore: nil, defaults: defaults).defaultRestSeconds == 120)
        try m.forge.perform([.putExercise(Exercise(id: "e", name: "Squat"))], author: .me)
        await m.reload()
        m.startWorkout(routine: nil)
        m.session?.addExercise("e")
        #expect(m.session?.workout.exercises[0].restSeconds == 120)
    }

    @Test func changesCanBeReviewedAndClaudesLastOneUndone() async throws {
        let m = try model()
        try m.forge.perform([.putRoutine(Routine(id: "mine", title: "Mine"))], author: .me)
        try m.forge.perform([.putRoutine(Routine(id: "theirs", title: "Claude's"))], author: .claude)
        await m.reload()
        #expect(m.recentChanges().first?.author == .claude)
        #expect(m.recentChanges().count == 2)
        let result = await m.undoClaudeLastChange()
        #expect(result.undone == 1)
        #expect(m.routines.map(\.id) == ["mine"])
        #expect(m.recentChanges().first?.undone == true || m.recentChanges().count == 3)
    }

    @Test func theWholeDatabaseCanBeExported() throws {
        let m = try model()
        try m.forge.perform([.putRoutine(Routine(id: "r", title: "Pull day"))], author: .me)
        let text = String(decoding: try m.exportData(), as: UTF8.self)
        #expect(text.contains("Pull day") && text.contains("\"version\""))
    }
}

@Suite @MainActor struct TodayTests {
    @Test func aRoutineDoneTodayIsMarkedInPlaceAndASwapJoinsToday() async throws {
        let m = try model()
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        let monday = c.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 18))!
        let legs = Routine(id: "legs", title: "Legs", position: 0, kind: .strength, days: [1])
        let back = Routine(id: "back", title: "Back", position: 1, kind: .strength, days: [3])
        await m.saveRoutine(legs)
        await m.saveRoutine(back)
        let start = Int64(monday.timeIntervalSince1970 * 1000)
        #expect(m.today(now: monday, calendar: c).routines.map(\.id) == ["legs"])
        // Back done on a Legs day: Back joins Today marked done; Legs stays, unmarked. Nothing else is said.
        await m.saveWorkout(Workout(title: "Back", startedAt: start, endedAt: start + 60000, routineID: "back", kind: .strength))
        let today = m.today(now: monday, calendar: c)
        #expect(today.routines.map(\.id) == ["legs", "back"])
        #expect(today.doneIDs == ["back"])
        #expect(!today.otherWorkoutDone)
        // An empty workout from no routine shows only as something done today.
        await m.saveWorkout(Workout(title: "Quick", startedAt: start, endedAt: start + 60000, kind: .strength))
        #expect(m.today(now: monday, calendar: c).otherWorkoutDone)
    }

    private func friday() -> (Date, Calendar) {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return (c.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 18))!, c)
    }

    @Test func todayRunsMobilityStrengthBodyweightCardioFlexibilityAndNamesEachUnderItsKind() async throws {
        let m = try model()
        let (day, c) = friday()
        await m.saveGuide(Guide(id: "flex", title: "Hips", position: 0, sections: [GuideSection(steps: [GuideStep(name: "Pigeon")])], kind: .flexibility))
        await m.saveGuide(Guide(id: "mob", title: "Mobility", position: 1, sections: [GuideSection(steps: [GuideStep(name: "Cat-cow")])]))
        await m.saveRoutine(Routine(id: "run", title: "Easy Run", position: 0, kind: .cardio, days: [5]))
        await m.saveRoutine(Routine(id: "daily", title: "Daily", position: 1, exercises: [ExerciseBlock(exerciseID: "pushup")], kind: .bodyweight))
        await m.saveRoutine(Routine(id: "legs", title: "Lower A", position: 2, kind: .strength, days: [5]))
        let today = m.today(now: day, calendar: c)
        #expect(today.items.map(\.label) == ["Mobility", "Strength: Lower A", "Bodyweight", "Flexibility: Hips"])
        #expect(!today.allDone)
        // An open workout offers the day's mobility at its start, and nothing else there.
        #expect(m.startGuides(now: day, calendar: c).map(\.id) == ["mob"])
        // A cardio day lists the run between bodyweight and flexibility.
        let saturday = c.date(byAdding: .day, value: 1, to: day)!
        #expect(m.today(now: saturday, calendar: c).items.map(\.label) == ["Mobility", "Bodyweight", "Cardio: Easy Run", "Flexibility: Hips"])
    }

    @Test func aBodyweightListIsDueOnItsDaysAndDoneOnceEveryExerciseHasItsThreeSets() async throws {
        let m = try model()
        let (day, c) = friday()
        let daily = Routine(id: "daily", title: "Daily", exercises: [ExerciseBlock(exerciseID: "pushup"), ExerciseBlock(exerciseID: "plank")], kind: .bodyweight, days: [5])
        await m.saveRoutine(daily)
        #expect(m.today(now: day, calendar: c).items.map(\.id) == ["daily"])
        #expect(m.alsoToday(now: day, calendar: c).map(\.id) == ["daily"])   // an open workout offers it too, as a row that opens it
        #expect(m.today(now: c.date(byAdding: .day, value: 1, to: day)!, calendar: c).items.isEmpty)
        #expect(daily.dailySummary == "2 moves · 3 sets each · ~6 min")     // three sets of each, unless the list plans more
        for _ in 0..<3 { try m.forge.logBodyweightSet(routine: daily, exerciseID: "pushup", set: SetEntry(reps: 10), now: day, calendar: c, author: .me) }
        for _ in 0..<2 { try m.forge.logBodyweightSet(routine: daily, exerciseID: "plank", set: SetEntry(durationSeconds: 30), now: day, calendar: c, author: .me) }
        await m.reload()
        #expect(!m.today(now: day, calendar: c).allDone)                    // one exercise is a set short
        try m.forge.logBodyweightSet(routine: daily, exerciseID: "plank", set: SetEntry(durationSeconds: 30), now: day, calendar: c, author: .me)
        await m.reload()
        #expect(m.today(now: day, calendar: c).allDone)
    }

    @Test func keepTheOldOrderPutsTheRoutineBackAsItWasBeforeTheWorkout() async throws {
        let m = try model()
        try m.forge.perform([.putExercise(Exercise(id: "a", name: "Squat")), .putExercise(Exercise(id: "b", name: "Lunge"))], author: .me)
        let set = [SetEntry(weightKg: 20, reps: 5)]
        await m.saveRoutine(Routine(id: "r", title: "Lower A", exercises: [ExerciseBlock(exerciseID: "a", sets: set), ExerciseBlock(exerciseID: "b", sets: set)]))
        m.startWorkout(routine: m.routines.first { $0.id == "r" })
        let s = try #require(m.session)
        s.toggleComplete(exercise: 1, set: 0)
        s.toggleComplete(exercise: 0, set: 0)
        #expect(try await m.finishWorkout().orderBefore == ["a", "b"])
        #expect(m.routines.first { $0.id == "r" }?.exercises.map(\.exerciseID) == ["b", "a"])
        await m.keepOldOrder()
        #expect(m.routines.first { $0.id == "r" }?.exercises.map(\.exerciseID) == ["a", "b"])
        #expect(m.lastSummary?.orderBefore == nil)                           // the offer is spent
        #expect(m.workouts.count == 1)                                       // the workout itself stays saved
    }

    @Test func theWarmUpOpensUnfoldedUntilItIsDoneToday() async throws {
        let m = try model()
        let warmUp = Guide(id: "warm", title: "Warm-up", position: 0, sections: [GuideSection(title: "", steps: [GuideStep(name: "Arm Circles")])])
        #expect(await m.saveGuide(warmUp))
        #expect(m.opensUnfolded(warmUp))
        await m.toggleGuideDone("warm")
        #expect(!m.opensUnfolded(warmUp))
        await m.toggleGuideDone("warm")
        #expect(m.opensUnfolded(warmUp))
    }

    /// Dragging the exercises of an open workout and closing it can keep the new order on the routine, with or without
    /// a set ticked, and no workout is recorded.
    @Test func closingAfterAReorderCanKeepTheOrderOnTheRoutineAndRecordsNoWorkout() async throws {
        let m = try model()
        let blocks = ["squat", "pushup", "plank"].map { ExerciseBlock(exerciseID: $0, sets: [SetEntry(reps: 5)]) }
        await m.saveRoutine(Routine(id: "r", title: "Lower A", exercises: blocks, fixedOrder: true))
        m.startWorkout(routine: m.routines.first { $0.id == "r" })
        #expect(m.session?.routineInDraggedOrder() == nil)                        // nothing moved, nothing to keep
        m.session?.moveExercise(from: 2, to: 0)
        #expect(m.session?.routineInDraggedOrder()?.exercises.map(\.exerciseID) == ["plank", "squat", "pushup"])
        m.discardWorkout()                                                       // left without keeping: the routine is as it was
        #expect(m.routines.first { $0.id == "r" }?.exercises.map(\.exerciseID) == ["squat", "pushup", "plank"])

        m.startWorkout(routine: m.routines.first { $0.id == "r" })
        m.session?.moveExercise(from: 2, to: 0)
        await m.discardWorkoutKeepingOrder()                                     // nothing ticked
        #expect(m.session == nil && m.workouts.isEmpty)
        #expect(m.routines.first { $0.id == "r" }?.exercises.map(\.exerciseID) == ["plank", "squat", "pushup"])

        m.startWorkout(routine: m.routines.first { $0.id == "r" })
        m.session?.moveExercise(from: 0, to: 2)
        m.session?.toggleComplete(exercise: 0, set: 0, now: Date())               // a set ticked: still no workout, the order kept
        m.session?.addExercise("lunge")                                          // added for the day: not part of the order kept
        await m.discardWorkoutKeepingOrder()
        #expect(m.session == nil && m.workouts.isEmpty)
        #expect(m.routines.first { $0.id == "r" }?.exercises.map(\.exerciseID) == ["squat", "pushup", "plank"])
    }

    @Test func aGoalListsTheRoutinesAndMovesTaggedWithIt() async throws {
        let m = try model()
        await m.saveGoal(GoalInput(id: "g", name: "Stronger Core", icon: "figure.core.training"))
        await m.saveRoutine(Routine(id: "daily", title: "Daily", exercises: [ExerciseBlock(exerciseID: "pushup"), ExerciseBlock(exerciseID: "plank", goals: ["g"])], kind: .bodyweight))
        #expect(await m.saveGuide(Guide(id: "mob", title: "Mobility", position: 0, sections: [GuideSection(title: "", steps: [GuideStep(name: "Dead Bug", goals: ["g"]), GuideStep(name: "Arm Circles")])])))
        let goal = try #require(m.goals.first)
        let uses = m.uses(of: goal)
        #expect(uses.map(\.id) == ["daily", "mob"])
        #expect(uses.map { $0.moves.map(\.name) } == [[m.name(for: "plank")], ["Dead Bug"]])
        #expect(m.summary(of: uses) == "2 moves in 2 routines")
        #expect(m.summary(of: []) == "Nothing tagged yet")
    }

    /// From a goal, each move carries what its detail page shows: which exercise or step it is, how to do it, and the
    /// goal's own line about it once one is written. With no line there is none: nothing is made up.
    @Test func aMoveUnderAGoalOpensWithItsCueAndTheGoalsLineAboutIt() async throws {
        let m = try model()
        await m.saveGoal(GoalInput(id: "g", name: "Stronger Core", icon: "figure.core.training"))
        try m.forge.perform([.putExercise(Exercise(id: "plank", name: "Plank"))], author: .me)
        await m.saveGoal(GoalInput(id: "other", name: "Balance"))
        await m.saveRoutine(Routine(id: "daily", title: "Daily", exercises: [ExerciseBlock(exerciseID: "plank", notes: "Ribs down", goals: ["g", "other"])], kind: .bodyweight))
        await m.saveRoutine(Routine(id: "legs", title: "Legs", exercises: [ExerciseBlock(exerciseID: "plank", goals: ["g"])]))
        let figure = Figure(duration: 2, parts: [.init(kind: .line, points: ["a", "b"])], frames: [.init(points: ["a": [10, 10], "b": [90, 90]])])
        #expect(await m.saveGuide(Guide(id: "mob", title: "Mobility", position: 0, sections: [GuideSection(title: "", steps: [GuideStep(name: "Dead Bug", cue: "Slow", figure: figure, goals: ["g"])])])))

        var moves = m.uses(of: try #require(m.goals.first { $0.id == "g" })).flatMap(\.moves)
        #expect(moves.map(\.exerciseID) == ["plank", "plank", nil] && moves.map(\.cue) == ["Ribs down", nil, "Slow"])
        #expect(moves[2].figure == figure && moves.allSatisfy { $0.goalNote == nil })
        #expect(Set(moves.map(\.id)).count == 3)   // each row opens its own page

        // The line is written once per move and goal: it shows wherever the exercise is used, and only under that goal.
        await m.saveGoal(GoalInput(id: "g", moveNotes: [moves[0].key: " Holds the trunk still under load. ", moves[2].key: "Teaches the ribs to stay down."]))
        #expect(m.lastError == nil)
        moves = m.uses(of: try #require(m.goals.first { $0.id == "g" })).flatMap(\.moves)
        #expect(moves.map(\.goalNote) == ["Holds the trunk still under load.", "Holds the trunk still under load.", "Teaches the ribs to stay down."])
        #expect(m.uses(of: try #require(m.goals.first { $0.id == "other" })).flatMap(\.moves).map(\.goalNote) == [nil])
        #expect(m.goals.first { $0.id == "g" }?.name == "Stronger Core")   // saving a line leaves the rest of the goal alone

        await m.saveGoal(GoalInput(id: "g", moveNotes: [moves[0].key: ""]))   // cleared
        #expect(m.uses(of: try #require(m.goals.first { $0.id == "g" })).flatMap(\.moves).map(\.goalNote) == [nil, nil, "Teaches the ribs to stay down."])
    }

    /// Different cardio linked as alternatives (cycling beside running) is one "Cardio" entry until one is done; then
    /// the entry is that one. An unlinked cardio keeps its own entry.
    @Test func linkedCardioIsOneEntryUntilOneIsDone() async throws {
        let m = try model()
        let (day, c) = friday()
        await m.saveRoutine(Routine(id: "legs", title: "Lower A", position: 0, kind: .strength, days: [1]))
        await m.saveRoutine(Routine(id: "out", title: "Run (Outdoor)", position: 1, kind: .cardio, place: .outdoor))
        await m.saveRoutine(Routine(id: "in", title: "Run (Indoor)", position: 2, kind: .cardio, place: .indoor, alternatives: ["out"]))
        await m.saveRoutine(Routine(id: "bike", title: "Cycling", position: 3, kind: .cardio, alternatives: ["out", "in"]))
        await m.saveRoutine(Routine(id: "swim", title: "Swim", position: 4, kind: .cardio))
        let run = try #require(m.routines.first { $0.id == "out" }), bike = try #require(m.routines.first { $0.id == "bike" })
        #expect(m.today(now: day, calendar: c).items.map(\.label) == ["Cardio", "Cardio: Swim"])
        #expect(m.cardioChoices(run).map(\.id) == ["out", "bike"])
        #expect(m.cardioSummary(run, doneIDs: []) == "Run or Cycling · ~30 min")
        // In an open workout on a strength day the foot of the screen offers the same one entry.
        let monday = try #require(c.date(byAdding: .day, value: 3, to: day))
        #expect(m.alsoToday(now: monday, calendar: c).map(\.label) == ["Cardio", "Cardio: Swim"])
        await m.toggleCardioDone(bike, on: day)
        #expect(m.today(now: day, calendar: c).items.map(\.label) == ["Cardio: Cycling", "Cardio: Swim"])
        #expect(m.today(now: day, calendar: c).items.first?.isDone == true)
        #expect(m.cardioSummary(bike, doneIDs: ["bike"]) == "~30 min")
    }

    /// A tick with no session still counts as the last cardio done, so it is the one chosen next time; and the
    /// widget's session for today reads as the one done.
    @Test func aTickedCardioIsTheLastOneDoneAndNamesTheWidgetsSession() async throws {
        let m = try model()
        let (day, c) = friday()
        await m.saveRoutine(Routine(id: "legs", title: "Lower A", position: 0, kind: .strength, days: [1]))
        await m.saveRoutine(Routine(id: "out", title: "Run (Outdoor)", position: 1, kind: .cardio, place: .outdoor))
        await m.saveRoutine(Routine(id: "in", title: "Run (Indoor)", position: 2, kind: .cardio, place: .indoor, alternatives: ["out"]))
        await m.saveRoutine(Routine(id: "bike", title: "Cycling", position: 3, kind: .cardio, alternatives: ["out", "in"]))
        let run = try #require(m.routines.first { $0.id == "out" }), bike = try #require(m.routines.first { $0.id == "bike" })
        let choices = m.cardioChoices(run)
        #expect(m.lastCardio(among: choices) == nil)
        let weekday = AppModel.weekday(of: day, calendar: c)
        #expect(m.routinesWidgetSnapshot(now: day, calendar: c).sessions[weekday]?.title == "Cardio")
        await m.toggleCardioDone(bike, on: day)
        #expect(m.lastCardio(among: choices)?.id == "bike")
        #expect(m.routinesWidgetSnapshot(now: day, calendar: c).sessions[weekday]?.title == "Cardio: Cycling")
    }

    /// A guide that a routine's own steps name is read from inside that routine: it is not among the day's entries,
    /// so an open workout neither offers it at the start a second time nor lists it at its foot.
    @Test func aGuideARoutinesStepsNameIsNotOfferedAgain() async throws {
        let m = try model()
        let (day, c) = friday()
        await m.saveGuide(Guide(id: "mob", title: "Mobility", position: 0, sections: [GuideSection(steps: [GuideStep(name: "Cat-cow")])]))
        await m.saveRoutine(Routine(id: "legs", title: "Lower A", position: 0,
                                    before: RoutinePrep(steps: [PrepStep(text: "Mobility", guideID: "mob")]), kind: .strength, days: [5]))
        #expect(m.startGuides(now: day, calendar: c).isEmpty)
        #expect(!m.alsoToday(now: day, calendar: c).contains { $0.id == "mob" })
    }

    /// An indoor and an outdoor version of one cardio are one entry under their shared name; a tick on either is the entry done.
    @Test func cardioVersionsShowAsOneEntryAndATickOnEitherIsTheEntryDone() async throws {
        let m = try model()
        let (day, c) = friday()
        await m.saveRoutine(Routine(id: "legs", title: "Lower A", position: 0, kind: .strength, days: [1]))
        await m.saveRoutine(Routine(id: "out", title: "Run (Outdoor)", position: 1, kind: .cardio, place: .outdoor))
        await m.saveRoutine(Routine(id: "in", title: "Run (Indoor)", position: 2, kind: .cardio, place: .indoor, alternatives: ["out"]))
        #expect(m.today(now: day, calendar: c).items.map(\.id) == ["out"])
        #expect(m.today(now: day, calendar: c).items.map(\.label) == ["Cardio: Run"])
        #expect(m.alsoToday(now: day, calendar: c).map(\.id) == ["out"])
        #expect(m.cardioMember(of: m.routines.first { $0.id == "out" }!, place: .indoor).id == "in")
        await m.toggleCardioDone(m.routines.first { $0.id == "in" }!, on: day)
        #expect(m.isCardioDone(m.routines.first { $0.id == "out" }!, on: day))
        let today = m.today(now: day, calendar: c)
        #expect(today.items.map(\.id) == ["in"])
        #expect(today.allDone)                      // the slot is filled, so the day is done
        #expect(m.alsoToday(now: day, calendar: c).map(\.id) == ["in"])
        #expect(m.routinesWidgetSnapshot(now: day, calendar: c).sessions[5]?.alternatives == ["in"])
        await m.toggleCardioDone(m.routines.first { $0.id == "out" }!, on: day)     // unticked from the one entry, whichever version holds the tick
        #expect(m.today(now: day, calendar: c).items.map(\.id) == ["out"])
        #expect(!m.today(now: day, calendar: c).allDone)
    }

    @Test func tickingAnotherRoutineFromAnOpenWorkoutCountsOnThePillAndLeavesTheWorkoutRunning() async throws {
        let m = try model()
        try m.forge.perform([.putExercise(Exercise(id: "squat", name: "Squat"))], author: .me)
        await m.saveRoutine(Routine(id: "legs", title: "Lower A", position: 0, exercises: [ExerciseBlock(exerciseID: "squat", sets: [SetEntry(weightKg: 20, reps: 5)])]))
        await m.saveRoutine(Routine(id: "run", title: "Easy Run", position: 1, kind: .cardio, place: .outdoor))
        m.startWorkout(routine: m.routines.first { $0.id == "legs" })
        let open = try #require(m.session)
        let started = open.workout.startedAt
        let before = m.alsoToday()
        #expect(before.map(\.id).contains("run") && AlsoTodayPill.count(before) == "0/\(before.count)")
        await m.toggleCardioDone(m.routines.first { $0.id == "run" }!)
        #expect(AlsoTodayPill.count(m.alsoToday()) == "1/\(before.count)")
        #expect(m.session === open && open.workout.startedAt == started && open.workout.endedAt == nil)   // the workout's clock runs on
        #expect(m.cardio == nil)
        m.discardWorkout()
    }
}
