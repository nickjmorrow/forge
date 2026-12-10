import ForgeCore
import Foundation
import Observation
import os

/// Everything the screens show, plus the actions that change it. Reloads from the database after each action
/// and when another process (the `forge` CLI) changes the file.
@MainActor @Observable
public final class AppModel {
    public let forge: Forge
    public private(set) var exercises: [Exercise] = []
    public private(set) var routines: [Routine] = []
    public private(set) var guides: [Guide] = []
    /// Guides marked done in the last five weeks, newest first.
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
    public var lastError: String?
    public private(set) var healthEnabled: Bool
    public private(set) var syncStatus = "Not set up"
    public private(set) var syncing = false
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
    @ObservationIgnored private let databasePath: String?
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var autoSync: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var watcher: Task<Void, Never>?
    @ObservationIgnored private var nameByID: [String: String] = [:]
    @ObservationIgnored private var exerciseByID: [String: Exercise] = [:]

    public init(forge: Forge, draftStore: DraftStore?, defaults: UserDefaults = .standard, restAlerts: RestAlerting? = nil,
                health: HealthService? = nil, databasePath: String? = nil, syncTransport: SyncTransport? = nil) {
        self.databasePath = databasePath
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
        if self.syncTransport != nil { syncStatus = "Ready" }
        reload()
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

    public func reload() {
        let start = ContinuousClock.now
        defer {
            // How long a full reload holds the main thread (a frame is ~16 ms); read with `log stream --level debug`.
            let elapsed = ContinuousClock.now - start
            ForgeLog.store.debug("reload: \(elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000, privacy: .public) ms, \(self.workouts.count, privacy: .public) workouts")
        }
        do {
            exercises = try forge.exercises()
            routines = try forge.routines()
            guides = try forge.guides()
            guideDays = try forge.guideDays()   // every day, so History can colour any month (one short row per marked day)
            workouts = try forge.workouts(limit: 1000)
            bodyweights = try forge.bodyweights()
            nameByID = Dictionary(exercises.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
            exerciseByID = Dictionary(exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        } catch {
            ForgeLog.store.error("reload failed: \(ForgeLog.kind(error), privacy: .public)")
            lastError = "\(error)"
        }
    }

    /// The exercise with this id (a dictionary lookup, cheap enough to call from every row).
    public func exercise(for id: String) -> Exercise? { exerciseByID[id] }

    public func name(for exerciseID: String) -> String { nameByID[exerciseID] ?? "Deleted exercise" }

    /// Whether the exercise is marked a main lift, which stands out in routines and workouts.
    public func isMainLift(_ exerciseID: String) -> Bool { exerciseByID[exerciseID]?.isMainLift == true }

    private func act(_ body: () throws -> Void) {
        do { try body() } catch {
            ForgeLog.store.error("save failed: \(ForgeLog.kind(error), privacy: .public)")
            lastError = (error as? ForgeError)?.message ?? "\(error)"
        }
        reload()
    }

    // MARK: kinds

    /// A routine's kind, or the one suggested by its title and exercises.
    public func kind(of routine: Routine) -> RoutineKind { routine.shownKind { self.exerciseByID[$0]?.tracking } }

    /// A workout's kind: its own, its routine's, or worked out from its exercises (for workouts saved before kinds).
    public func kind(of workout: Workout) -> RoutineKind {
        workout.shownKind(routine: workout.routineID.flatMap { id in routines.first { $0.id == id } }) { self.exerciseByID[$0]?.tracking }
    }

    public func routines(_ kind: RoutineKind) -> [Routine] { routines.filter { self.kind(of: $0) == kind } }

    /// The weekday of `date`, 1 (Monday) to 7 (Sunday), the numbering `Routine.days` uses.
    nonisolated static func weekday(of date: Date, calendar: Calendar = .current) -> Int {
        (calendar.component(.weekday, from: date) + 5) % 7 + 1
    }

    /// The sessions the Today section offers on `weekday`: the strength routines usually done that day; on a day with none
    /// of them (once any strength routine has days set), cardio instead, the cardio routines set for that day or else all
    /// of them. With no days set anywhere it offers none.
    nonisolated static func todaysRoutines(strength: [Routine], cardio: [Routine], weekday: Int) -> [Routine] {
        let strengthToday = strength.filter { $0.days?.contains(weekday) == true }
        if !strengthToday.isEmpty { return strengthToday }
        guard strength.contains(where: { !($0.days ?? []).isEmpty }) else { return [] }
        let cardioToday = cardio.filter { $0.days?.contains(weekday) == true }
        return cardioToday.isEmpty ? cardio : cardioToday
    }

    /// What the Today section shows: today's sessions, then any other routine done today (so a swap reads as done, in
    /// place), each marked done when a workout from it was finished today; and whether a workout done today belongs to
    /// no routine at all (shown as a quiet Done today on the section).
    struct Today {
        var routines: [Routine]
        var doneIDs: Set<String>
        var otherWorkoutDone: Bool
    }

    func today(now: Date = Date(), calendar: Calendar = .current) -> Today {
        let done = workouts.filter { $0.endedAt != nil && calendar.isDate(Format.date($0.startedAt), inSameDayAs: now) && kind(of: $0) != .bodyweight }
        let doneIDs = Set(done.compactMap(\.routineID))
        let planned = Self.todaysRoutines(strength: routines(.strength), cardio: routines(.cardio), weekday: Self.weekday(of: now, calendar: calendar))
        let swapped = routines.filter { doneIDs.contains($0.id) && !planned.contains($0) && kind(of: $0) != .bodyweight }
        return Today(routines: planned + swapped, doneIDs: doneIDs,
                     otherWorkoutDone: done.contains { w in !routines.contains { $0.id == w.routineID } })
    }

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

    public func logBodyweightSet(routine: Routine, exerciseID: String, set: SetEntry) {
        act { try forge.logBodyweightSet(routine: routine, exerciseID: exerciseID, set: set, author: .me) }
        if syncConfigured { syncTask = Task { [weak self] in await self?.syncNow() } }
    }

    public func removeBodyweightSet(workoutID: String, exerciseID: String, at index: Int) {
        act { try forge.removeBodyweightSet(workoutID: workoutID, exerciseID: exerciseID, at: index, author: .me) }
    }

    /// The best single set of each of the routine's exercises across everything logged: most reps, or longest hold.
    public func bestSets(_ routine: Routine) -> [String: SetEntry] {
        Forge.bestSets(exerciseIDs: routine.exercises.map(\.exerciseID), in: workouts)
    }

    // MARK: cardio

    /// Starts a session for this cardio routine at once, indoors or outdoors as the routine says (outdoors when it doesn't).
    public func startCardio(_ routine: Routine) {
        guard session == nil, cardio == nil else { return }
        let place = routine.place ?? .outdoor
        cardio = CardioSession(routine: routine, place: place, feed: place == .outdoor ? makeLocationFeed?() : nil)
    }

    /// Ends the session and shows it on the finish screen, where it is saved or discarded.
    public func endCardio() {
        guard let cardio else { return }
        lastCardio = cardio.end()
        self.cardio = nil
    }

    /// Saves a finished session from the finish screen (and to Apple Health when that is on).
    public func saveCardio(_ workout: Workout) {
        lastCardio = nil
        act { try forge.perform([.putWorkout(workout)], author: .me) }
        if syncConfigured { syncTask = Task { [weak self] in await self?.syncNow() } }
        if healthEnabled, let health {
            healthExport = Task { [weak self] in
                do { try await health.exportWorkout(workout) } catch { self?.lastError = "Apple Health: \((error as? ForgeError)?.message ?? "\(error)")" }
            }
        }
    }

    /// Saves a run recorded on the Watch and syncs it. The Watch already saved it to Apple Health, so it isn't exported again.
    public func saveWatchRun(_ workout: Workout) {
        act { try forge.perform([.putWorkout(workout)], author: .me) }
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
        } catch {
            ForgeLog.store.error("starting a workout failed (routine \(routine?.id ?? "none", privacy: .public)): \(ForgeLog.kind(error), privacy: .public)")
            lastError = (error as? ForgeError)?.message ?? "\(error)"
        }
    }

    @discardableResult
    public func finishWorkout() throws -> FinishSummary {
        guard let session else { throw WorkoutSessionError.nothingToSave }
        let summary: FinishSummary
        do { summary = try session.finish() } catch WorkoutSessionError.nothingToSave {
            throw WorkoutSessionError.nothingToSave   // no set done yet: the screen says so, nothing failed
        } catch {
            ForgeLog.store.error("finishing workout \(session.workout.id, privacy: .public) failed: \(ForgeLog.kind(error), privacy: .public)")
            throw error
        }
        self.session = nil
        lastSummary = summary
        reload()
        if syncConfigured { syncTask = Task { [weak self] in await self?.syncNow() } }
        if healthEnabled, let health {
            let found: Workout?
            do { found = try forge.workout(id: summary.workoutID) } catch {
                ForgeLog.store.error("reading workout \(summary.workoutID, privacy: .public) for Apple Health failed: \(ForgeLog.kind(error), privacy: .public)")
                return summary
            }
            guard let saved = found else { return summary }
            healthExport = Task { [weak self] in
                do { try await health.exportWorkout(saved) } catch { self?.lastError = "Apple Health: \((error as? ForgeError)?.message ?? "\(error)")" }
            }
        }
        return summary
    }

    public func discardWorkout() {
        session?.discard()
        session = nil
    }

    /// Make sure an in-progress workout is safely on disk (the app is going to the background).
    public func flushWorkoutDraft() { session?.flushDraft() }

    public func deleteWorkout(id: String) { act { try forge.perform([.deleteWorkout(id: id)], author: .me) } }
    public func saveWorkout(_ w: Workout) { act { try forge.perform([.putWorkout(w)], author: .me) } }

    /// Moves a saved workout's end time, for one left running after the last set. Clamped so it never ends before it starts.
    public func setWorkoutEnd(id: String, to end: Date) {
        guard var w = workouts.first(where: { $0.id == id }) else { return }
        w.endedAt = max(w.startedAt, Int64(end.timeIntervalSince1970 * 1000))
        saveWorkout(w)
    }

    // MARK: library and routines

    /// A copy at the end of the list, named "<title> copy".
    public func duplicateRoutine(id: String) {
        guard let r = routines.first(where: { $0.id == id }) else { return }
        saveRoutine(Routine(title: r.title + " copy", folder: r.folder, position: routines.count, exercises: r.exercises))
    }

    /// A new routine from what a workout contained: its exercises, rest times and the sets' weights and reps as the plan.
    @discardableResult
    public func saveWorkoutAsRoutine(id: String) -> Routine? {
        guard let w = workouts.first(where: { $0.id == id }) else { return nil }
        var blocks = w.exercises
        for i in blocks.indices { for j in blocks[i].sets.indices { blocks[i].sets[j].completed = false } }
        let routine = Routine(title: w.title, position: routines.count, exercises: blocks)
        saveRoutine(routine)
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
    public func addBodyweight(on date: Date, value: Double) {
        let day = Self.dayFormat.string(from: date)
        act { try forge.setBodyweight(date: day, pounds: unit == .lb ? value : nil, kg: unit == .kg ? value : nil, author: .me) }
    }

    public func deleteBodyweight(date: String) { act { try forge.deleteBodyweight(date: date, author: .me) } }

    /// The change log, newest first: what was changed, by whom (you, Claude or an import), and whether it was undone.
    public func recentChanges(days: Int = 14) -> [Change] {
        let since = Forge.nowMillis() - Int64(days) * 86_400_000
        return ((try? forge.changes(since: since)) ?? []).reversed()
    }

    /// Undoes Claude's most recent change. A change you edited afterwards is skipped rather than overwritten.
    @discardableResult
    public func undoClaudeLastChange() -> UndoResult {
        var result = UndoResult(undone: 0, skipped: [])
        act { result = try forge.undo(author: .claude) }
        return result
    }

    public func exportData() throws -> Data { try forge.exportAll() }

    @discardableResult
    public func addExercise(name: String, equipment: String?, primaryMuscle: String?, tracking: TrackingType = .weightReps) -> Exercise {
        let e = Exercise(name: name, equipment: equipment, primaryMuscle: primaryMuscle, tracking: tracking)
        act { try forge.perform([.putExercise(e)], author: .me) }
        return e
    }

    public func saveExercise(_ e: Exercise) {
        var edited = e
        edited.updatedAt = Forge.nowMillis()
        act { try forge.perform([.putExercise(edited)], author: .me) }
    }

    public func deleteExercise(id: String, mergeInto: String?, force: Bool) throws {
        try forge.deleteExercise(id: id, mergeInto: mergeInto, force: force, author: .me)
        reload()
    }

    public func addStarterLibrary() {
        let existing = Set(exercises.map { $0.name.lowercased() })
        let ops: [Op] = StarterLibrary.exercises.filter { !existing.contains($0.name.lowercased()) }.map {
            .putExercise(Exercise(id: StableIDs.starterExercise($0.name), name: $0.name, equipment: $0.equipment, primaryMuscle: $0.primaryMuscle, secondaryMuscles: $0.secondary,
                                  tracking: $0.tracking, isCustom: false))
        }
        guard !ops.isEmpty else { return }
        act { try forge.perform(ops, author: .me) }
    }

    public func saveRoutine(_ r: Routine) {
        var edited = r
        edited.updatedAt = Forge.nowMillis()
        act { try forge.perform([.putRoutine(edited)], author: .me) }
    }

    public func deleteRoutine(id: String) { act { try forge.perform([.deleteRoutine(id: id)], author: .me) } }
    public func reorderRoutines(_ ids: [String]) { act { try forge.reorderRoutines(ids, author: .me) } }

    /// Moves routines within one group (Strength, say): the group keeps the slots it had among all routines.
    public func moveRoutines(in group: [String], from source: IndexSet, to destination: Int) {
        var moved = group
        moved.move(fromOffsets: source, toOffset: destination)
        reorderRoutines(Self.merging(moved, into: routines.map(\.id)))
    }

    /// Moves guides within the listed ones; any not listed keep their places.
    public func moveGuides(in group: [String], from source: IndexSet, to destination: Int) {
        var moved = group
        moved.move(fromOffsets: source, toOffset: destination)
        reorderGuides(Self.merging(moved, into: guides.map(\.id)))
    }

    /// `all` with the ids that are in `subset` rewritten, slot by slot, in `subset`'s order.
    nonisolated static func merging(_ subset: [String], into all: [String]) -> [String] {
        let members = Set(subset)
        var next = subset.makeIterator()
        return all.map { members.contains($0) ? (next.next() ?? $0) : $0 }
    }

    // MARK: guides

    /// Saves the guide tidied up (see `Guide.normalized`). Returns false, with `lastError` set, when it has no title or a step has no name.
    @discardableResult
    public func saveGuide(_ g: Guide) -> Bool {
        var saved = false
        act {
            var edited = try g.normalized()
            edited.updatedAt = Forge.nowMillis()
            try forge.perform([.putGuide(edited)], author: .me)
            saved = true
        }
        return saved
    }

    /// A copy at the end of the list, named "<title> copy".
    public func duplicateGuide(id: String) {
        guard let g = guides.first(where: { $0.id == id }) else { return }
        saveGuide(Guide(title: g.title + " copy", notes: g.notes, position: guides.count, sections: g.sections))
    }

    public func deleteGuide(id: String) { act { try forge.perform([.deleteGuide(id: id)], author: .me) } }
    public func reorderGuides(_ ids: [String]) { act { try forge.reorderGuides(ids, author: .me) } }

    // MARK: guide days

    public func isGuideDone(_ id: String, on date: Date = Date()) -> Bool {
        let day = Forge.dayString(date)
        return guideDays.contains { $0.guideID == id && $0.date == day }
    }

    /// One tap marks the guide done today; another takes the mark away.
    public func toggleGuideDone(_ id: String, on date: Date = Date()) {
        let done = !isGuideDone(id, on: date)
        act { try forge.setGuideDone(guideID: id, date: Forge.dayString(date), done: done, author: .me) }
    }

    // MARK: Sync

    public var syncConfigured: Bool { syncTransport != nil }

    /// Sends this device's changes to the hub and applies everyone else's, then refreshes the screens.
    public func syncNow() async {
        guard let transport = syncTransport else { syncStatus = "Not set up: add your hub in Settings."; return }
        guard !syncing else { return }
        syncing = true
        syncStatus = "Syncing…"
        do {
            let report = try await SyncClient(forge: forge, transport: transport).sync()
            if report.failed > 0 {
                ForgeLog.sync.error("sync: \(report.failed, privacy: .public) change(s) from other devices couldn't be applied, \(report.applied, privacy: .public) applied")
            } else {
                ForgeLog.sync.info("sync: \(report.applied, privacy: .public) applied")
            }
            if report.applied > 0 { reload() }      // this runs every 30 seconds; a full reload on the main thread is a dropped frame or two
            let time = Date().formatted(date: .omitted, time: .shortened)
            var status = report.applied > 0 ? "Synced at \(time): \(report.applied) updates from other devices." : "Synced at \(time)."
            if report.failed > 0 { status += " \(report.failed) change(s) from other devices couldn't be applied (they may need a newer app)." }
            syncStatus = status
        } catch {
            ForgeLog.sync.error("sync failed: \(ForgeLog.kind(error), privacy: .public)")
            syncStatus = "Sync failed: \((error as? ForgeError)?.message ?? "\(error)")"
        }
        syncing = false
    }

    func waitForSync() async { await syncTask?.value }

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
                ForgeLog.sync.error("removing the sync setup failed: \(ForgeLog.kind(error), privacy: .public)")
            }
        }
        syncTransport = nil
        syncStatus = "Not set up"
    }

    /// Syncs now and then every `interval` seconds while the app is open.
    public func startAutoSync(interval: TimeInterval = 30) {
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
        reload()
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
                    reload()
                }
            }
        }
    }

    public func stopWatching() {
        watcher?.cancel()
        watcher = nil
    }
}
