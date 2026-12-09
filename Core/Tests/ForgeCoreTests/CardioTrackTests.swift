import Testing
@testable import ForgeCore

@Suite struct CardioTrackTests {
    /// A point `meters` north of a start near the equator, at second `s`.
    private func north(_ meters: Double, _ s: Int64, accuracy: Double = 5) -> TrackPoint {
        TrackPoint(latitude: meters / 111_195, longitude: 0, at: s * 1000, accuracy: accuracy)
    }

    @Test func distanceAndPaceFromASteadyRun() throws {
        var t = CardioTrack(startedAt: 0)
        for s in stride(from: Int64(0), through: 300, by: 5) { t.add(north(Double(s) * 3, s)) }   // 3 m/s for 5 minutes
        #expect(abs(t.distanceMeters - 900) < 2)
        #expect(t.movingSeconds(at: 300_000) == 300)
        let pace = try #require(t.pace(at: 300_000))
        #expect(abs(pace - 333.3) < 1)   // 5:33 per km
    }

    @Test func pausesLeaveOutTimeAndDistance() {
        var t = CardioTrack(startedAt: 0)
        t.add(north(0, 0)); t.add(north(100, 40))
        t.pause(at: 40_000)
        t.add(north(400, 100))                 // walked away while paused: not counted
        #expect(t.movingSeconds(at: 100_000) == 40)
        t.resume(at: 100_000)
        t.add(north(400, 101)); t.add(north(500, 140))
        #expect(abs(t.distanceMeters - 200) < 1)
        #expect(t.movingSeconds(at: 140_000) == 80)
    }

    @Test func poorFixesAndJumpsAreLeftOut() {
        var t = CardioTrack(startedAt: 0)
        t.add(north(0, 0))
        t.add(north(50, 10, accuracy: 80))     // too inaccurate
        t.add(north(500, 20))                  // 50 m/s: a jump
        t.add(north(40, 20))
        #expect(abs(t.distanceMeters - 40) < 1)
        #expect(t.pace(at: 20_000) != nil)
    }
}
