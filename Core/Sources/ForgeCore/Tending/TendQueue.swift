import Foundation
import SharedLog

/// The tends asked for after workouts and how each ended, kept beside the database: one that couldn't run is tried
/// again later, and History shows each workout's result.
public struct TendQueue: Sendable {
    public enum State: Codable, Sendable, Equatable {
        case pending
        case done(String)
        case failed(String)
    }

    public struct Entry: Codable, Sendable, Equatable {
        public var workoutID: String
        public var askedAt: Date
        /// Tends that failed, on the server's side or in its reply.
        public var attempts: Int
        /// Times the server couldn't be reached.
        public var unreachable: Int
        /// The server took the request, so ask how it went before asking for it again.
        public var started: Bool
        public var state: State

        public init(workoutID: String, askedAt: Date = Date(), attempts: Int = 0, unreachable: Int = 0, started: Bool = false, state: State = .pending) {
            self.workoutID = workoutID; self.askedAt = askedAt; self.attempts = attempts; self.unreachable = unreachable; self.started = started; self.state = state
        }
    }

    public static let limit = 500
    /// Oldest first.
    public private(set) var entries: [Entry]
    private let file: URL?

    public static func file(besideDatabaseAt path: String) -> URL {
        URL(fileURLWithPath: (path as NSString).deletingLastPathComponent).appendingPathComponent("tend-queue.json")
    }

    /// Kept in memory only when there is no file. A missing or unreadable file starts empty.
    public init(file: URL?) {
        self.file = file
        entries = file.flatMap { try? JSONDecoder().decode([Entry].self, from: Data(contentsOf: $0)) } ?? []
    }

    public func entry(_ workoutID: String) -> Entry? { entries.first { $0.workoutID == workoutID } }

    /// False, adding nothing, when this workout was already asked for.
    @discardableResult
    public mutating func enqueue(_ workoutID: String, at date: Date = Date()) -> Bool {
        guard entry(workoutID) == nil else { return false }
        entries.append(Entry(workoutID: workoutID, askedAt: date))
        if entries.count > Self.limit { entries.removeFirst(entries.count - Self.limit) }
        save()
        return true
    }

    public mutating func update(_ workoutID: String, _ change: (inout Entry) -> Void) {
        guard let i = entries.firstIndex(where: { $0.workoutID == workoutID }) else { return }
        change(&entries[i])
        save()
    }

    public mutating func removePending() {
        entries.removeAll { $0.state == .pending }
        save()
    }

    private func save() {
        guard let file else { return }
        do { try JSONEncoder().encode(entries).write(to: file, options: .atomic) } catch {
            // The queue still works for this run; only a retry after a relaunch would be lost.
            AppLog.store.failed("saving the tend queue", error)
        }
    }
}
