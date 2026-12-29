import Foundation
import SharedLog

/// A playlist the tending server knows about. Fields it sends beyond these are ignored.
public struct TendPlaylist: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var tendAfterWorkout: Bool

    public init(id: String, name: String, tendAfterWorkout: Bool = false) { self.id = id; self.name = name; self.tendAfterWorkout = tendAfterWorkout }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Playlist"
        tendAfterWorkout = try c.decodeIfPresent(Bool.self, forKey: .tendAfterWorkout) ?? false
    }
}

/// What one tending run did to one playlist.
public struct TendRun: Codable, Sendable, Equatable {
    public struct Summary: Codable, Sendable, Equatable {
        public var cut, rested, added, new, returned, probation: Int

        public init(cut: Int = 0, rested: Int = 0, added: Int = 0, new: Int = 0, returned: Int = 0, probation: Int = 0) {
            self.cut = cut; self.rested = rested; self.added = added; self.new = new; self.returned = returned; self.probation = probation
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            func count(_ key: CodingKeys) throws -> Int { try c.decodeIfPresent(Int.self, forKey: key) ?? 0 }
            try self.init(cut: count(.cut), rested: count(.rested), added: count(.added), new: count(.new), returned: count(.returned), probation: count(.probation))
        }

        public static func + (a: Summary, b: Summary) -> Summary {
            Summary(cut: a.cut + b.cut, rested: a.rested + b.rested, added: a.added + b.added,
                    new: a.new + b.new, returned: a.returned + b.returned, probation: a.probation + b.probation)
        }

        /// The non-zero counts, "3 cut · 2 rested · 4 added".
        public var line: String {
            let parts = [(cut, "cut"), (rested, "rested"), (added, "added"), (new, "new"), (returned, "returned"), (probation, "on probation")]
                .filter { $0.0 != 0 }.map { "\($0.0) \($0.1)" }
            return parts.isEmpty ? "Nothing to change" : parts.joined(separator: " · ")
        }
    }

    public var id: String
    public var playlistName: String
    public var dry: Bool
    public var summary: Summary

    public init(id: String, playlistName: String, dry: Bool = false, summary: Summary = Summary()) {
        self.id = id; self.playlistName = playlistName; self.dry = dry; self.summary = summary
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        playlistName = try c.decodeIfPresent(String.self, forKey: .playlistName) ?? "Playlist"
        dry = try c.decodeIfPresent(Bool.self, forKey: .dry) ?? false
        summary = try c.decodeIfPresent(Summary.self, forKey: .summary) ?? Summary()
    }
}

/// A workout's tend as the server reports it: the run over every marked playlist.
public struct WorkoutTend: Decodable, Sendable, Equatable {
    public enum Status: String, Sendable { case running, done, failed, nothing }

    public struct Playlist: Decodable, Sendable, Equatable {
        public enum Status: String, Sendable { case queued, running, done, skipped, failed }

        public struct Run: Decodable, Sendable, Equatable {
            public var id: String
            public var summary: TendRun.Summary

            public init(id: String, summary: TendRun.Summary = TendRun.Summary()) { self.id = id; self.summary = summary }

            public init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
                summary = try c.decodeIfPresent(TendRun.Summary.self, forKey: .summary) ?? TendRun.Summary()
            }

            private enum CodingKeys: String, CodingKey { case id, summary }
        }

        public var playlistID: String
        public var name: String
        public var status: Status
        public var reason: String?
        public var run: Run?

        public init(playlistID: String, name: String, status: Status, reason: String? = nil, run: Run? = nil) {
            self.playlistID = playlistID; self.name = name; self.status = status; self.reason = reason; self.run = run
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            playlistID = try c.decodeIfPresent(String.self, forKey: .playlistID) ?? ""
            name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Playlist"
            status = try c.decodeIfPresent(String.self, forKey: .status).flatMap(Status.init) ?? .queued
            reason = try c.decodeIfPresent(String.self, forKey: .reason)
            run = try c.decodeIfPresent(Run.self, forKey: .run)
        }

        private enum CodingKeys: String, CodingKey { case playlistID = "playlistId", name, status, reason, run }
    }

    public var workoutID: String
    public var status: Status
    public var playlists: [Playlist]

    public init(workoutID: String, status: Status, playlists: [Playlist] = []) { self.workoutID = workoutID; self.status = status; self.playlists = playlists }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        workoutID = try c.decodeIfPresent(String.self, forKey: .workoutID) ?? ""
        let list = try c.decodeIfPresent([Playlist].self, forKey: .playlists) ?? []
        playlists = list
        // A status this app doesn't know is failed only when a playlist failed and none is still to come.
        let failed = list.contains { $0.status == .failed } && !list.contains { $0.status == .queued || $0.status == .running }
        status = try c.decodeIfPresent(String.self, forKey: .status).flatMap(Status.init) ?? (failed ? .failed : .running)
    }

    private enum CodingKeys: String, CodingKey { case workoutID = "workoutId", status, playlists }

    public static let noPlaylistMarked = "No playlist is marked to tend after a workout"

    /// The result in one line.
    public var line: String {
        switch status {
        case .running: return "Still tending"
        case .nothing: return Self.noPlaylistMarked
        case .failed: return playlists.first { $0.status == .failed }?.reason ?? "The tend failed"
        case .done:
            // What was tended as counts, then each skipped playlist's reason in the server's own words.
            let tended = playlists.filter { $0.status == .done }
            var lines = tended.isEmpty ? [] : [tended.compactMap(\.run?.summary).reduce(TendRun.Summary(), +).line]
            for skipped in playlists where skipped.status == .skipped {
                let reason = skipped.reason ?? "Skipped"
                if !lines.contains(reason) { lines.append(reason) }
            }
            return lines.isEmpty ? TendRun.Summary().line : lines.joined(separator: "\n")
        }
    }
}

/// Something that can tend playlists: the server over HTTP, or a stand-in in tests.
public protocol PlaylistTending: Sendable {
    /// Starts tending for a finished workout and answers at once; asking twice is safe.
    func startTend(workoutID: String) async throws -> WorkoutTend
    /// How that tend is going; nil when this workout was never asked for.
    func tendStatus(workoutID: String) async throws -> WorkoutTend?
    func playlists() async throws -> [TendPlaylist]
    /// Tends one playlist now, answering only when it has finished. It has no once-only key, so it is never sent again
    /// by itself: `TendingError.unanswered` means it may be running.
    func tend(playlistID: String, dry: Bool) async throws -> TendRun
}

public enum TendingError: Error, Equatable {
    /// The server couldn't be reached, so trying again later is worth it.
    case unreachable
    /// A tend was sent and no answer came in time: it may be running, so it must not be sent again blindly.
    case unanswered
    /// It was reached and something went wrong; `status` is 0 when there was no HTTP reply.
    case server(status: Int, message: String)
}

/// The status code in the log, never the server's reply text.
extension TendingError: LogKind {
    public var logKind: String {
        switch self {
        case .unreachable: "tending server unreachable"
        case .unanswered: "tending server gave no answer in time"
        case let .server(status, _): "tending server status \(status)"
        }
    }
}
