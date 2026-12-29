import ForgeCore
import Foundation
import Observation

public enum WorkoutSessionError: Error, Equatable {
    case nothingToSave
}

public struct FinishSummary: Equatable {
    public var workoutID: String
    public var durationSeconds: Int
    public var volumeKg: Double
    public var setCount: Int
    /// The exercises where this workout beat an earlier best (heaviest weight or estimated 1-rep max), in workout order.
    public var newRecords: [NewRecord]
    /// The routine as it is now that this workout's numbers were written into it; nil when nothing differed from the plan.
    /// Finishing only ever changes the numbers of sets that were done (and adds extra sets); it never removes an exercise or a set.
    public var routineUpdate: Routine?
    /// Exercises that had targets and were done, and how many met all of theirs.
    public var targets: (hit: Int, total: Int) = (0, 0)
    /// The routine's exercise ids in the order it had before this workout, when finishing put them in the order they were
    /// done; nil when the order didn't change. Kept so the summary can put the old order back.
    public var orderBefore: [String]?

    public static func == (a: FinishSummary, b: FinishSummary) -> Bool {
        a.workoutID == b.workoutID && a.durationSeconds == b.durationSeconds && a.volumeKg == b.volumeKg && a.setCount == b.setCount
            && a.newRecords == b.newRecords && a.routineUpdate == b.routineUpdate && a.targets == b.targets && a.orderBefore == b.orderBefore
    }
}

/// A personal best set in the workout just finished: the set that set it, and which best it beat.
public struct NewRecord: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// The heaviest weight ever lifted on it (a heavier set may also have a better estimated max; heaviest is what's named).
        case heaviest
        /// Not heavier, but more reps made it the best estimated one-rep max.
        case estimatedMax(kg: Double)
    }

    public var exerciseName: String
    public var weightKg: Double
    public var reps: Int
    public var kind: Kind
}

/// A stopwatch counting up on one exercise, stored as its start time so it stays correct while the app is suspended.
public struct ExerciseStopwatch: Equatable, Sendable {
    public var blockID: UUID
    /// When the current stretch began; nil while paused.
    public var startedAt: Date?
    /// Time counted in the stretches before a pause.
    public var bankedSeconds: TimeInterval = 0

    public var isPaused: Bool { startedAt == nil }

    public func elapsedSeconds(now: Date) -> Int {
        max(0, Int((bankedSeconds + (startedAt.map { now.timeIntervalSince($0) } ?? 0)).rounded()))
    }
}

/// A workout being logged. Every change is written to the draft store so a killed app resumes where it left off.
@MainActor @Observable
public final class WorkoutSession {
    public private(set) var workout: Workout
    /// What was done last time, by exercise id.
    public private(set) var previous: [String: [SetEntry]] = [:]
    public private(set) var rest = RestTimer()
    /// The stopwatch that is running or paused, if any (one at a time; saved in the draft).
    public private(set) var stopwatch: ExerciseStopwatch?
    /// Bumps when rows are added, removed or reordered, so screens holding typed text can rebuild their fields.
    public private(set) var revision = 0
    /// Stable identities for each exercise and each of its sets (not saved), so screens can animate rows and keep their state.
    public private(set) var blockIDs: [UUID] = []
    public private(set) var setIDs: [[UUID]] = []
    /// Exercise ids in the order each first had a set ticked (saved in the draft): the order the workout was really done in.
    public private(set) var doneOrder: [String] = []

    @ObservationIgnored private let forge: Forge
    @ObservationIgnored private let saver: DraftSaver?
    @ObservationIgnored private let defaultRestSeconds: Int
    @ObservationIgnored private let restAlerts: RestAlerting?
    /// The smallest weight change worth suggesting (5 lb or 2.5 kg): what a suggestion adds and what an off day rounds to.
    @ObservationIgnored private let weightStepKg: Double
    @ObservationIgnored private var targetCache: [String: Overload.Target?] = [:]
    @ObservationIgnored private var learnedSteps: [String: Double]?
    /// Whether this workout suggests targets (the setting when it started or was restored).
    @ObservationIgnored private let targetsOn: Bool

    public nonisolated static let defaultWeightStepKg = Units.kg(fromPounds: 5)

    public init(forge: Forge, workout: Workout, store: DraftStore?, defaultRestSeconds: Int = 90, restAlerts: RestAlerting? = nil,
                weightStepKg: Double = WorkoutSession.defaultWeightStepKg, targetsOn: Bool = true) {
        self.targetsOn = targetsOn
        self.restAlerts = restAlerts
        self.weightStepKg = weightStepKg
        self.forge = forge
        self.workout = workout
        blockIDs = workout.exercises.map { _ in UUID() }
        setIDs = workout.exercises.map { $0.sets.map { _ in UUID() } }
        saver = store.map { DraftSaver(store: $0) }
        self.defaultRestSeconds = defaultRestSeconds
        for block in workout.exercises { loadPrevious(block.exerciseID) }
    }

    public static func start(routine: Routine?, forge: Forge, store: DraftStore?, now: Date = Date(), defaultRestSeconds: Int = 90,
                             restAlerts: RestAlerting? = nil, weightStepKg: Double = WorkoutSession.defaultWeightStepKg,
                             kind: RoutineKind? = nil, place: CardioPlace? = nil, targetsOn: Bool = true) throws -> WorkoutSession {
        let blocks = routine.map { planned($0, forge: forge, before: Self.millis(now), weightStepKg: weightStepKg, targetsOn: targetsOn) } ?? []
        let workout = Workout(title: routine?.title ?? defaultTitle(at: now), startedAt: Self.millis(now), routineID: routine?.id, exercises: blocks,
                              kind: kind, place: kind == .cardio ? place : nil)
        let session = WorkoutSession(forge: forge, workout: workout, store: store, defaultRestSeconds: defaultRestSeconds, restAlerts: restAlerts,
                                     weightStepKg: weightStepKg, targetsOn: targetsOn)
        session.persist()
        return session
    }

    public static func restore(forge: Forge, store: DraftStore, defaultRestSeconds: Int = 90, restAlerts: RestAlerting? = nil,
                               weightStepKg: Double = WorkoutSession.defaultWeightStepKg, targetsOn: Bool = true) -> WorkoutSession? {
        store.load().map { draft in
            let session = WorkoutSession(forge: forge, workout: draft.workout, store: store, defaultRestSeconds: defaultRestSeconds,
                                         restAlerts: restAlerts, weightStepKg: weightStepKg, targetsOn: targetsOn)
            session.doneOrder = draft.doneOrder ?? []
            if let saved = draft.stopwatch, session.blockIDs.indices.contains(saved.exerciseIndex) {
                session.stopwatch = ExerciseStopwatch(blockID: session.blockIDs[saved.exerciseIndex], startedAt: saved.startedAt,
                                                      bankedSeconds: saved.bankedSeconds)
            }
            return session
        }
    }

    /// The routine's sets as a normal day starts them: nothing ticked, and each exercise with a rep range given targets from
    /// its recent sessions (see `Overload`), shown as ghost numbers until a set is typed or ticked. `targetsOn` false (the
    /// setting) leaves the routine's numbers as they are.
    static func planned(_ routine: Routine, forge: Forge, before: Int64, weightStepKg: Double, targetsOn: Bool = true) -> [ExerciseBlock] {
        let learned = targetsOn ? ((try? forge.learnedSteps()) ?? [:]) : [:]
        var blocks = routine.exercises
        for i in blocks.indices {
            for j in blocks[i].sets.indices { blocks[i].sets[j].completed = false }
            defer { blocks[i].sets = Progression.ramped(blocks[i].sets, stepKg: weightStepKg) }
            guard targetsOn, let target = target(for: blocks[i], forge: forge, before: before, learned: learned, fallbackStepKg: weightStepKg)
            else { continue }
            blocks[i].sets = applying(target, to: blocks[i].sets)
        }
        return blocks
    }

    /// The target for a block from its exercise's sessions before `before`, stepping by the block's own step, the one
    /// learned for its equipment, or the app's.
    static func target(for block: ExerciseBlock, forge: Forge, before: Int64, learned: [String: Double], fallbackStepKg: Double) -> Overload.Target? {
        guard block.phase == nil, let exercise = try? forge.exercise(id: block.exerciseID),
              let history = try? forge.exerciseHistory(exerciseID: block.exerciseID, limit: 40) else { return nil }
        let step = Overload.step(block: block.stepKg, learned: learned[exercise.equipment ?? "none"], fallback: fallbackStepKg)
        return Overload.target(history: history, range: block.repRange, tracking: exercise.tracking, stepKg: step, now: before)
    }

    /// The working sets carry the target and are emptied, so the target shows as ghost numbers; a plan with more sets than
    /// last time repeats the last target.
    static func applying(_ target: Overload.Target, to sets: [SetEntry]) -> [SetEntry] {
        var result = sets
        var k = 0
        for i in result.indices where result[i].type != .warmup && !result[i].isRamp {
            result[i].target = target.sets[min(k, target.sets.count - 1)]
            result[i].weightKg = nil
            result[i].reps = nil
            k += 1
        }
        return result
    }

    /// Today's target for an exercise and why, worked out again from history (the sets keep only the numbers). Nil when its
    /// sets carry no target.
    public func target(exercise index: Int) -> Overload.Target? {
        guard workout.exercises.indices.contains(index), workout.exercises[index].sets.contains(where: { $0.target != nil }) else { return nil }
        let block = workout.exercises[index]
        let key = "\(block.exerciseID)|\(block.repsMin ?? 0)|\(block.repsMax ?? 0)|\(block.stepKg ?? 0)"
        if let cached = targetCache[key] { return cached }
        if learnedSteps == nil { learnedSteps = (try? forge.learnedSteps()) ?? [:] }
        let target = Self.target(for: block, forge: forge, before: workout.startedAt, learned: learnedSteps ?? [:], fallbackStepKg: weightStepKg)
        targetCache[key] = target
        return target
    }

    /// "Morning Workout", "Afternoon Workout", "Evening Workout" or "Night Workout" for an empty start.
    public nonisolated static func defaultTitle(at date: Date) -> String {
        switch Calendar.current.component(.hour, from: date) {
        case 5..<12: return "Morning Workout"
        case 12..<17: return "Afternoon Workout"
        case 17..<21: return "Evening Workout"
        default: return "Night Workout"
        }
    }

    static func millis(_ d: Date) -> Int64 { Int64(d.timeIntervalSince1970 * 1000) }

    /// Saved promptly, off the main thread.
    private func persist() { saver?.saveNow(draft) }

    /// For typing: a burst of keystrokes becomes one write.
    private func persistTyping() { saver?.saveSoon(draft) }

    /// The stopwatch is saved by where its exercise sits, since block ids are made fresh on each launch.
    private var draft: WorkoutDraft {
        let saved = stopwatch.flatMap { running in
            blockIndex(running.blockID).map { WorkoutDraft.Stopwatch(exerciseIndex: $0, startedAt: running.startedAt, bankedSeconds: running.bankedSeconds) }
        }
        return WorkoutDraft(workout: workout, stopwatch: saved, doneOrder: doneOrder.isEmpty ? nil : doneOrder)
    }

    /// Waits until the draft on disk matches what is on screen. Call when the app is leaving the foreground.
    public func flushDraft() { saver?.flush() }

    private func loadPrevious(_ exerciseID: String) {
        previous[exerciseID] = try? forge.lastPerformance(exerciseID: exerciseID, before: workout.startedAt)
    }

    /// Where an exercise or set currently sits (they move when others are added, removed or reordered).
    public func blockIndex(_ id: UUID) -> Int? { blockIDs.firstIndex(of: id) }

    public func setIndex(block: UUID, set: UUID) -> Int? { blockIndex(block).flatMap { setIDs[$0].firstIndex(of: set) } }

    // MARK: editing

    public func addExercise(_ id: String) {
        workout.exercises.append(ExerciseBlock(exerciseID: id, restSeconds: defaultRestSeconds, sets: [SetEntry()]))
        blockIDs.append(UUID())
        setIDs.append([UUID()])
        loadPrevious(id)
        revision += 1
        persist()
    }

    public func removeExercise(at index: Int) {
        guard workout.exercises.indices.contains(index) else { return }
        if stopwatch?.blockID == blockIDs[index] { stopwatch = nil }
        workout.exercises.remove(at: index)
        blockIDs.remove(at: index)
        setIDs.remove(at: index)
        revision += 1
        persist()
    }

    public func moveExercise(from: Int, to: Int) {
        guard workout.exercises.indices.contains(from), workout.exercises.indices.contains(to) else { return }
        workout.exercises.insert(workout.exercises.remove(at: from), at: to)
        blockIDs.insert(blockIDs.remove(at: from), at: to)
        setIDs.insert(setIDs.remove(at: from), at: to)
        revision += 1
        persist()
    }

    /// Replaces the exercise but keeps the planned weights and reps; completion is cleared.
    public func swapExercise(at index: Int, with id: String) {
        guard workout.exercises.indices.contains(index) else { return }
        let old = workout.exercises[index].exerciseID
        workout.exercises[index].exerciseID = id
        for j in workout.exercises[index].sets.indices { workout.exercises[index].sets[j].completed = false }
        // Its ticks went with it, so the exercise swapped out hasn't been done (unless it is in the workout twice).
        if !workout.exercises.contains(where: { $0.exerciseID == old && $0.sets.contains(where: \.completed) }) { doneOrder.removeAll { $0 == old } }
        loadPrevious(id)
        revision += 1
        persist()
    }

    public func addSet(toExercise index: Int) {
        guard workout.exercises.indices.contains(index) else { return }
        var set = workout.exercises[index].sets.last ?? SetEntry()
        set.completed = false
        if set.type == .warmup { set.type = .normal }
        set.rampPercent = nil
        workout.exercises[index].sets.append(set)
        setIDs[index].append(UUID())
        persist()
    }

    public func removeSet(exercise: Int, set: Int) {
        guard workout.exercises.indices.contains(exercise), workout.exercises[exercise].sets.indices.contains(set) else { return }
        workout.exercises[exercise].sets.remove(at: set)
        setIDs[exercise].remove(at: set)
        revision += 1
        persist()
    }

    public func update(exercise: Int, set: Int, _ edit: (inout SetEntry) -> Void) {
        guard workout.exercises.indices.contains(exercise), workout.exercises[exercise].sets.indices.contains(set) else { return }
        edit(&workout.exercises[exercise].sets[set])
        rampUp(exercise)
        persistTyping()
    }

    public func setNotes(exercise: Int, _ notes: String?) {
        guard workout.exercises.indices.contains(exercise) else { return }
        workout.exercises[exercise].notes = (notes?.isEmpty ?? true) ? nil : notes
        persistTyping()
    }

    public func toggleComplete(exercise: Int, set: Int, now: Date = Date()) {
        guard workout.exercises.indices.contains(exercise), workout.exercises[exercise].sets.indices.contains(set) else { return }
        let becomesCompleted = !workout.exercises[exercise].sets[set].completed
        if becomesCompleted { fillFromPrevious(exercise: exercise, set: set) }
        workout.exercises[exercise].sets[set].completed = becomesCompleted
        let id = workout.exercises[exercise].exerciseID
        if becomesCompleted {
            if !doneOrder.contains(id) { doneOrder.append(id) }
        } else if !workout.exercises.contains(where: { $0.exerciseID == id && $0.sets.contains(where: \.completed) }) {
            doneOrder.removeAll { $0 == id }       // its last tick was taken back, so it hasn't been done yet
        }
        persist()       // saved before anything outside the app is told, so a slow alert never holds up the tick
        if becomesCompleted {
            let seconds = workout.exercises[exercise].restSeconds
            if seconds >= 0 {                                   // -1 is "no rest timer for this exercise"
                rest.start(seconds: seconds > 0 ? seconds : defaultRestSeconds, now: now)
                restAlerts?.update(rest: rest)
            }
        }
    }

    /// An untouched set takes its target's numbers (ticking accepts the target), else the numbers from the same set last
    /// time (or the last set done then).
    private func fillFromPrevious(exercise: Int, set: Int) {
        let current = workout.exercises[exercise].sets[set]
        if let target = current.target {
            if current.weightKg == nil { workout.exercises[exercise].sets[set].weightKg = target.weightKg }
            if current.reps == nil { workout.exercises[exercise].sets[set].reps = target.reps }
            return
        }
        guard current.weightKg == nil, current.reps == nil, current.durationSeconds == nil, current.distanceMeters == nil,
              let before = previous[workout.exercises[exercise].exerciseID], !before.isEmpty else { return }
        let sets = workout.exercises[exercise].sets
        guard let source = Self.matching(before, to: sets)[set] ?? (sets[set].isRamp ? nil : before.last(where: { !$0.isRamp })) else { return }
        workout.exercises[exercise].sets[set].weightKg = workout.isOffDay ? source.weightKg.map { lighter($0, exercise: exercise) } : source.weightKg
        workout.exercises[exercise].sets[set].reps = source.reps
        workout.exercises[exercise].sets[set].durationSeconds = source.durationSeconds
        workout.exercises[exercise].sets[set].distanceMeters = source.distanceMeters
    }

    /// Last time's set for each of today's: ramp sets pair with last time's ramp sets and the rest with the rest, in order,
    /// so adding or dropping ramp sets doesn't shift which set compares with which.
    nonisolated static func matching(_ previous: [SetEntry], to sets: [SetEntry]) -> [SetEntry?] {
        let ramps = previous.filter(\.isRamp), others = previous.filter { !$0.isRamp }
        var r = 0, o = 0
        return sets.map { set in
            if set.isRamp { defer { r += 1 }; return r < ramps.count ? ramps[r] : nil }
            defer { o += 1 }
            return o < others.count ? others[o] : nil
        }
    }

    /// The rest after this exercise's sets: seconds, 0 for the app default, or `ExerciseBlock.restOff`.
    /// Changes the rep range an exercise progresses in (nil: no targets) and works today's targets out again for the sets
    /// not yet ticked. A number already typed over a target stays. The routine takes the range when the workout is finished.
    public func setRepRange(exercise index: Int, _ range: ClosedRange<Int>?) {
        guard workout.exercises.indices.contains(index), workout.exercises[index].repRange != range else { return }
        workout.exercises[index].repsMin = range?.lowerBound
        workout.exercises[index].repsMax = range?.upperBound
        steppedUp.remove(blockIDs[index])
        retarget(index)
    }

    /// The exercises whose weight he chose to raise today himself, whatever the rules said.
    public private(set) var steppedUp: Set<UUID> = []

    /// Whether a step up can be asked for: a weighted exercise done before, with a working set still open.
    public func canStepUp(exercise index: Int) -> Bool {
        guard workout.exercises.indices.contains(index) else { return false }
        let sets = workout.exercises[index].sets
        let last = Self.matching(previous[workout.exercises[index].exerciseID] ?? [], to: sets)
        return sets.indices.contains { sets[$0].type != .warmup && !sets[$0].isRamp && !sets[$0].completed && (last[$0]?.weightKg ?? 0) > 0 }
    }

    /// A step up asked for by hand: every open working set aims one step above last time's weight, at last time's reps
    /// or the bottom of the rep range, whichever is fewer. Asked again it changes nothing; off, the rules decide again.
    public func setStepUp(exercise index: Int, _ isOn: Bool) {
        guard workout.exercises.indices.contains(index) else { return }
        guard isOn else {
            steppedUp.remove(blockIDs[index])
            retarget(index)
            return
        }
        guard canStepUp(exercise: index) else { return }
        let block = workout.exercises[index]
        if learnedSteps == nil { learnedSteps = (try? forge.learnedSteps()) ?? [:] }
        let equipment = (try? forge.exercise(id: block.exerciseID))?.equipment ?? "none"
        let step = Overload.step(block: block.stepKg, learned: learnedSteps?[equipment], fallback: weightStepKg)
        let last = Self.matching(previous[block.exerciseID] ?? [], to: block.sets)
        for j in block.sets.indices where block.sets[j].type != .warmup && !block.sets[j].isRamp && !block.sets[j].completed {
            guard let was = last[j], let weight = was.weightKg, weight > 0 else { continue }
            let reps = min(was.reps ?? block.repRange?.lowerBound ?? 1, block.repRange?.lowerBound ?? Int.max)
            workout.exercises[index].sets[j].target = SetTarget(weightKg: weight + step, reps: max(1, reps))
            workout.exercises[index].sets[j].weightKg = nil
            workout.exercises[index].sets[j].reps = nil
        }
        steppedUp.insert(blockIDs[index])
        rampUp(index)
        revision += 1
        persist()
    }

    /// Works out the open working sets' targets again from the rules.
    private func retarget(_ index: Int) {
        var target: Overload.Target?
        if targetsOn, !workout.isOffDay {
            if learnedSteps == nil { learnedSteps = (try? forge.learnedSteps()) ?? [:] }
            target = Self.target(for: workout.exercises[index], forge: forge, before: workout.startedAt, learned: learnedSteps ?? [:],
                                 fallbackStepKg: weightStepKg)
        }
        let sets = workout.exercises[index].sets
        let last = Self.matching(previous[workout.exercises[index].exerciseID] ?? [], to: sets)
        var k = 0
        for j in sets.indices where sets[j].type != .warmup && !sets[j].isRamp {
            defer { k += 1 }
            guard !sets[j].completed else { continue }
            let new = target.map { $0.sets[min(k, $0.sets.count - 1)] }
            let hadTarget = sets[j].target != nil
            workout.exercises[index].sets[j].target = new
            if new != nil, !hadTarget {                      // the plan's numbers give way to the target's ghost numbers
                workout.exercises[index].sets[j].weightKg = nil
                workout.exercises[index].sets[j].reps = nil
            } else if new == nil, hadTarget, sets[j].weightKg == nil, sets[j].reps == nil {   // no target: last time's numbers
                workout.exercises[index].sets[j].weightKg = last[j]?.weightKg
                workout.exercises[index].sets[j].reps = last[j]?.reps
            }
        }
        rampUp(index)
        revision += 1
        persist()
    }

    public func setRest(exercise: Int, seconds: Int) {
        guard workout.exercises.indices.contains(exercise) else { return }
        workout.exercises[exercise].restSeconds = seconds
        persist()
    }

    public func skipRest() {
        rest.skip()
        restAlerts?.update(rest: rest)
    }

    public func adjustRest(by seconds: Int, now: Date = Date()) {
        rest.adjust(by: seconds, now: now)
        restAlerts?.update(rest: rest)
    }

    // MARK: either/or

    /// Does one of the slot's alternatives instead: the two trade places, and the sets take what that exercise did last time
    /// (moved on a step when the slot progresses in a rep range). Refused once a set is ticked, so done work is never relabelled.
    public func chooseAlternative(exercise index: Int, _ id: String) {
        guard workout.exercises.indices.contains(index), let at = workout.exercises[index].alternatives?.firstIndex(of: id),
              !workout.exercises[index].sets.contains(where: \.completed) else { return }
        workout.exercises[index].alternatives![at] = workout.exercises[index].exerciseID
        workout.exercises[index].exerciseID = id
        loadPrevious(id)
        let last = previous[id] ?? []
        let matched = Self.matching(last, to: workout.exercises[index].sets)
        let lastWorking = last.last { !$0.isRamp }
        for j in workout.exercises[index].sets.indices {
            let source = matched[j] ?? (workout.exercises[index].sets[j].isRamp ? nil : lastWorking)
            workout.exercises[index].sets[j].weightKg = source?.weightKg
            workout.exercises[index].sets[j].reps = source?.reps
            workout.exercises[index].sets[j].durationSeconds = source?.durationSeconds
            workout.exercises[index].sets[j].distanceMeters = source?.distanceMeters
        }
        for j in workout.exercises[index].sets.indices { workout.exercises[index].sets[j].target = nil }
        if targetsOn, !workout.isOffDay {
            if learnedSteps == nil { learnedSteps = (try? forge.learnedSteps()) ?? [:] }
            if let target = Self.target(for: workout.exercises[index], forge: forge, before: workout.startedAt, learned: learnedSteps ?? [:],
                                        fallbackStepKg: weightStepKg) {
                workout.exercises[index].sets = Self.applying(target, to: workout.exercises[index].sets)
            }
        }
        if workout.isOffDay {
            for j in workout.exercises[index].sets.indices {
                workout.exercises[index].sets[j].weightKg = workout.exercises[index].sets[j].weightKg.map { lighter($0, exercise: index) }
            }
        }
        rampUp(index)
        revision += 1
        persist()
    }

    /// Ramp-up sets follow the first working weight: typed, swapped or lightened.
    private func rampUp(_ index: Int) {
        workout.exercises[index].sets = Progression.ramped(workout.exercises[index].sets, stepKg: weightStepKg)
    }

    // MARK: off day

    /// An off day's weight for this exercise. Assistance is left alone: less of it would be harder, not lighter.
    private func lighter(_ weightKg: Double, exercise index: Int) -> Double {
        let tracking = (try? forge.exercise(id: workout.exercises[index].exerciseID))?.tracking ?? .weightReps
        return tracking == .assistedBodyweight ? weightKg : Progression.lighter(weightKg, stepKg: weightStepKg)
    }

    /// Turning an off day on drops the weight of every set not yet done to 80%; turning it off puts the routine's usual
    /// numbers back on those sets. Sets already ticked are never touched.
    public func setOffDay(_ on: Bool) {
        guard on != workout.isOffDay else { return }
        workout.offDay = on ? true : nil
        let usual = on ? [] : ((try? workout.routineID.flatMap { try forge.routine(id: $0) }) ?? nil)
            .map { Self.planned($0, forge: forge, before: workout.startedAt, weightStepKg: weightStepKg, targetsOn: targetsOn) } ?? []
        for i in workout.exercises.indices {
            let plan = usual.first { $0.exerciseID == workout.exercises[i].exerciseID }?.sets ?? []
            for j in workout.exercises[i].sets.indices where !workout.exercises[i].sets[j].completed {
                if on {
                    // An off day sets targets aside: the ghost numbers become lighter real ones.
                    let set = workout.exercises[i].sets[j]
                    workout.exercises[i].sets[j].weightKg = (set.weightKg ?? set.target?.weightKg).map { lighter($0, exercise: i) }
                    if set.reps == nil { workout.exercises[i].sets[j].reps = set.target?.reps }
                    workout.exercises[i].sets[j].target = nil
                } else if j < plan.count, let target = plan[j].target {
                    // The target comes back; the set goes back to ghost numbers unless something else was typed meanwhile.
                    let set = workout.exercises[i].sets[j]
                    if set.reps == target.reps, set.weightKg == target.weightKg.map({ lighter($0, exercise: i) }) {
                        workout.exercises[i].sets[j].weightKg = nil
                        workout.exercises[i].sets[j].reps = nil
                    }
                    workout.exercises[i].sets[j].target = target
                } else if j < plan.count, let usual = plan[j].weightKg {      // a set the routine has no weight for keeps what was typed
                    workout.exercises[i].sets[j].weightKg = usual
                }
            }
            rampUp(i)
        }
        revision += 1
        persist()
    }

    // MARK: stopwatch

    /// Starts timing this exercise. A stopwatch already running elsewhere is stopped first, so its time is kept.
    public func startStopwatch(exercise index: Int, now: Date = Date()) {
        guard workout.exercises.indices.contains(index) else { return }
        stopStopwatch(now: now)
        stopwatch = ExerciseStopwatch(blockID: blockIDs[index], startedAt: now)
        persist()
    }

    /// Holds the stopwatch at its time so far (a break mid-run); the break isn't counted.
    public func pauseStopwatch(now: Date = Date()) {
        guard let startedAt = stopwatch?.startedAt else { return }
        stopwatch?.bankedSeconds += now.timeIntervalSince(startedAt)
        stopwatch?.startedAt = nil
        persist()
    }

    public func resumeStopwatch(now: Date = Date()) {
        guard stopwatch?.isPaused == true else { return }
        stopwatch?.startedAt = now
        persist()
    }

    /// Stops the stopwatch and writes the elapsed time into the exercise's first set that isn't done (a new set when all are).
    /// The set is left unticked, so a distance can still be typed.
    public func stopStopwatch(now: Date = Date()) {
        guard let running = stopwatch else { return }
        stopwatch = nil
        guard let index = blockIndex(running.blockID) else { return }
        if !workout.exercises[index].sets.contains(where: { !$0.completed }) {
            workout.exercises[index].sets.append(SetEntry())
            setIDs[index].append(UUID())
        }
        let set = workout.exercises[index].sets.firstIndex { !$0.completed }!
        workout.exercises[index].sets[set].durationSeconds = running.elapsedSeconds(now: now)
        revision += 1
        persist()
    }

    // MARK: finishing

    /// True once any set has been ticked off. Until then, leaving the workout loses nothing.
    public var hasLoggedSets: Bool { workout.exercises.contains { $0.sets.contains(where: \.completed) } }

    /// Saves the workout, keeping only completed sets and exercises that have one.
    public func finish(now: Date = Date()) throws -> FinishSummary {
        var saved = workout
        let targets = Overload.tally(workout.exercises)
        var routineUpdate = workout.isOffDay ? nil : try routineWithUsedValues(now: now)   // an off day never becomes the plan
        var orderBefore: [String]?
        // The order the exercises were done in becomes the routine's order, unless the routine keeps its own or it was an off day.
        if !workout.isOffDay, let id = workout.routineID, let routine = try routineUpdate ?? forge.routine(id: id), routine.fixedOrder != true,
           let reordered = DoneOrder.reordered(routine.exercises, done: doneOrder) {
            orderBefore = routine.exercises.map(\.exerciseID)
            var updated = routine
            updated.exercises = reordered
            updated.updatedAt = Self.millis(now)
            routineUpdate = updated
        }
        for i in saved.exercises.indices { saved.exercises[i].sets.removeAll { !$0.completed } }
        saved.exercises.removeAll { $0.sets.isEmpty }
        guard !saved.exercises.isEmpty else { throw WorkoutSessionError.nothingToSave }
        saved.endedAt = Self.millis(now)

        var records: [NewRecord] = []
        for block in saved.exercises {
            let prior = try forge.personalRecords(exerciseID: block.exerciseID)
            guard let priorHeaviest = prior.heaviestKg, let name = try forge.exercise(id: block.exerciseID)?.name else { continue }
            let counted = block.sets.filter { $0.type != .warmup }.compactMap { s -> (weight: Double, reps: Int)? in
                guard let w = s.weightKg, let r = s.reps, r > 0 else { return nil }
                return (w, r)
            }
            if let heaviest = counted.max(by: { ($0.weight, $0.reps) < ($1.weight, $1.reps) }), heaviest.weight > priorHeaviest {
                records.append(NewRecord(exerciseName: name, weightKg: heaviest.weight, reps: heaviest.reps, kind: .heaviest))
            } else if let best = counted.max(by: { e1RM(weightKg: $0.weight, reps: $0.reps) < e1RM(weightKg: $1.weight, reps: $1.reps) }),
                      e1RM(weightKg: best.weight, reps: best.reps) > (prior.bestE1RMKg ?? 0) {
                records.append(NewRecord(exerciseName: name, weightKg: best.weight, reps: best.reps,
                                         kind: .estimatedMax(kg: e1RM(weightKg: best.weight, reps: best.reps))))
            }
        }

        // The workout and the routine's new numbers are one change, so one undo reverses both.
        try forge.perform([.putWorkout(saved)] + (routineUpdate.map { [Op.putRoutine($0)] } ?? []), author: .me)
        stopwatch = nil
        saver?.clear()
        skipRest()
        let sets = saved.exercises.flatMap(\.sets)
        let volume = sets.filter { $0.type != .warmup }.reduce(0.0) { $0 + ($1.weightKg ?? 0) * Double($1.reps ?? 0) }
        return FinishSummary(workoutID: saved.id, durationSeconds: Int((saved.endedAt! - saved.startedAt) / 1000), volumeKg: volume,
                             setCount: sets.count, newRecords: records, routineUpdate: routineUpdate, targets: targets, orderBefore: orderBefore)
    }

    /// The routine with its exercises in the order they were dragged into in this workout; nil when the order is the
    /// routine's own, on an off day, or with no routine. Only the order: exercises added, removed or swapped for the day
    /// stay out of it. Asked for by hand, so a routine that keeps its own order takes it too.
    public func routineInDraggedOrder(now: Date = Date()) -> Routine? {
        guard !workout.isOffDay, let id = workout.routineID, var routine = try? forge.routine(id: id),
              let reordered = DoneOrder.reordered(routine.exercises, done: workout.exercises.map(\.exerciseID)) else { return nil }
        routine.exercises = reordered
        routine.updatedAt = Self.millis(now)
        return routine
    }

    public func discard() {
        stopwatch = nil
        saver?.clear()
        skipRest()
    }

    /// The routine with the completed sets' numbers written over the plan (sets not done keep theirs); nil when nothing differs.
    private func routineWithUsedValues(now: Date) throws -> Routine? {
        guard let id = workout.routineID, var routine = try forge.routine(id: id) else { return nil }
        var changed = false
        for i in routine.exercises.indices {
            guard let done = workout.exercises.first(where: { $0.exerciseID == routine.exercises[i].exerciseID }) else { continue }
            if done.restSeconds != routine.exercises[i].restSeconds {      // a rest time you changed becomes the plan too
                routine.exercises[i].restSeconds = done.restSeconds
                changed = true
            }
            if done.repRange != routine.exercises[i].repRange {            // and so does a rep range
                routine.exercises[i].repsMin = done.repsMin
                routine.exercises[i].repsMax = done.repsMax
                changed = true
            }
            for (j, set) in done.sets.enumerated() where set.completed {
                var planned = set
                planned.completed = false
                planned.target = nil                                        // targets are worked out fresh each time
                if j < routine.exercises[i].sets.count {
                    let old = routine.exercises[i].sets[j]
                    if old.weightKg != set.weightKg || old.reps != set.reps || old.durationSeconds != set.durationSeconds
                        || old.distanceMeters != set.distanceMeters {
                        routine.exercises[i].sets[j] = planned
                        changed = true
                    }
                } else {
                    routine.exercises[i].sets.append(planned)
                    changed = true
                }
            }
        }
        guard changed else { return nil }
        routine.updatedAt = Self.millis(now)
        return routine
    }
}
