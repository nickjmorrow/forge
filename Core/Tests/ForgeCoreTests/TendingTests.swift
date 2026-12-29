import Foundation
import Testing
@testable import ForgeCore

private func databasePath() throws -> String {
    let dir = NSTemporaryDirectory() + "forge-tend-\(UUID().uuidString)"
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    return dir + "/forge.sqlite"
}

private final class TendStub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var requests: [URLRequest] = []
    nonisolated(unsafe) static var sent: [String] = []
    nonisolated(unsafe) static var status = 200
    nonisolated(unsafe) static var body = "[]"
    nonisolated(unsafe) static var failure: URLError.Code?

    static func reset(status: Int = 200, body: String = "[]", failure: URLError.Code? = nil) {
        requests = []; sent = []; Self.status = status; Self.body = body; Self.failure = failure
    }

    override static func canInit(with _: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requests.append(request)
        Self.sent.append(Self.text(request.httpBodyStream))
        if let code = Self.failure {
            client?.urlProtocol(self, didFailWithError: URLError(code))
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}

    /// A request's body reaches a URLProtocol as a stream.
    private static func text(_ stream: InputStream?) -> String {
        guard let stream else { return "" }
        stream.open()
        defer { stream.close() }
        var data = Data(), buffer = [UInt8](repeating: 0, count: 1024)
        while case let n = stream.read(&buffer, maxLength: buffer.count), n > 0 { data.append(buffer, count: n) }
        return String(decoding: data, as: UTF8.self)
    }
}

@Suite struct TendingStorageTests {
    @Test func configRoundTripsPrivatelyAndCanBeRemoved() throws {
        let path = try databasePath()
        #expect(TendingConfig.load(besideDatabaseAt: path) == nil)
        let config = TendingConfig(url: URL(string: "https://tend.example")!, token: "t", hostHeader: "tend.example:8000")
        try config.save(besideDatabaseAt: path)
        #expect(TendingConfig.load(besideDatabaseAt: path) == config)
        let attributes = try FileManager.default.attributesOfItem(atPath: TendingConfig.file(besideDatabaseAt: path).path)
        #expect(attributes[.posixPermissions] as? Int == 0o600)
        try TendingConfig.delete(besideDatabaseAt: path)
        try TendingConfig.delete(besideDatabaseAt: path)
        #expect(TendingConfig.load(besideDatabaseAt: path) == nil)
    }

    @Test func aWorkoutIsQueuedOnceAndOutlivesARelaunch() throws {
        let file = TendQueue.file(besideDatabaseAt: try databasePath())
        var queue = TendQueue(file: file)
        var added = [queue.enqueue("a"), queue.enqueue("a")]
        queue.update("a") { $0.state = .done("1 cut") }
        added.append(queue.enqueue("a"))
        #expect(added == [true, false, false])
        let reopened = TendQueue(file: file)
        #expect(reopened.entries.map(\.workoutID) == ["a"])
        #expect(reopened.entry("a")?.state == .done("1 cut"))
    }

    @Test func onlyTheNewestFiveHundredAreKept() {
        var queue = TendQueue(file: nil)
        for i in 0..<510 { queue.enqueue("w\(i)") }
        #expect(queue.entries.count == TendQueue.limit && TendQueue.limit == 500)
        #expect(queue.entries.first?.workoutID == "w10" && queue.entries.last?.workoutID == "w509")
    }

    @Test func aCorruptFileStartsEmpty() throws {
        let file = TendQueue.file(besideDatabaseAt: try databasePath())
        try Data("not json".utf8).write(to: file)
        var queue = TendQueue(file: file)
        #expect(queue.entries.isEmpty)
        queue.enqueue("a")
        #expect(TendQueue(file: file).entries.count == 1)
    }

    @Test func theSummaryLineListsOnlyWhatChanged() {
        #expect(TendRun.Summary(cut: 3, rested: 2, added: 4).line == "3 cut · 2 rested · 4 added")
        #expect(TendRun.Summary(new: 2, returned: 1, probation: 1).line == "2 new · 1 returned · 1 on probation")
        #expect(TendRun.Summary().line == "Nothing to change")
    }
}

@Suite(.serialized) struct HTTPTendingTests {
    private func client(hostHeader: String? = nil) -> HTTPPlaylistTending {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TendStub.self]
        return HTTPPlaylistTending(baseURL: URL(string: "https://tend.example/api")!, token: "tok", hostHeader: hostHeader, session: URLSession(configuration: config))
    }

    @Test func readsBothShapesOfThePlaylistList() async throws {
        let list = #"[{"id":"p1","name":"Gym Mix","tendAfterWorkout":true,"extra":1},{"id":"p2","name":"Quiet"}]"#
        let expected = [TendPlaylist(id: "p1", name: "Gym Mix", tendAfterWorkout: true), TendPlaylist(id: "p2", name: "Quiet")]
        for body in [list, #"{"playlists":\#(list)}"#] {
            TendStub.reset(body: body)
            #expect(try await client(hostHeader: "tend.example").playlists() == expected)
        }
        let request = try #require(TendStub.requests.last)
        #expect(request.httpMethod == "GET" && request.url?.path == "/api/playlists")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
        #expect(request.value(forHTTPHeaderField: "Host") == "tend.example")
    }

    @Test func startingPostsAnEmptyObjectToTheWorkoutsPath() async throws {
        TendStub.reset(status: 202, body: #"{"workoutId":"a b/c","status":"running","playlists":[]}"#)
        let tend = try await client(hostHeader: "tend.example").startTend(workoutID: "a b/c")
        #expect(tend == WorkoutTend(workoutID: "a b/c", status: .running))
        let request = try #require(TendStub.requests.last)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://tend.example/api/workouts/a%20b%2Fc/tend")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "Host") == "tend.example")
        #expect(TendStub.sent.last == "{}")
    }

    @Test func theStatusIsReadAndAnUnknownWorkoutIsNil() async throws {
        TendStub.reset(body: """
        {"workoutId":"w1","status":"done","playlists":[
          {"playlistId":"p1","name":"Gym Mix","status":"done","reason":null,"run":{"id":"r1","summary":{"cut":3,"rested":2,"added":4}}},
          {"playlistId":"p2","status":"skipped","reason":"tended recently","run":null,"extra":true}]}
        """)
        let tend = try #require(try await client().tendStatus(workoutID: "w1"))
        #expect(tend.status == .done && tend.playlists.map(\.status) == [.done, .skipped])
        #expect(tend.line == "3 cut · 2 rested · 4 added\ntended recently")
        #expect(TendStub.requests.last?.httpMethod == "GET" && TendStub.requests.last?.url?.path == "/api/workouts/w1/tend")
        TendStub.reset(status: 404, body: "not found")
        #expect(try await client().tendStatus(workoutID: "w1") == nil)
        await #expect(throws: TendingError.server(status: 404, message: "not found")) { try await client().startTend(workoutID: "w1") }
    }

    @Test func tendingOnePlaylistPostsOnlyTheDryQueryItem() async throws {
        TendStub.reset(body: #"{"id":"r1","playlistName":"Gym Mix","dry":true,"summary":{"cut":3}}"#)
        let run = try await client().tend(playlistID: "p1", dry: true)
        #expect(run == TendRun(id: "r1", playlistName: "Gym Mix", dry: true, summary: TendRun.Summary(cut: 3)))
        var request = try #require(TendStub.requests.last)
        #expect(request.httpMethod == "POST" && request.url?.path == "/api/playlists/p1/tend")
        #expect(request.url?.query == "dry=1")
        #expect(request.timeoutInterval == 240 && TendStub.sent.last == "{}")
        _ = try await client().tend(playlistID: "p1", dry: false)
        request = try #require(TendStub.requests.last)
        #expect(request.url?.query == nil)
    }

    @Test func aDryTendAddsTheDryQueryItemToBothWorkoutCalls() async throws {
        TendStub.reset(body: #"{"workoutId":"w1","status":"running","dry":true,"playlists":[]}"#)
        _ = try await client().startTend(workoutID: "w1", dry: true)
        #expect(TendStub.requests.last?.httpMethod == "POST" && TendStub.requests.last?.url?.absoluteString == "https://tend.example/api/workouts/w1/tend?dry=1")
        _ = try await client().tendStatus(workoutID: "w1", dry: true)
        #expect(TendStub.requests.last?.httpMethod == "GET" && TendStub.requests.last?.url?.query == "dry=1")
        _ = try await client().startTend(workoutID: "w1")
        #expect(TendStub.requests.last?.url?.query == nil)
    }

    /// A Tend Now that timed out may have arrived, so it is "no answer", never "can't reach" (which invites a second try).
    @Test func aTendNowThatTimesOutIsUnansweredAndAWorkoutCallIsUnreachable() async {
        TendStub.reset(failure: .timedOut)
        await #expect(throws: TendingError.unanswered) { try await client().tend(playlistID: "p1", dry: false) }
        await #expect(throws: TendingError.unreachable) { try await client().startTend(workoutID: "w1") }
        TendStub.reset(failure: .cannotConnectToHost)
        await #expect(throws: TendingError.unreachable) { try await client().tend(playlistID: "p1", dry: false) }
    }

    /// A gateway's "no answer from the server behind me" is the same doubt as a timeout: the tend may be running.
    @Test(arguments: [502, 504]) func aTendNowAGatewayGaveUpOnIsUnanswered(_ status: Int) async {
        TendStub.reset(status: status, body: "gateway timeout")
        await #expect(throws: TendingError.unanswered) { try await client().tend(playlistID: "p1", dry: false) }
        await #expect(throws: TendingError.server(status: status, message: "gateway timeout")) { try await client().startTend(workoutID: "w1") }
        TendStub.reset(status: 500, body: "boom")
        await #expect(throws: TendingError.server(status: 500, message: "boom")) { try await client().tend(playlistID: "p1", dry: false) }
    }

    @Test func aSkipReasonIsShownAsSentAndKeptBesideTheCounts() {
        let tended = WorkoutTend.Playlist(playlistID: "p1", name: "Gym Mix", status: .done, run: .init(id: "r", summary: TendRun.Summary(cut: 3, added: 4)))
        let skipped = WorkoutTend.Playlist(playlistID: "p2", name: "Quiet", status: .skipped, reason: "Tended 2 days ago.")
        #expect(WorkoutTend(workoutID: "w", status: .done, playlists: [tended, skipped]).line == "3 cut · 4 added\nTended 2 days ago.")
        #expect(WorkoutTend(workoutID: "w", status: .done, playlists: [skipped]).line == "Tended 2 days ago.")
        #expect(WorkoutTend(workoutID: "w", status: .done, playlists: [.init(playlistID: "p3", name: "X", status: .skipped)]).line == "Skipped")
    }

    @Test func aRefusalIsAServerErrorAndNoNetworkIsUnreachable() async {
        TendStub.reset(status: 401, body: "unauthorized")
        await #expect(throws: TendingError.server(status: 401, message: "unauthorized")) { try await client().playlists() }
        TendStub.reset(failure: .notConnectedToInternet)
        await #expect(throws: TendingError.unreachable) { try await client().startTend(workoutID: "w1") }
    }
}

@Suite struct WorkoutTendTests {
    private func decode(_ json: String) throws -> WorkoutTend { try JSONDecoder().decode(WorkoutTend.self, from: Data(json.utf8)) }

    @Test func theLineSaysWhatCameOfIt() throws {
        #expect(try decode(#"{"status":"nothing"}"#).line == "No playlist is marked to tend after a workout")
        #expect(try decode(#"{"status":"done","playlists":[{"status":"done","run":{"id":"r"}}]}"#).line == "Nothing to change")
        #expect(try decode(#"{"status":"done","playlists":[{"status":"skipped","reason":"tended recently"}]}"#).line == "tended recently")
        #expect(try decode(#"{"status":"done","playlists":[{"status":"skipped"}]}"#).line == "Skipped")
        #expect(try decode(#"{"status":"failed","playlists":[{"status":"failed","reason":"no access"}]}"#).line == "no access")
        #expect(try decode(#"{"status":"failed"}"#).line == "The tend failed")
    }

    @Test func anUnknownStatusIsReadSensibly() throws {
        #expect(try decode(#"{"status":"paused","playlists":[{"status":"waiting-room"}]}"#).status == .running)
        #expect(try decode(#"{"status":"paused","playlists":[{"status":"failed"}]}"#).status == .failed)
        #expect(try decode("{}").status == .running)
    }
}

/// A dry tend against a real server, run only when asked for:
/// `FORGE_TEND_LIVE=<file with {"url", "token"}> swift test --filter LiveTend`. It changes nothing there and prints counts only.
@Suite struct LiveTend {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FORGE_TEND_LIVE"] != nil), .timeLimit(.minutes(6)))
    func aDryTendOfAnInventedWorkoutRunsToAnEnd() async throws {
        let file = URL(fileURLWithPath: ProcessInfo.processInfo.environment["FORGE_TEND_LIVE"] ?? "")
        let config = try JSONDecoder().decode(TendingConfig.self, from: Data(contentsOf: file))
        let client = HTTPPlaylistTending(baseURL: config.url, token: config.token, hostHeader: config.hostHeader)
        let id = "forge-dry-check-\(Int(Date().timeIntervalSince1970))"
        var tend = try await client.startTend(workoutID: id, dry: true)
        var polls = 0
        while tend.status == .running, polls < 100 {
            try await Task.sleep(for: .seconds(3))
            tend = try #require(try await client.tendStatus(workoutID: id, dry: true))
            polls += 1
        }
        print("live dry tend: status \(tend.status), \(tend.playlists.count) playlist(s) \(tend.playlists.map(\.status)), \(polls) polls, line: \(tend.line)")
        #expect(tend.status == .done || tend.status == .nothing)
    }
}
