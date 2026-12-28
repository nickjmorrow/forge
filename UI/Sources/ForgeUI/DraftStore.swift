import ForgeCore
import Foundation
import SharedLog

/// An in-progress workout as it is kept on disk: the workout, and its stopwatch when one is going.
public struct WorkoutDraft: Codable, Equatable, Sendable {
    public struct Stopwatch: Codable, Equatable, Sendable {
        public var exerciseIndex: Int
        public var startedAt: Date?
        public var bankedSeconds: TimeInterval
    }

    public var workout: Workout
    public var stopwatch: Stopwatch?
    /// Exercise ids in the order each first had a set ticked. Optional so a draft saved before this existed still reads.
    public var doneOrder: [String]?

    public init(workout: Workout, stopwatch: Stopwatch? = nil, doneOrder: [String]? = nil) {
        self.workout = workout
        self.stopwatch = stopwatch
        self.doneOrder = doneOrder
    }
}

/// Where an in-progress workout is kept so it survives the app being killed.
public protocol DraftStore {
    func save(_ draft: WorkoutDraft)
    func load() -> WorkoutDraft?
    func clear()
}

public struct FileDraftStore: DraftStore {
    let url: URL

    public init(url: URL) { self.url = url }

    /// The draft only guards the open workout against the app being closed; a failed write leaves the workout itself
    /// untouched on screen, so it is logged rather than interrupting the set being logged.
    public func save(_ draft: WorkoutDraft) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(draft).write(to: url, options: .atomic)
        } catch {
            AppLog.store.failed("saving the draft of workout", id: draft.workout.id, error)
        }
    }

    public func load() -> WorkoutDraft? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        if let draft = try? JSONDecoder().decode(WorkoutDraft.self, from: data) { return draft }
        // A draft written before stopwatches were kept is the bare workout.
        return (try? JSONDecoder().decode(Workout.self, from: data)).map { WorkoutDraft(workout: $0) }
    }

    public func clear() {
        do { try FileManager.default.removeItem(at: url) } catch CocoaError.fileNoSuchFile {
            // No workout was open.
        } catch {
            AppLog.store.failed("clearing the draft", error)
        }
    }
}
