import Foundation

/// The tending server's HTTP API, and the only place that knows it.
///
///     POST /workouts/{workoutId}/tend[?dry=1] {} → WorkoutTend, at once (the tend runs on)
///     GET  /workouts/{workoutId}/tend[?dry=1]  → WorkoutTend, or 404 when never asked for
///     GET  /playlists                          → [TendPlaylist] or {"playlists": [TendPlaylist]}
///     POST /playlists/{id}/tend[?dry=1]        → TendRun, when the run has finished
public struct HTTPPlaylistTending: PlaylistTending {
    let base: URL
    let token: String
    let hostHeader: String?
    let session: URLSession

    public init(baseURL: URL, token: String, hostHeader: String? = nil, session: URLSession = .shared) {
        base = baseURL; self.token = token; self.hostHeader = hostHeader; self.session = session
    }

    private struct Wrapped: Decodable { var playlists: [TendPlaylist] }

    public func startTend(workoutID: String) async throws -> WorkoutTend { try await startTend(workoutID: workoutID, dry: false) }

    public func tendStatus(workoutID: String) async throws -> WorkoutTend? { try await tendStatus(workoutID: workoutID, dry: false) }

    /// A dry tend reports what a real one would do now, changes nothing, and doesn't use up the workout's one tend.
    public func startTend(workoutID: String, dry: Bool) async throws -> WorkoutTend {
        try decode(WorkoutTend.self, from: try await send("POST", url("workouts", workoutID, "tend"), query: Self.query(dry: dry), body: Data("{}".utf8), timeout: 30))
    }

    public func tendStatus(workoutID: String, dry: Bool) async throws -> WorkoutTend? {
        do {
            return try decode(WorkoutTend.self, from: try await send("GET", url("workouts", workoutID, "tend"), query: Self.query(dry: dry), timeout: 30))
        } catch TendingError.server(404, _) {
            return nil
        }
    }

    private static func query(dry: Bool) -> [URLQueryItem] { dry ? [URLQueryItem(name: "dry", value: "1")] : [] }

    public func playlists() async throws -> [TendPlaylist] {
        let data = try await send("GET", url("playlists"), timeout: 60)
        if let list = try? JSONDecoder().decode([TendPlaylist].self, from: data) { return list }
        return try decode(Wrapped.self, from: data).playlists
    }

    public func tend(playlistID: String, dry: Bool) async throws -> TendRun {
        // A run can take minutes. It has no once-only key, so it is never sent twice.
        try decode(TendRun.self, from: try await send("POST", url("playlists", playlistID, "tend"), query: Self.query(dry: dry), body: Data("{}".utf8), timeout: 240, once: true))
    }

    /// The base address followed by these path components, each encoded so an id stays one component.
    private func url(_ components: String...) -> URL {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove("/")
        var comps = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        var path = comps.percentEncodedPath
        while path.hasSuffix("/") { path.removeLast() }
        comps.percentEncodedPath = path + components.map { "/" + $0.addingPercentEncoding(withAllowedCharacters: allowed)! }.joined()
        return comps.url!
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) } catch {
            throw TendingError.server(status: 200, message: "unexpected reply")
        }
    }

    /// `once` marks a request that must not be repeated: when it may have arrived and no answer came, that is `unanswered`.
    private func send(_ method: String, _ url: URL, query: [URLQueryItem] = [], body: Data? = nil, timeout: TimeInterval, once: Bool = false) async throws -> Data {
        var comps = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        if !query.isEmpty { comps.queryItems = query }
        var req = URLRequest(url: comps.url!)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let hostHeader { req.setValue(hostHeader, forHTTPHeaderField: "Host") }
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        req.timeoutInterval = timeout
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: req) } catch let error as URLError {
            if once, error.code == .timedOut || error.code == .networkConnectionLost { throw TendingError.unanswered }
            switch error.code {
            case .notConnectedToInternet, .timedOut, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost,
                 .dnsLookupFailed, .dataNotAllowed, .cancelled:
                throw TendingError.unreachable
            default:
                throw TendingError.server(status: 0, message: "network error \(error.code.rawValue)")
            }
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        // A gateway that gave up waiting says nothing about the server behind it: the request may be running there.
        if once, status == 502 || status == 504 { throw TendingError.unanswered }
        guard (200..<300).contains(status) else { throw TendingError.server(status: status, message: String(decoding: data, as: UTF8.self)) }
        return data
    }
}
