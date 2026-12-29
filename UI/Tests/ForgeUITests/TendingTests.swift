import ForgeCore
import Foundation
import Testing
@testable import ForgeUI

private func tend(_ status: WorkoutTend.Status, _ playlists: [WorkoutTend.Playlist] = []) -> WorkoutTend {
    WorkoutTend(workoutID: "", status: status, playlists: playlists)
}

private let running = tend(.running, [.init(playlistID: "p1", name: "Gym Mix", status: .running)])
private let done = tend(.done, [.init(playlistID: "p1", name: "Gym Mix", status: .done, run: .init(id: "r", summary: TendRun.Summary(cut: 3, added: 4)))])

/// Answers the POST with `started` and each GET with the next of `polls` (the last one repeating).
private actor FakeTending: PlaylistTending {
    enum Call: Equatable { case start(String), status(String), list, tend(String) }
    private(set) var calls: [Call] = []
    private var started: WorkoutTend
    private var polls: [WorkoutTend?]
    private var failure: TendingError?
    private var statusFailures = 0
    private var tendFailure: TendingError?
    private let lists: [TendPlaylist]

    init(started: WorkoutTend = running, polls: [WorkoutTend?] = [done],
         lists: [TendPlaylist] = [TendPlaylist(id: "p1", name: "Gym Mix", tendAfterWorkout: true), TendPlaylist(id: "p2", name: "Quiet")]) {
        self.started = started; self.polls = polls; self.lists = lists
    }

    var starts: [Call] { calls.filter { if case .start = $0 { true } else { false } } }
    func fail(_ error: TendingError?) { failure = error }
    func failNextStatus(times: Int) { statusFailures = times }
    /// Only the Tend Now request itself fails; the playlist list answers.
    func failTendNow(_ error: TendingError?) { tendFailure = error }
    func answer(started: WorkoutTend = running, polls: [WorkoutTend?]) { self.started = started; self.polls = polls }

    private func record(_ call: Call) throws {
        calls.append(call)
        if let failure { throw failure }
    }

    func startTend(workoutID: String) async throws -> WorkoutTend { try record(.start(workoutID)); return started }

    func tendStatus(workoutID: String) async throws -> WorkoutTend? {
        try record(.status(workoutID))
        if statusFailures > 0 { statusFailures -= 1; throw TendingError.unreachable }
        return polls.count > 1 ? polls.removeFirst() : polls.first ?? nil
    }

    func playlists() async throws -> [TendPlaylist] { try record(.list); return lists }

    func tend(playlistID: String, dry _: Bool) async throws -> TendRun {
        try record(.tend(playlistID))
        if let tendFailure { throw tendFailure }
        return TendRun(id: "r", playlistName: "Gym Mix", summary: TendRun.Summary(cut: 3, added: 4))
    }
}

private func defaults() -> UserDefaults { UserDefaults(suiteName: "forge-test-\(UUID().uuidString)")! }

@MainActor private func model(_ tending: FakeTending?, databasePath: String? = nil) async throws -> AppModel {
    let m = AppModel(forge: try Forge.inMemory(), draftStore: nil, defaults: defaults(), databasePath: databasePath, tending: tending)
    try m.forge.perform([.putExercise(Exercise(id: "e", name: "Squat"))], author: .me)
    await m.reload()
    m.tendPollInterval = .zero
    return m
}

@MainActor private func startWorkout(_ m: AppModel) throws {
    m.startWorkout(routine: nil)
    let s = try #require(m.session)
    s.addExercise("e")
    s.update(exercise: 0, set: 0) { $0.weightKg = 100; $0.reps = 5 }
    s.toggleComplete(exercise: 0, set: 0)
}

@MainActor @Suite struct TendingModelTests {
    @Test func finishingAWorkoutStartsOneTendAndAsksUntilItIsDone() async throws {
        let fake = FakeTending(polls: [running, running, done])
        let m = try await model(fake)
        try startWorkout(m)
        let summary = try await m.finishWorkout()
        #expect(m.tendStatus[summary.workoutID] == .working(nil))
        await m.runQueuedTends()
        await m.runQueuedTends()
        let id = summary.workoutID
        #expect(await fake.calls == [.start(id), .status(id), .status(id), .status(id)])
        #expect(m.tendStatus[id] == .done("3 cut · 4 added"))
    }

    @Test func twoRunsAtOnceSendOneTend() async throws {
        let fake = FakeTending()
        let m = try await model(fake)
        m.tendQueue.enqueue("w")
        async let first: Void = m.runQueuedTends()
        async let second: Void = m.runQueuedTends()
        _ = await (first, second)
        #expect(await fake.starts == [.start("w")])
    }

    @Test func noMarkedPlaylistSaysSo() async throws {
        let m = try await model(FakeTending(started: tend(.nothing)))
        m.tendQueue.enqueue("w")
        await m.runQueuedTends()
        #expect(m.tendStatus["w"] == .done("No playlist is marked to tend after a workout"))
    }

    @Test func allSkippedGivesTheReason() async throws {
        let skipped = tend(.done, [.init(playlistID: "p1", name: "Gym Mix", status: .skipped, reason: "tended recently")])
        let m = try await model(FakeTending(started: skipped))
        m.tendQueue.enqueue("w")
        await m.runQueuedTends()
        #expect(m.tendStatus["w"] == .done("tended recently"))   // the server's sentence, as sent
    }

    @Test func aQuestionThatFailsDoesNotEndTheWatch() async throws {
        let fake = FakeTending(polls: [running, done])
        await fake.failNextStatus(times: 2)
        let m = try await model(fake)
        m.tendQueue.enqueue("w")
        await m.runQueuedTends()
        #expect(await fake.calls == [.start("w"), .status("w"), .status("w"), .status("w"), .status("w")])
        #expect(m.tendStatus["w"] == .done("3 cut · 4 added"))
    }

    /// The server answering "nothing known" mid-run (a restart, say) is not the end either.
    @Test func aQuestionWithAnEmptyAnswerDoesNotEndTheWatch() async throws {
        let fake = FakeTending(polls: [nil, nil, running, done])
        let m = try await model(fake)
        m.tendQueue.enqueue("w")
        await m.runQueuedTends()
        #expect(await fake.calls == [.start("w"), .status("w"), .status("w"), .status("w"), .status("w")])
        #expect(m.tendStatus["w"] == .done("3 cut · 4 added"))
    }

    /// The day-old end is reached without the app being reopened, over a status already shown, and however old the workout is.
    @Test func theEndStateLandsWhereverTheQueueIsLookedAt() async throws {
        let fake = FakeTending()
        await fake.fail(.unreachable)
        let m = try await model(fake)
        m.tendQueue.enqueue("w", at: Date().addingTimeInterval(-AppModel.tendMaxAge + 3600))
        await m.runQueuedTends()
        #expect(m.tendStatus["w"] == .waiting)
        m.tendClock = { Date().addingTimeInterval(7200) }   // the day runs out while the app stays open
        await m.runQueuedTends()
        #expect(m.tendStatus["w"] == .failed(AppModel.tendGaveUp))
        #expect(m.tendQueue.entry("w")?.state == .failed(AppModel.tendGaveUp))
        #expect(await fake.starts == [.start("w")])

        m.tendQueue.enqueue("ancient", at: Date().addingTimeInterval(-AppModel.tendMaxAge * 30))
        await m.runQueuedTends()   // no resume: picking the next tend is enough
        #expect(m.tendStatus["ancient"] == .failed(AppModel.tendGaveUp))
        #expect(await fake.starts == [.start("w")])
    }

    @Test func aTendThatKeepsFailingIsAskedForUntilTheWorkoutIsADayOldThenSaidPlainly() async throws {
        let fake = FakeTending()
        await fake.fail(.server(status: 500, message: "boom"))
        let m = try await model(fake)
        m.tendQueue.enqueue("w", at: Date().addingTimeInterval(-3600))
        for _ in 0..<6 { await m.runQueuedTends() }
        #expect(await fake.starts.count == 6)   // never dropped while it is under a day old
        #expect(m.tendStatus["w"] == .failed("The tending server answered with an error (500)"))
        #expect(m.tendQueue.entry("w")?.state == .pending)

        m.tendQueue.enqueue("old", at: Date().addingTimeInterval(-AppModel.tendMaxAge - 60))
        m.resumeTending()
        await m.runQueuedTends()
        #expect(m.tendStatus["old"] == .failed(AppModel.tendGaveUp))
        #expect(await !fake.calls.contains(.start("old")))
    }

    @Test func theWatchAsksEveryThreeSecondsForFiveMinutes() throws {
        let m = AppModel(forge: try Forge.inMemory(), draftStore: nil, defaults: defaults())
        #expect(m.tendPollInterval == .seconds(3) && m.tendDeadline == .seconds(300))
    }

    @Test func nothingHappensWithoutASetup() async throws {
        let fake = FakeTending()
        let m = try await model(fake)
        m.clearTendingConfig()
        try startWorkout(m)
        _ = try await m.finishWorkout()
        await m.runQueuedTends()
        await m.tendNow()
        #expect(!m.tendingConfigured)
        #expect(m.tendStatus.isEmpty && m.tendNowStatus == nil && m.tendQueue.entries.isEmpty)
        #expect(await fake.calls.isEmpty)
        #expect(try await model(nil).tendingConfigured == false)
    }

    @Test func switchingItOffSkipsThatWorkoutOnly() async throws {
        let fake = FakeTending()
        let m = try await model(fake)
        try startWorkout(m)
        m.tendAfterThisWorkout = false
        let summary = try await m.finishWorkout()
        await m.runQueuedTends()
        #expect(m.tendStatus[summary.workoutID] == nil)
        #expect(await fake.calls.isEmpty)
        #expect(m.tendAfterThisWorkout)
        try startWorkout(m)
        #expect(m.tendAfterThisWorkout)
    }

    @Test func theSwitchOutlastsARelaunchMidWorkout() throws {
        let forge = try Forge.inMemory()
        try forge.perform([.putExercise(Exercise(id: "e", name: "Squat"))], author: .me)
        let file = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("forge-draft-\(UUID().uuidString).json")
        let saved = defaults()
        let m = AppModel(forge: forge, draftStore: FileDraftStore(url: file), defaults: saved, tending: FakeTending())
        try startWorkout(m)
        m.tendAfterThisWorkout = false
        m.flushWorkoutDraft()
        let relaunched = AppModel(forge: forge, draftStore: FileDraftStore(url: file), defaults: saved, tending: FakeTending())
        #expect(relaunched.session != nil && !relaunched.tendAfterThisWorkout)
        relaunched.discardWorkout()
        #expect(relaunched.tendAfterThisWorkout)
    }

    @Test func aDiscardedWorkoutSendsNothing() async throws {
        let fake = FakeTending()
        let m = try await model(fake)
        try startWorkout(m)
        m.discardWorkout()
        try startWorkout(m)
        await m.discardWorkoutKeepingOrder()
        await m.runQueuedTends()
        #expect(m.tendQueue.entries.isEmpty && m.tendStatus.isEmpty)
        #expect(await fake.calls.isEmpty)
    }

    @Test func aFailedTendIsAskedForAgainByTheNextResume() async throws {
        let failed = tend(.failed, [.init(playlistID: "p1", name: "Gym Mix", status: .failed, reason: "no access")])
        let fake = FakeTending(started: failed)
        let m = try await model(fake)
        try startWorkout(m)
        let summary = try await m.finishWorkout()
        await m.runQueuedTends()
        let id = summary.workoutID
        #expect(m.tendStatus[id] == .failed("no access"))
        #expect(m.workouts.map(\.id) == [id])
        await fake.answer(started: done, polls: [])
        m.resumeTending()
        await m.runQueuedTends()
        #expect(await fake.starts == [.start(id), .start(id)])
        #expect(m.tendStatus[id] == .done("3 cut · 4 added"))
    }

    @Test func anUnreachableServerIsTriedAgainLater() async throws {
        let fake = FakeTending()
        await fake.fail(.unreachable)
        let m = try await model(fake)
        try startWorkout(m)
        let summary = try await m.finishWorkout()
        await m.runQueuedTends()
        let id = summary.workoutID
        #expect(m.tendStatus[id] == .waiting)
        await fake.fail(nil)
        m.resumeTending()
        await m.runQueuedTends()
        await m.runQueuedTends()
        #expect(await fake.calls == [.start(id), .start(id), .status(id)])   // the first never arrived
        #expect(m.tendStatus[id] == .done("3 cut · 4 added"))
    }

    @Test func aLongTendIsPickedUpLaterWithoutASecondStart() async throws {
        let fake = FakeTending(polls: [running])
        let m = try await model(fake)
        m.tendDeadline = .zero
        m.tendQueue.enqueue("w")
        await m.runQueuedTends()
        #expect(m.tendStatus["w"] == .stillRunning)
        await fake.answer(polls: [done])
        m.resumeTending()
        await m.runQueuedTends()
        #expect(await fake.calls == [.start("w"), .status("w")])
        #expect(m.tendStatus["w"] == .done("3 cut · 4 added"))
    }

    @Test(arguments: [nil, tend(.failed)]) func aStartedTendTheServerLostOrFailedIsStartedAgain(_ answer: WorkoutTend?) async throws {
        let fake = FakeTending(started: done, polls: [answer])
        let m = try await model(fake)
        m.tendQueue.enqueue("w")
        m.tendQueue.update("w") { $0.started = true }
        await m.runQueuedTends()
        #expect(await fake.calls == [.status("w"), .start("w")])
        #expect(m.tendStatus["w"] == .done("3 cut · 4 added"))
    }

    @Test func pollingDoesNotKeepTheModelAlive() async throws {
        let fake = FakeTending(polls: [running])
        var m: AppModel? = try await model(fake)
        m?.tendPollInterval = .milliseconds(5)
        try startWorkout(try #require(m))
        _ = try await m?.finishWorkout()   // returns though the tend never ends
        weak let gone = m
        let drain = m?.tendDrain
        m = nil
        await drain?.value
        #expect(gone == nil)
    }

    @Test func tendNowSendsNoWorkout() async throws {
        let fake = FakeTending()
        let m = try await model(fake)
        await m.tendNow()
        #expect(await fake.calls == [.list, .tend("p1")])
        #expect(m.tendNowStatus == .done("3 cut · 4 added"))
        await fake.fail(.unreachable)
        await m.tendNow()
        #expect(m.tendNowStatus == .failed("Can't reach the tending server"))
    }

    /// Tend Now has no once-only key at the server: when no answer comes it may be running, so it is not sent again.
    @Test func aTendNowWithNoAnswerIsNotOfferedOrSentAgain() async throws {
        let fake = FakeTending()
        await fake.failTendNow(.unanswered)
        let m = try await model(fake)
        await m.tendNow()
        #expect(await fake.calls == [.list, .tend("p1")])   // the tend itself was sent; its answer never came
        #expect(m.tendNowStatus == .unanswered && m.tendNowBusy)
        await fake.failTendNow(nil)
        await m.tendNow()
        await m.tendNow()
        #expect(await fake.calls == [.list, .tend("p1")])
        #expect(m.tendNowStatus == .unanswered)
    }

    @Test func theSetupIsSavedBesideTheDatabaseAndAWaitingTendIsRestored() async throws {
        let dir = NSTemporaryDirectory() + "forge-tend-ui-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let path = dir + "/forge.sqlite"
        let m = try await model(nil, databasePath: path)
        #expect(throws: ForgeError.self) { try m.saveTendingConfig(url: "nonsense", token: "t") }
        try m.saveTendingConfig(url: " https://tend.example ", token: " t ", hostHeader: " ")
        #expect(m.tendingConfigured)
        #expect(TendingConfig.load(besideDatabaseAt: path) == TendingConfig(url: URL(string: "https://tend.example")!, token: "t"))
        m.tendQueue.enqueue("w")
        let fake = FakeTending()
        let relaunched = try await model(fake, databasePath: path)
        relaunched.resumeTending()
        await relaunched.runQueuedTends()
        #expect(relaunched.tendStatus["w"] == .done("3 cut · 4 added"))
        // The result is kept with the workout's id: a later launch shows it again without asking the server.
        let later = try await model(fake, databasePath: path)
        let asked = await fake.calls.count
        later.resumeTending(now: Date().addingTimeInterval(AppModel.tendMaxAge * 30))
        await later.runQueuedTends()
        #expect(later.tendStatus["w"] == .done("3 cut · 4 added"))
        #expect(await fake.calls.count == asked)
        relaunched.clearTendingConfig()
        #expect(TendingConfig.load(besideDatabaseAt: path) == nil && relaunched.tendStatus.isEmpty)
    }
}
