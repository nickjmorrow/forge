import ForgeCore
import Foundation
import Observation
import os
import SharedLog

/// Everything the screens show, plus the actions that change it. Reloads from the database after each action
/// and when another process (the `forge` CLI) changes the file.
@MainActor @Observable
public final class AppModel {
    public let forge: Forge
    public private(set) var exercises: [Exercise] = []
    public private(set) var routines: [Routine] = []
    public private(set) var guides: [Guide] = []
    /// What the training is for; exercises and steps carry their ids.
    public private(set) var goals: [Goal] = []
    /// Every done mark, newest first: a guide, or a cardio routine ticked off without being started.
    public private(set) var guideDays: [GuideDone] = []
    public private(set) var workouts: [Workout] = []
    public private(set) var bodyweights: [BodyweightEntry] = []
    public private(set) var session: WorkoutSession?
    /// A cardio session in progress (started from a cardio routine, no name to type).
    public private(set) var cardio: CardioSession?
    /// The cardio session just ended, shown as its summary until dismissed.
    public var lastCardio: Workout?
    /// Makes the location feed for an outdoor session; nil where there is no GPS (the Mac, tests).
    @ObservationIgnored public var makeLocationFeed: (@MainActor () -> LocationFeed)?
    public var lastSummary: FinishSummary?
    /// The indoor cardio routine whose run is being typed in; nil when none is.
    public var runEntry: Routine?
    public var lastError: String?
    public private(set) var healthEnabled: Bool
    public private(set) var syncStatus = "Not set up"
    /// The whole error behind a failed sync (it can name the hub's address), shown only when asked for.
    public private(set) var syncErrorDetail: String?
    public private(set) var syncing = false
    /// The playlist tending server; nil when none is set up (see Tending.swift).
    var tendingClient: (any PlaylistTending)?
    /// Whether finishing the open workout tends the playlist; on for every new workout.
    public var tendAfterThisWorkout = true { didSet { defaults.set(!tendAfterThisWorkout, forKey: "tendOffThisWorkout") } }
    /// Tends asked for after workouts, by workout id.
    public internal(set) var tendStatus: [String: TendStatus] = [:]
    /// The latest "Tend Now".
    public internal(set) var tendNowStatus: TendStatus?
    public var unit: WeightUnit { didSet { defaults.set(unit.rawValue, forKey: "weightUnit") } }
    /// Rest between sets when an exercise has no rest time of its own.
    public var defaultRestSeconds: Int { didSet { defaults.set(defaultRestSeconds, forKey: "defaultRestSeconds") } }
    /// Whether a workout suggests targets from past sessions (each exercise can also turn them off with "No targets").
    public var targetsOn: Bool { didSet { defaults.set(!targetsOn, forKey: "targetsOff") } }

    // Whether a rest of more than 15 seconds buzzes when 10 seconds are left.

    /// What a suggestion adds and an off day rounds to: the smallest usual jump in the display unit.
    public var weightStepKg: Double { unit == .lb ? Units.kg(fromPounds: 5) : 2.5 }

    @ObservationIgnored private let draftStore: DraftStore?
    @ObservationIgnored private let restAlerts: RestAlerting?
    @ObservationIgnored private let health: HealthService?
    @ObservationIgnored private var healthExport: Task<Void, Never>?
    @ObservationIgnored private var syncTransport: SyncTransport?
    @ObservationIgnored let databasePath: String?
    @ObservationIgnored var tendQueue: TendQueue
    @ObservationIgnored var tendDrain: Task<Void, Never>?
    /// How often a running tend is asked about, and how long before its progress stops being shown; tests shorten both.
    @ObservationIgnored var tendPollInterval: Duration = .seconds(3)
    @ObservationIgnored var tendDeadline: Duration = .seconds(300)
    /// The time a waiting tend's age is measured against; tests move it.
    @ObservationIgnored var tendClock: () -> Date = { Date() }
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var autoSync: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var watcher: Task<Void, Never>?
    @ObservationIgnored private var nameByID: [String: String] = [:]
    @ObservationIgnored private var exerciseByID: [String: Exercise] = [:]

    public init(forge: Forge, draftStore: DraftStore?, defaults: UserDefaults = .standard, restAlerts: RestAlerting? = nil,
                health: HealthService? = nil, databasePath: String? = nil, syncTransport: SyncTransport? = nil,
                tending: (any PlaylistTending)? = nil) {
        self.databasePath = databasePath
        tendingClient = tending ?? databasePath.flatMap { TendingConfig.load(besideDatabaseAt: $0)?.client() }
        tendQueue = TendQueue(file: databasePath.map { TendQueue.file(besideDatabaseAt: $0) })
        self.syncTransport = syncTransport ?? databasePath.flatMap { SyncConfig.load(besideDatabaseAt: $0)?.transport() }
        self.restAlerts = restAlerts
        self.health = health
        healthEnabled = health != nil && defaults.bool(forKey: "healthEnabled")
        self.forge = forge
        self.draftStore = draftStore
        self.defaults = defaults
        unit = WeightUnit(rawValue: defaults.string(forKey: "weightUnit") ?? "") ?? .lb
        let savedRest = defaults.integer(forKey: "defaultRestSeconds")
        defaultRestSeconds = savedRest > 0 ? savedRest : 90
        targetsOn = !defaults.bool(forKey: "targetsOff")
        if let draftStore { session = WorkoutSession.restore(forge: forge, store: draftStore, defaultRestSeconds: defaultRestSeconds, restAlerts: restAlerts, weightStepKg: weightStepKg, targetsOn: targetsOn) }
        // The switch belongs to the open workout, so it outlasts the app being closed mid-workout.
        if session != nil { tendAfterThisWorkout = !defaults.bool(forKey: "tendOffThisWorkout") }
        if self.syncTransport != nil { syncStatus = "Ready" }
        loadNow()
    }

    /// The default database and draft locations (the Mac app shares the file with the `forge` CLI).
    public static func openDefault(restAlerts: RestAlerting? = nil, health: HealthService? = nil) throws -> AppModel {
        let dir = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("Forge", isDirectory: true)
        let path = ProcessInfo.processInfo.environment["FORGE_DB"] ?? dir.appendingPathComponent("forge.sqlite").path
        return try open(path: path, restAlerts: restAlerts, health: health)
    }

    /// Opens (or creates) the database at `path`. A new database is given its own device name, which sync relies on being unique
    /// to each install; an existing one keeps the name it was created with.
    public static func open(path: String, restAlerts: RestAlerting? = nil, health: HealthService? = nil) throws -> AppModel {
        let forge = try Forge.open(path: path, device: "app-" + UUID().uuidString.prefix(8).lowercased())
        let draft = URL(fileURLWithPath: (path as NSString).deletingLastPathComponent).appendingPathComponent("draft.json")
        return AppModel(forge: forge, draftStore: FileDraftStore(url: draft), restAlerts: restAlerts, health: health, databasePath: path)
    }

    /// Everything `reload` reads, taken off the main thread in one go and handed back to be shown.
    struct Snapshot: Sendable {
        var exercises: [Exercise], routines: [Routine], guides: [Guide], goals: [Goal], guideDays: [GuideDone], workouts: [Workout], bodyweights: [BodyweightEntry]

        nonisolated static func read(_ forge: Forge) throws -> Snapshot {
            try Snapshot(exercises: forge.exercises(), routines: forge.routines(), guides: forge.guides(), goals: forge.goals(),
                         guideDays: forge.guideDays(),   // every day, so History can colour any month (one short row per marked day)
                         workouts: forge.workouts(limit: 1000), bodyweights: forge.bodyweights())
        }
    }

    /// Reloads started so far, the newest whose result is on screen, and the first that started after the latest write.
    /// A reload is shown only if it is newer than what's on screen and read after the latest write, so an older read
    /// never puts back what a newer action changed.
    @ObservationIgnored private var reloadsStarted = 0
    @ObservationIgnored private var reloadShown = 0
    @ObservationIgnored private var firstFreshReload = 0
    /// How a reload reads; tests swap in a slow one to race two reloads.
    @ObservationIgnored var readSnapshot: @Sendable (Forge) async throws -> Snapshot = { try Snapshot.read($0) }

    /// Reads everything again off the main thread, then shows it. An action awaits this, so its own change is on screen
    /// by the time it returns.
    public func reload() async {
        reloadsStarted += 1
        let number = reloadsStarted
        let forge = forge, read = readSnapshot
        let start = ContinuousClock.now
        let result: Result<Snapshot, Error> = await Task.detached(priority: .userInitiated) {
            do { return .success(try await read(forge)) } catch { return .failure(error) }
        }.value
        // How long the read took off the main thread; read with `log stream --level debug`.
        AppLog.store.logger.debug("reload \(number, privacy: .public): read in \(Self.milliseconds(since: start), privacy: .public) ms")
        guard number > reloadShown, number >= firstFreshReload else { return }
        show(result, number: number)
    }

    /// The first load, before the first screen draws, so it never opens empty.
    private func loadNow() {
        reloadsStarted += 1
        show(Result { try Snapshot.read(forge) }, number: reloadsStarted)
    }

    /// Runs after each reload is on screen; the iPhone app refreshes its home-screen widget here.
    @ObservationIgnored public var afterShow: (() -> Void)?

    private func show(_ result: Result<Snapshot, Error>, number: Int) {
        let start = ContinuousClock.now
        defer { lastShowMilliseconds = Self.milliseconds(since: start) }
        switch result {
        case let .success(snapshot):
            reloadShown = number
            exercises = snapshot.exercises
            routines = snapshot.routines
            guides = snapshot.guides
            goals = snapshot.goals
            guideDays = snapshot.guideDays
            workouts = snapshot.workouts
            bodyweights = snapshot.bodyweights
            nameByID = Dictionary(exercises.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
            exerciseByID = Dictionary(exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            afterShow?()
        case let .failure(error):
            AppLog.store.failed("reload", error)
            lastError = "\(error)"
        }
    }

    nonisolated static func milliseconds(since start: ContinuousClock.Instant) -> Int64 {
        let elapsed = ContinuousClock.now - start
        return elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000
    }

    /// The exercise with this id (a dictionary lookup, cheap enough to call from every row).
    public func exercise(for id: String) -> Exercise? { exerciseByID[id] }

    public func name(for exerciseID: String) -> String { nameByID[exerciseID] ?? "Deleted exercise" }

    /// Whether the exercise is marked a main lift, which stands out in routines and workouts.
    public func isMainLift(_ exerciseID: String) -> Bool { exerciseByID[exerciseID]?.isMainLift == true }

    /// Writes on the main thread (a single short transaction, kept in tap order), then reloads off it.
    /// `showNow`, when given, puts a saved change on screen at once, before the reload confirms it (a check circle
    /// fills on the tap, and a second quick tap reads the first one's result).
    func act(_ body: () throws -> Void, showNow: (() -> Void)? = nil) async {
        let start = ContinuousClock.now
        do {
            try body()
            showNow?()
        } catch {
            AppLog.store.failed("save", error)
            lastError = (error as? ForgeError)?.message ?? "\(error)"
        }
        firstFreshReload = reloadsStarted + 1   // anything already reading started before this write
        lastWriteMilliseconds = Self.milliseconds(since: start)
        await reload()
    }

    /// Main-thread time of the latest action's write and of showing the latest reload, for the FORGE_PERF measurement.
    @ObservationIgnored var lastWriteMilliseconds: Int64 = 0
    @ObservationIgnored var lastShowMilliseconds: Int64 = 0

    // MARK: kinds

    /// A routine's kind, or the one suggested by its title and exercises.
    public func kind(of routine: Routine) -> RoutineKind { routine.shownKind { self.exerciseByID[$0]?.tracking } }

    /// A workout's kind: its own, its routine's, or worked out from its exercises (for workouts saved before kinds).
    public func kind(of workout: Workout) -> RoutineKind {
        workout.shownKind(routine: workout.routineID.flatMap { id in routines.first { $0.id == id } }) { self.exerciseByID[$0]?.tracking }
    }

    public func routines(_ kind: RoutineKind) -> [Routine] { routines.filter { self.kind(of: $0) == kind } }

    /// The guides listed under Routines: all but the ones a routine's steps open (a workout's warm-up, the bodyweight
    /// how-to), which are read from inside that routine instead of being listed twice.
    public var listedGuides: [Guide] {
        let linked = Set(routines.flatMap { r in [r.before, r.after].compactMap(\.self).flatMap(\.steps).compactMap(\.guideID) })
        return guides.filter { !linked.contains($0.id) }
    }

    // MARK: bodyweight

    /// Today's bodyweight log for the routine (nil before the day's first set).
    public func bodyweightToday(_ routine: Routine, now: Date = Date()) -> Workout? {
        Forge.bodyweightDay(routineID: routine.id, in: workouts, on: now)
    }

    public func logBodyweightSet(routine: Routine, exerciseID: String, set: SetEntry) async {
        await act { try forge.logBodyweightSet(routine: routine, exerciseID: exerciseID, set: set, author: .me) }
        if syncConfigured { syncTask = Task { [weak self] in await self?.syncNow() } }
    }

    public func removeBodyweightSet(workoutID: String, exerciseID: String, at index: Int) async {
        await act { try forge.removeBodyweightSet(workoutID: workoutID, exerciseID: exerciseID, at: index, author: .me) }
    }

    /// The best single set of each of the routine's exercises across everything logged: most reps, or longest hold.
    public func bestSets(_ routine: Routine) -> [String: SetEntry] {
        Forge.bestSets(exerciseIDs: routine.exercises.map(\.exerciseID), in: workouts)
    }

    // MARK: cardio

    /// Opens a cardio routine on its sheet, where indoors or outdoors is chosen: indoors is typed in, in sections, with
    /// nothing timed; outdoors starts a session, timed and tracked. Nothing starts by opening it.
    public func startCardio(_ routine: Routine) { runEntry = routine }

    /// Starts a timed session for this cardio routine, indoors or outdoors as the routine says (outdoors when it doesn't).
    public func startCardioTimer(_ routine: Routine, place chosen: CardioPlace? = nil) {
        guard session == nil, cardio == nil else { return }
        let place = chosen ?? routine.place ?? .outdoor
        cardio = CardioSession(routine: routine, place: place, feed: place == .outdoor ? makeLocationFeed?() : nil)
    }

    /// Ends the session and shows it on the finish screen, where it is saved or discarded.
    public func endCardio() {
        guard let cardio else { return }
        lastCardio = cardio.end()
        self.cardio = nil
    }

    /// Saves a finished session from the finish screen (and to Apple Health when that is on).
    public func saveCardio(_ workout: Workout) async {
        lastCardio = nil
        await act { try forge.perform([.putWorkout(workout)], author: .me) }
        if syncConfigured { syncTask = Task { [weak self] in await self?.syncNow() } }
        if healthEnabled, let health {
            healthExport = Task { [weak self] in
                do { try await health.exportWorkout(workout) } catch { self?.lastError = "Apple Health: \((error as? ForgeError)?.message ?? "\(error)")" }
            }
        }
    }

    /// Today's indoor run from this routine, to open again and add a section to; nil when there is none yet.
    public func runToday(of routine: Routine, now: Date = Date(), calendar: Calendar = .current) -> Workout? {
        workouts.first {
            $0.routineID == routine.id && $0.place == .indoor && $0.endedAt != nil && calendar.isDate(Format.date($0.startedAt), inSameDayAs: now)
        }
    }

    /// Saves a typed-in indoor run: a new one, or today's with its sections replaced. False when nothing was typed.
    /// Only a new run goes to Apple Health; adding a section later does not send it again.
    @discardableResult
    public func saveRun(routine: Routine, sections: [RunSection], now: Date = Date(), calendar: Calendar = .current) async -> Bool {
        let editing = runToday(of: routine, now: now, calendar: calendar)
        guard let run = IndoorRun.workout(routine: routine, sections: sections, editing: editing, now: now) else { return false }
        if editing == nil { await saveCardio(run) } else { await saveWatchRun(run) }
        return true
    }

    /// Saves a run recorded on the Watch and syncs it. The Watch already saved it to Apple Health, so it isn't exported again.
    public func saveWatchRun(_ workout: Workout) async {
        await act { try forge.perform([.putWorkout(workout)], author: .me) }
        if syncConfigured { syncTask = Task { [weak self] in await self?.syncNow() } }
    }

    /// A finished session with its time and distance changed (typed on the finish screen); nil when it has no set to hold them.
    nonisolated static func updatingCardio(_ workout: Workout, seconds: Int?, meters: Double?) -> Workout? {
        guard var set = workout.exercises.first?.sets.first else { return nil }
        set.durationSeconds = seconds
        set.distanceMeters = meters.flatMap { $0 > 0 ? $0.rounded() : nil }
        var updated = workout
        updated.exercises[0].sets[0] = set
        return updated
    }

    // MARK: workout

    /// Starts a workout from a routine (or an empty one); a cardio session says whether it is indoors or outdoors.
    public func startWorkout(routine: Routine?, place: CardioPlace? = nil) {
        guard session == nil else { return }
        // Starting writes only the draft, not the database, so there is nothing to reload: the tap stays instant.
        do {
            session = try WorkoutSession.start(routine: routine, forge: forge, store: draftStore, defaultRestSeconds: defaultRestSeconds, restAlerts: restAlerts,
                                               weightStepKg: weightStepKg, kind: routine.map(kind(of:)), place: place, targetsOn: targetsOn)
            tendAfterThisWorkout = true
            if case .working = tendNowStatus {} else { tendNowStatus = nil }
        } catch {
            AppLog.store.failed("starting a workout from routine", id: routine?.id ?? "none", error)
            lastError = (error as? ForgeError)?.message ?? "\(error)"
        }
    }

    @discardableResult
    public func finishWorkout() async throws -> FinishSummary {
        guard let session else { throw WorkoutSessionError.nothingToSave }
        let summary: FinishSummary
        do { summary = try session.finish() } catch WorkoutSessionError.nothingToSave {
            throw WorkoutSessionError.nothingToSave   // no set done yet: the screen says so, nothing failed
        } catch {
            AppLog.store.failed("finishing workout", id: session.workout.id, error)
            throw error
        }
        self.session = nil
        if tendAfterThisWorkout { askToTend(workoutID: summary.workoutID) }   // queued and started, never waited for
        tendAfterThisWorkout = true
        await reload()
        lastSummary = summary   // after the reload, so the summary opens on the saved workout
        if syncConfigured { syncTask = Task { [weak self] in await self?.syncNow() } }
        if healthEnabled, let health {
            let found: Workout?
            do { found = try forge.workout(id: summary.workoutID) } catch {
                AppLog.store.failed("reading for Apple Health workout", id: summary.workoutID, error)
                return summary
            }
            guard let saved = found else { return summary }
            healthExport = Task { [weak self] in
                do { try await health.exportWorkout(saved) } catch { self?.lastError = "Apple Health: \((error as? ForgeError)?.message ?? "\(error)")" }
            }
        }
        return summary
    }

    /// Puts a routine's exercises back in the order they had before the workout just finished reordered them (the
    /// summary's "Keep the old order"), and clears that from the summary.
    public func keepOldOrder() async {
        guard let summary = lastSummary, let before = summary.orderBefore, var routine = summary.routineUpdate else { return }
        var pool = routine.exercises
        routine.exercises = before.compactMap { id in pool.firstIndex { $0.exerciseID == id }.map { pool.remove(at: $0) } } + pool
        await saveRoutine(routine)
        lastSummary?.orderBefore = nil
        lastSummary?.routineUpdate = routine
    }

    /// Closes the open workout with nothing recorded, first keeping the order its exercises were dragged into on the
    /// routine. Nothing else of the workout is kept.
    public func discardWorkoutKeepingOrder() async {
        if let routine = session?.routineInDraggedOrder() { await act { try forge.perform([.putRoutine(routine)], author: .me) } }
        discardWorkout()
    }

    public func discardWorkout() {
        session?.discard()
        session = nil
        tendAfterThisWorkout = true
    }

    /// Make sure an in-progress workout is safely on disk (the app is going to the background).
    public func flushWorkoutDraft() { session?.flushDraft() }

    public func deleteWorkout(id: String) async { await act { try forge.perform([.deleteWorkout(id: id)], author: .me) } }
    public func saveWorkout(_ w: Workout) async {
        // Shown at once, so an end-time picker reads back what it just set.
        await act {
        try forge.perform([.putWorkout(w)], author: .me)
        } showNow: { [self] in
            if let i = workouts.firstIndex(where: { $0.id == w.id }) { workouts[i] = w }
        }
    }

    /// Moves a saved workout's end time, for one left running after the last set. Clamped so it never ends before it starts.
    public func setWorkoutEnd(id: String, to end: Date) async {
        guard var w = workouts.first(where: { $0.id == id }) else { return }
        w.endedAt = max(w.startedAt, Int64(end.timeIntervalSince1970 * 1000))
        await saveWorkout(w)
    }

    // MARK: library and routines

    /// A copy at the end of the list, named "<title> copy".
    public func duplicateRoutine(id: String) async {
        guard let r = routines.first(where: { $0.id == id }) else { return }
        await saveRoutine(Routine(title: r.title + " copy", folder: r.folder, position: routines.count, exercises: r.exercises))
    }

    /// A new routine from what a workout contained: its exercises, rest times and the sets' weights and reps as the plan.
    @discardableResult
    public func saveWorkoutAsRoutine(id: String) async -> Routine? {
        guard let w = workouts.first(where: { $0.id == id }) else { return nil }
        var blocks = w.exercises
        for i in blocks.indices { for j in blocks[i].sets.indices { blocks[i].sets[j].completed = false } }
        let routine = Routine(title: w.title, position: routines.count, exercises: blocks)
        await saveRoutine(routine)
        return routine
    }

    // MARK: body, changes and export

    private static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    /// Records bodyweight for a day; `value` is in the display unit.
    public func addBodyweight(on date: Date, value: Double) async {
        let day = Self.dayFormat.string(from: date)
        await act { try forge.setBodyweight(date: day, pounds: unit == .lb ? value : nil, kg: unit == .kg ? value : nil, author: .me) }
    }

    public func deleteBodyweight(date: String) async { await act { try forge.deleteBodyweight(date: date, author: .me) } }

    /// The change log, newest first: what was changed, by whom (you, Claude or an import), and whether it was undone.
    public func recentChanges(days: Int = 14) -> [Change] {
        let since = Forge.nowMillis() - Int64(days) * 86_400_000
        return ((try? forge.changes(since: since)) ?? []).reversed()
    }

    /// Undoes Claude's most recent change. A change you edited afterwards is skipped rather than overwritten.
    @discardableResult
    public func undoClaudeLastChange() async -> UndoResult {
        var result = UndoResult(undone: 0, skipped: [])
        await act { result = try forge.undo(author: .claude) }
        return result
    }

    public func exportData() throws -> Data { try forge.exportAll() }

    @discardableResult
    public func addExercise(name: String, equipment: String?, primaryMuscle: String?, tracking: TrackingType = .weightReps) async -> Exercise {
        let e = Exercise(name: name, equipment: equipment, primaryMuscle: primaryMuscle, tracking: tracking)
        await act { try forge.perform([.putExercise(e)], author: .me) }
        return e
    }

    public func saveExercise(_ e: Exercise) async {
        var edited = e
        edited.updatedAt = Forge.nowMillis()
        await act { try forge.perform([.putExercise(edited)], author: .me) }
    }

    public func deleteExercise(id: String, mergeInto: String?, force: Bool) async throws {
        try forge.deleteExercise(id: id, mergeInto: mergeInto, force: force, author: .me)
        await reload()
    }

    public func addStarterLibrary() async {
        let existing = Set(exercises.map { $0.name.lowercased() })
        let ops: [Op] = StarterLibrary.exercises.filter { !existing.contains($0.name.lowercased()) }.map {
            .putExercise(Exercise(id: StableIDs.starterExercise($0.name), name: $0.name, equipment: $0.equipment, primaryMuscle: $0.primaryMuscle, secondaryMuscles: $0.secondary,
                                  tracking: $0.tracking, isCustom: false))
        }
        guard !ops.isEmpty else { return }
        await act { try forge.perform(ops, author: .me) }
    }

    public func saveRoutine(_ r: Routine) async {
        var edited = r
        edited.updatedAt = Forge.nowMillis()
        await act { try forge.perform([.putRoutine(edited)], author: .me) }
    }

    public func deleteRoutine(id: String) async { await act { try forge.perform([.deleteRoutine(id: id)], author: .me) } }
    public func reorderRoutines(_ ids: [String]) async {
        // Shown at once, so a dragged row stays where it was dropped and a second drag starts from the new order.
        await act {
        try forge.reorderRoutines(ids, author: .me)
        } showNow: { [self] in
            routines = Self.ordered(routines, by: ids, id: \.id) { $0.position = $1 }
        }
    }

    /// Moves routines within one group (Strength, say): the group keeps the slots it had among all routines.
    public func moveRoutines(in group: [String], from source: IndexSet, to destination: Int) async {
        var moved = group
        moved.move(fromOffsets: source, toOffset: destination)
        await reorderRoutines(Self.merging(moved, into: routines.map(\.id)))
    }

    /// Moves guides within the listed ones; any not listed keep their places.
    public func moveGuides(in group: [String], from source: IndexSet, to destination: Int) async {
        var moved = group
        moved.move(fromOffsets: source, toOffset: destination)
        await reorderGuides(Self.merging(moved, into: guides.map(\.id)))
    }

    /// `all` with the ids that are in `subset` rewritten, slot by slot, in `subset`'s order.
    nonisolated static func merging(_ subset: [String], into all: [String]) -> [String] {
        let members = Set(subset)
        var next = subset.makeIterator()
        return all.map { members.contains($0) ? (next.next() ?? $0) : $0 }
    }

    // MARK: goals

    /// The goals with these ids, in the goals' own order; an id whose goal was deleted is left out.
    public func goals(_ ids: [String]?) -> [Goal] {
        guard let ids, !ids.isEmpty else { return [] }
        return goals.filter { ids.contains($0.id) }
    }

    public func saveGoal(_ input: GoalInput) async { await act { try forge.putGoal(input, author: .me) } }
    public func deleteGoal(id: String) async { await act { try forge.perform([.deleteGoal(id: id)], author: .me) } }

    // MARK: guides

    /// Saves the guide tidied up (see `Guide.normalized`). Returns false, with `lastError` set, when it has no title or a step has no name.
    @discardableResult
    public func saveGuide(_ g: Guide) async -> Bool {
        var saved = false
        await act {
            var edited = try g.normalized()
            edited.updatedAt = Forge.nowMillis()
            try forge.perform([.putGuide(edited)], author: .me)
            saved = true
        }
        return saved
    }

    /// A copy at the end of the list, named "<title> copy".
    public func duplicateGuide(id: String) async {
        guard let g = guides.first(where: { $0.id == id }) else { return }
        await saveGuide(Guide(title: g.title + " copy", notes: g.notes, position: guides.count, sections: g.sections))
    }

    public func deleteGuide(id: String) async { await act { try forge.perform([.deleteGuide(id: id)], author: .me) } }
    public func reorderGuides(_ ids: [String]) async {
        await act {
        try forge.reorderGuides(ids, author: .me)
        } showNow: { [self] in
            guides = Self.ordered(guides, by: ids, id: \.id) { $0.position = $1 }
        }
    }

    /// `items` in the order of `ids` (any not named keep their place at the end), positions renumbered.
    nonisolated static func ordered<T>(_ items: [T], by ids: [String], id: KeyPath<T, String>, setPosition: (inout T, Int) -> Void) -> [T] {
        let rank = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        var sorted = items.enumerated().sorted { a, b in
            (rank[a.element[keyPath: id]] ?? ids.count + a.offset) < (rank[b.element[keyPath: id]] ?? ids.count + b.offset)
        }.map(\.element)
        for i in sorted.indices { setPosition(&sorted[i], i) }
        return sorted
    }

    // MARK: guide days

    /// Whether a guide inside a workout (the warm-up) starts with its moves showing: yes until it is done today, so they
    /// are on screen without a tap when the workout starts; done, it stays folded.
    public func opensUnfolded(_ guide: Guide, on date: Date = Date()) -> Bool { !isGuideDone(guide.id, on: date) }

    public func isGuideDone(_ id: String, on date: Date = Date()) -> Bool {
        let day = Forge.dayString(date)
        return guideDays.contains { $0.guideID == id && $0.date == day }
    }

    /// One tap marks the guide done today; another takes the mark away.
    public func toggleGuideDone(_ id: String, on date: Date = Date()) async {
        let done = !isGuideDone(id, on: date)
        let day = Forge.dayString(date)
        await act {
        try forge.setGuideDone(guideID: id, date: day, done: done, author: .me)
        } showNow: { [self] in
            guideDays.removeAll { $0.guideID == id && $0.date == day }
            if done { guideDays.insert(GuideDone(guideID: id, date: day), at: 0) }
        }
    }

    // MARK: cardio done without a session

    /// Whether a cardio routine is done on a day: ticked off, or a session from it was finished.
    public func isCardioDone(_ routine: Routine, on date: Date = Date(), calendar: Calendar = .current) -> Bool {
        cardioGroup(routine).contains { isGuideDone($0.id, on: date) || hasFinishedSession(of: $0, on: date, calendar: calendar) }
    }

    /// One tap ticks a cardio routine done today: saved with the time of the tap and nothing else, no session started.
    /// Another tap takes the tick away. A session finished today is not a tick: it stays, and is deleted from History.
    public func toggleCardioDone(_ routine: Routine, on date: Date = Date()) async {
        let group = cardioGroup(routine)
        if let ticked = group.first(where: { isGuideDone($0.id, on: date) }) { await toggleGuideDone(ticked.id, on: date); return }
        guard !group.contains(where: { hasFinishedSession(of: $0, on: date, calendar: .current) }) else { return }
        await toggleGuideDone(routine.id, on: date)
    }

    private func hasFinishedSession(of routine: Routine, on date: Date, calendar: Calendar) -> Bool {
        workouts.contains { $0.routineID == routine.id && $0.endedAt != nil && calendar.isDate(Format.date($0.startedAt), inSameDayAs: date) }
    }

    // MARK: Sync

    public var syncConfigured: Bool { syncTransport != nil }

    /// Sends this device's changes to the hub and applies everyone else's, then refreshes the screens.
    public func syncNow() async {
        guard let transport = syncTransport else { syncStatus = "Not set up: add your hub in Settings."; return }
        guard !syncing else { return }
        syncing = true
        syncStatus = "Syncing…"
        syncErrorDetail = nil
        do {
            let report = try await SyncClient(forge: forge, transport: transport).sync()
            if report.failed > 0 {
                AppLog.sync.logger.error("sync: \(report.failed, privacy: .public) change(s) from other devices couldn't be applied, \(report.applied, privacy: .public) applied")
            } else {
                AppLog.sync.logger.info("sync: \(report.applied, privacy: .public) applied")
            }
            if report.applied > 0 { await reload() }   // read off the main thread, so the 30-second sync never drops a frame
            let time = Date().formatted(date: .omitted, time: .shortened)
            var status = report.applied > 0 ? "Synced at \(time): \(report.applied) updates from other devices." : "Synced at \(time)."
            if report.failed > 0 { status += " \(report.failed) change(s) from other devices couldn't be applied (they may need a newer app)." }
            syncStatus = status
        } catch {
            AppLog.sync.failed("sync", error)
            syncStatus = "Sync failed: \(Self.syncFailureReason(error))."
            syncErrorDetail = (error as? ForgeError)?.message ?? "\(error)"
        }
        syncing = false
    }

    func waitForSync() async { await syncTask?.value }

    /// A failed sync in a few words, without the hub's address or the server's reply.
    nonisolated static func syncFailureReason(_ error: Error) -> String {
        if case let SyncHTTPError.status(code, _) = error {
            return code == 401 || code == 403 ? "the hub didn't accept this device's token (\(code))" : "the hub answered with an error (\(code))"
        }
        if let url = error as? URLError {
            switch url.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed: return "no network connection"
            case .cannotConnectToHost, .cannotFindHost, .timedOut, .dnsLookupFailed: return "couldn't reach the hub"
            case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate: return "the hub's secure connection failed"
            default: return "a network error (\(url.code.rawValue))"
            }
        }
        if error is ForgeError { return "a change couldn't be saved here" }
        return "an unexpected error"
    }

    public func saveSyncConfig(url: String, token: String, hostHeader: String? = nil) throws {
        guard let parsed = URL(string: url.trimmingCharacters(in: .whitespaces)), parsed.scheme != nil, parsed.host != nil else {
            throw ForgeError.invalid("The hub address should look like https://hub.your-tailnet.ts.net/forge")
        }
        guard let databasePath else { throw ForgeError.invalid("This database can't hold a sync setup") }
        let host = hostHeader?.trimmingCharacters(in: .whitespaces)
        let config = SyncConfig(url: parsed, token: token.trimmingCharacters(in: .whitespaces), hostHeader: (host?.isEmpty ?? true) ? nil : host)
        try config.save(besideDatabaseAt: databasePath)
        syncTransport = config.transport()
        syncStatus = "Ready"
    }

    public func clearSyncConfig() {
        if let databasePath {
            do { try FileManager.default.removeItem(at: SyncConfig.file(besideDatabaseAt: databasePath)) } catch CocoaError.fileNoSuchFile {
                // Nothing was set up: nothing to remove.
            } catch {
                // The hub stays forgotten for this run either way; a file left behind would set it up again next launch.
                AppLog.sync.failed("removing the sync setup", error)
            }
        }
        syncTransport = nil
        syncStatus = "Not set up"
        syncErrorDetail = nil
    }

    /// Syncs now and then every `interval` seconds while the app is open.
    public func startAutoSync(interval: TimeInterval = 30) {
        resumeTending()   // a tend that couldn't run before is tried again when the app opens
        autoSync?.cancel()
        autoSync = Task { [weak self] in
            while !Task.isCancelled {
                await self?.syncNow()
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    public func stopAutoSync() {
        autoSync?.cancel()
        autoSync = nil
    }

    // MARK: Apple Health

    public var healthAvailable: Bool { health != nil }

    /// Turns Apple Health on (asking permission and reading the last month of sleep and recovery) or off.
    public func setHealthEnabled(_ on: Bool) async {
        guard let health else { return }
        if on {
            Logger(subsystem: "com.nicholai.forge", category: "health").info("requesting Apple Health authorization")
            do { try await health.requestAuthorization() } catch {
                Logger(subsystem: "com.nicholai.forge", category: "health").error("authorization failed: \(String(describing: error))")
                lastError = "Apple Health: \((error as? ForgeError)?.message ?? "\(error)")"
                return
            }
        }
        Logger(subsystem: "com.nicholai.forge", category: "health").info("authorization finished, enabled = \(on)")
        healthEnabled = on
        defaults.set(on, forKey: "healthEnabled")
        if on { await syncHealth() }
    }

    /// Copies recent sleep, HRV and resting heart rate from Apple Health into the database.
    public func syncHealth() async {
        guard healthEnabled, let health else { return }
        do {
            let rows = try await health.recoveryRows(days: 30)
            try forge.putRecoveries(rows, author: .importer)
        } catch { lastError = "Apple Health: \((error as? ForgeError)?.message ?? "\(error)")" }
    }

    func waitForHealthExport() async { await healthExport?.value }

    /// Sleep and recovery for the morning a workout was done on.
    public func recovery(for workout: Workout, timeZone: TimeZone = .current) -> Recovery? {
        try? forge.recovery(forWorkoutStartedAt: workout.startedAt, timeZone: timeZone)
    }

    // MARK: Hevy

    public func importHevy(apiKey: String) async throws -> ImportReport {
        let client = HevyClient(apiKey: apiKey)
        let templates = try await client.fetchAllTemplates()
        let routines = try await client.fetchAllRoutines()
        let workouts = try await client.fetchAllWorkouts()
        let forge = forge
        let report = try await Task.detached {
            try HevyImporter(forge: forge).importAll(templates: templates, routines: routines, workouts: workouts)
        }.value
        await reload()
        return report
    }

    // MARK: watching the file

    public func startWatching(interval: TimeInterval = 1) {
        watcher?.cancel()
        var last = (try? forge.dataVersion()) ?? 0
        watcher = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                guard let self else { return }
                let version = (try? forge.dataVersion()) ?? last
                if version != last {
                    last = version
                    await reload()
                }
            }
        }
    }

    public func stopWatching() {
        watcher?.cancel()
        watcher = nil
    }
}
