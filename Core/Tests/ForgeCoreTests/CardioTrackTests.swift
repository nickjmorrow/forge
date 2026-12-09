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

    @Test func aTypedTimeIsWhereTheStopwatchCarriesOnFrom() {
        var t = CardioTrack(startedAt: 0)
        t.setMovingSeconds(1200, at: 10_000)          // 20 minutes typed ten seconds in
        #expect(t.movingSeconds(at: 10_000) == 1200)
        #expect(t.movingSeconds(at: 70_000) == 1260)  // still running
        t.pause(at: 70_000)
        t.setMovingSeconds(1500, at: 80_000)          // typed again while paused: it stays there
        #expect(t.movingSeconds(at: 200_000) == 1500)
        t.resume(at: 200_000)
        #expect(t.movingSeconds(at: 230_000) == 1530)
    }

    @Test func aTypedDistanceIsKeptAndFixesAddToIt() {
        var t = CardioTrack(startedAt: 0)
        t.setDistance(meters: 3000)
        t.add(north(0, 0)); t.add(north(100, 30))
        #expect(abs(t.distanceMeters - 3100) < 1)
    }

    @Test func timeAndDistanceTypedIndoorsAreSaved() {
        var t = CardioTrack(startedAt: 0)
        t.pause(at: 0)
        t.setMovingSeconds(1800, at: 5000)
        t.setDistance(meters: 5000)
        let routine = Routine(title: "Treadmill", exercises: [ExerciseBlock(exerciseID: "run")])
        let set = t.workout(routine: routine, place: .indoor, endedAt: 9000).exercises.first?.sets.first
        #expect(set?.durationSeconds == 1800)
        #expect(set?.distanceMeters == 5000)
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

    @Test func splitsAreTheTimeForEachWholeMileAndTheRest() {
        // 1 mile at 4 m/s, then 1 mile at 2 m/s, then 200 m more at 2 m/s: made-up points every 10 s.
        var t = CardioTrack(startedAt: 0)
        var meters = 0.0, s: Int64 = 0
        while meters < 2 * 1609.344 + 200 {
            t.add(north(meters, s))
            meters += meters < 1609.344 ? 40 : 20
            s += 10
        }
        let splits = Splits.of(t.points, unitMeters: 1609.344)
        #expect(splits.count == 3)
        #expect(abs(splits[0].seconds - 1609.344 / 4) < 5)
        #expect(abs(splits[1].seconds - 1609.344 / 2) < 10)   // its first 30 m were still at 4 m/s
        #expect(abs(splits[2].meters - 200) < 25 && splits[2].meters < 1609)
    }

    @Test func aPauseInTheMiddleLeavesItsGapOutOfTheSplits() {
        var t = CardioTrack(startedAt: 0)
        t.add(north(0, 0)); t.add(north(500, 125))      // 4 m/s
        t.pause(at: 125_000)
        t.resume(at: 725_000)                          // ten minutes stopped, 300 m away
        t.add(north(800, 725)); t.add(north(1300, 850))
        #expect(t.points[2].resumed == true && t.points[1].resumed == nil)
        let km = Splits.of(t.points, unitMeters: 1000)
        #expect(km.count == 1 && abs(km[0].seconds - 250) < 1)   // 1000 m in 250 s, the stop left out
    }

    @Test func autoPauseWaitsFiveStoppedSecondsAndResumesOnAWalk() {
        var a = AutoPause()
        #expect(a.update(speed: 3, at: 0, isPaused: false) == nil)
        #expect(a.update(speed: 0.2, at: 1000, isPaused: false) == nil)
        #expect(a.update(speed: 0.1, at: 4000, isPaused: false) == nil)       // 3 s stopped: not yet
        #expect(a.update(speed: 0.1, at: 6000, isPaused: false) == .pause)    // 5 s
        #expect(a.update(speed: 0.9, at: 7000, isPaused: true) == nil)        // shuffling
        #expect(a.update(speed: 1.5, at: 8000, isPaused: true) == .resume)
        #expect(a.update(speed: nil, at: 9000, isPaused: false) == nil)       // no speed: no change
    }

    @Test func autoPauseNeverEndsAPauseTheRunnerChose() {
        var a = AutoPause()
        #expect(a.update(speed: 3, at: 0, isPaused: true) == nil)
        #expect(a.update(speed: 0.1, at: 1000, isPaused: false) == nil)
        #expect(a.update(speed: 0.1, at: 3000, isPaused: false) == nil)
        #expect(a.update(speed: 3, at: 4000, isPaused: false) == nil)         // moved off before 5 s: no pause
        #expect(a.update(speed: 0.1, at: 5000, isPaused: false) == nil)
        #expect(a.update(speed: 0.1, at: 9000, isPaused: false) == nil)
    }
}
