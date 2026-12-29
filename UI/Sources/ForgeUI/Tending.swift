import ForgeCore
import Foundation
import SharedLog

/// How a tend is going, as the screens show it.
public enum TendStatus: Equatable, Sendable {
    /// Running; the playlist's name once known.
    case working(String?)
    case done(String)
    case failed(String)
    /// Queued because the server couldn't be reached.
    case waiting
    /// Taking longer than the app watches for; the server carries on.
    case stillRunning
}

/// Playlist tending: optional, and nothing happens or shows unless a server is set up.
extension AppModel {
    /// Failed tends before a workout is given up on, and times the server can be out of reach before that.
    static let tendFailureLimit = 3
    static let tendUnreachableLimit = 5

    public var tendingConfigured: Bool { tendingClient != nil }

    public func saveTendingConfig(url: String, token: String, hostHeader: String? = nil) throws {
        guard let parsed = URL(string: url.trimmingCharacters(in: .whitespaces)), parsed.scheme != nil, parsed.host != nil else {
            throw ForgeError.invalid("The server address should look like https://tend.example")
        }
        guard let databasePath else { throw ForgeError.invalid("This database can't hold a tending setup") }
        let host = hostHeader?.trimmingCharacters(in: .whitespaces)
        let config = TendingConfig(url: parsed, token: token.trimmingCharacters(in: .whitespaces), hostHeader: (host?.isEmpty ?? true) ? nil : host)
        try config.save(besideDatabaseAt: databasePath)
        tendingClient = config.client()
    }

    public func clearTendingConfig() {
        if let databasePath {
            do { try TendingConfig.delete(besideDatabaseAt: databasePath) } catch {
                // Forgotten for this run either way; a file left behind would set it up again next launch.
                AppLog.store.failed("removing the tending setup", error)
            }
        }
        tendingClient = nil
        tendQueue.removePending()   // what was waiting for that server is not sent to a later one
        tendStatus = [:]
        tendNowStatus = nil
    }

    /// Queues the workout just finished; the caller doesn't wait for the tend.
    func askToTend(workoutID: String) {
        guard tendingConfigured, tendQueue.enqueue(workoutID) else { return }
        tendStatus[workoutID] = .working(nil)
        startTendDrain()
    }

    /// Shows the last day's tends again and tries any still waiting.
    public func resumeTending(now: Date = Date()) {
        guard tendingConfigured else { return }
        for entry in tendQueue.entries where now.timeIntervalSince(entry.askedAt) < 86_400 && tendStatus[entry.workoutID] == nil {
            switch entry.state {
            case .pending: tendStatus[entry.workoutID] = entry.started ? .stillRunning : .waiting
            case let .done(line): tendStatus[entry.workoutID] = .done(line)
            case let .failed(message): tendStatus[entry.workoutID] = .failed(message)
            }
        }
        startTendDrain()
    }

    /// Tries every waiting tend, one at a time. A second call while one is running waits for it instead of starting another.
    public func runQueuedTends() async { await startTendDrain().value }

    /// The one runner of the queue. It holds the model weakly, so it never keeps it alive and stops when it goes.
    @discardableResult
    private func startTendDrain() -> Task<Void, Never> {
        if let tendDrain { return tendDrain }
        let drain = Task { [weak self] in
            var tried: Set<String> = []
            while let job = self?.nextTend(excluding: tried) {
                tried.insert(job.entry.workoutID)
                let id = job.entry.workoutID
                do {
                    let tend = try await Self.follow(job.entry, client: job.client, interval: job.interval, deadline: job.deadline) { tend in
                        self?.showProgress(tend, of: id) ?? false
                    }
                    if let tend { self?.finishTend(id, with: tend) }
                } catch {
                    self?.failTend(id, error)
                }
            }
            self?.tendDrain = nil   // no suspension since the last look at the queue, so nothing added is missed
        }
        tendDrain = drain
        return drain
    }

    private func nextTend(excluding tried: Set<String>) -> (entry: TendQueue.Entry, client: any PlaylistTending, interval: Duration, deadline: Duration)? {
        guard let client = tendingClient, let entry = tendQueue.entries.first(where: { $0.state == .pending && !tried.contains($0.workoutID) }) else { return nil }
        tendStatus[entry.workoutID] = .working(nil)
        return (entry, client, tendPollInterval, tendDeadline)
    }

    /// Starts the tend, or picks up one the server already has, and asks about it until it ends or the deadline passes.
    /// `progress` answers false once nobody wants the result, which ends this with nil.
    private static func follow(_ entry: TendQueue.Entry, client: any PlaylistTending, interval: Duration, deadline: Duration,
                               progress: (WorkoutTend) -> Bool) async throws -> WorkoutTend? {
        let end = ContinuousClock.now + deadline
        var known = entry.started ? try await client.tendStatus(workoutID: entry.workoutID) : nil
        if known == nil || known?.status == .failed { known = try await client.startTend(workoutID: entry.workoutID) }
        guard var tend = known else { return nil }
        while tend.status == .running {
            guard progress(tend) else { return nil }
            if ContinuousClock.now >= end { break }
            try await Task.sleep(for: interval)
            guard progress(tend) else { return nil }
            guard let next = try await client.tendStatus(workoutID: entry.workoutID) else {
                throw TendingError.server(status: 404, message: "the tend is gone")
            }
            tend = next
        }
        return tend
    }

    /// Records that the server has the tend and shows which playlist it is on; false when the request was removed.
    private func showProgress(_ tend: WorkoutTend, of workoutID: String) -> Bool {
        guard let entry = tendQueue.entry(workoutID) else { return false }
        if !entry.started { tendQueue.update(workoutID) { $0.started = true } }
        let status = TendStatus.working(tend.playlists.first { $0.status == .running }?.name)
        if tendStatus[workoutID] != status { tendStatus[workoutID] = status }
        return true
    }

    private func finishTend(_ workoutID: String, with tend: WorkoutTend) {
        guard tendQueue.entry(workoutID) != nil else { return }
        let line = tend.line
        switch tend.status {
        case .running:
            tendQueue.update(workoutID) { $0.started = true }
            tendStatus[workoutID] = .stillRunning
        case .done, .nothing:
            tendQueue.update(workoutID) { $0.state = .done(line) }
            tendStatus[workoutID] = .done(line)
        case .failed:
            tendQueue.update(workoutID) {
                $0.attempts += 1
                $0.started = false   // a failed tend is asked for again
                if $0.attempts >= Self.tendFailureLimit { $0.state = .failed(line) }
            }
            tendStatus[workoutID] = .failed(line)
        }
    }

    private func failTend(_ workoutID: String, _ error: Error) {
        AppLog.network.failed("tending after workout", id: workoutID, error)
        guard tendQueue.entry(workoutID) != nil else { return }
        let message = Self.tendFailureReason(error)
        let unreachable = error as? TendingError == .unreachable
        tendQueue.update(workoutID) {
            if unreachable {
                $0.unreachable += 1
                if $0.unreachable >= Self.tendUnreachableLimit { $0.state = .failed(message) }
            } else {
                $0.attempts += 1
                if $0.attempts >= Self.tendFailureLimit { $0.state = .failed(message) }
            }
        }
        let waiting = unreachable && tendQueue.entry(workoutID)?.state == .pending
        tendStatus[workoutID] = waiting ? .waiting : .failed(message)
    }

    /// Tends the marked playlists now, for no particular workout.
    public func tendNow() async {
        guard let client = tendingClient else { return }
        if case .working = tendNowStatus { return }
        tendNowStatus = .working(nil)
        do {
            var total: TendRun.Summary?
            for playlist in try await client.playlists() where playlist.tendAfterWorkout {
                guard tendingConfigured else { return }
                tendNowStatus = .working(playlist.name)
                let run = try await client.tend(playlistID: playlist.id, dry: false)
                total = (total ?? TendRun.Summary()) + run.summary
            }
            guard tendingConfigured else { return }
            tendNowStatus = .done(total?.line ?? WorkoutTend.noPlaylistMarked)
        } catch {
            AppLog.network.failed("tending now", error)
            guard tendingConfigured else { return }
            tendNowStatus = .failed(Self.tendFailureReason(error))
        }
    }

    /// A failed tend in one line, without the server's address or reply.
    nonisolated static func tendFailureReason(_ error: Error) -> String {
        switch error as? TendingError {
        case .unreachable: "Can't reach the tending server"
        case let .server(status, _) where status == 401 || status == 403: "The tending server didn't accept the token (\(status))"
        case let .server(status, _) where status >= 300: "The tending server answered with an error (\(status))"
        default: "The tending server's answer couldn't be used"
        }
    }
}
