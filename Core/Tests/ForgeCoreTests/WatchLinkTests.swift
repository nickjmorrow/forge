import Testing
@testable import ForgeCore

@Suite struct WatchLinkTests {
    @Test func routinesAndRunsSurviveTheTripBetweenPhoneAndWatch() throws {
        let routine = Routine(title: "Running (Outdoor)", exercises: [ExerciseBlock(exerciseID: "run")], kind: .cardio, place: .outdoor)
        let context = WatchLink.Context(routines: [routine], usesMiles: true)
        #expect(WatchLink.context(from: try WatchLink.message(context)) == context)
        #expect(context.unitMeters == 1609.344)

        var track = CardioTrack(startedAt: 0)
        track.add(TrackPoint(latitude: 0, longitude: 0, at: 0))
        track.add(TrackPoint(latitude: 0.001, longitude: 0, at: 40000))
        let run = track.workout(routine: routine, place: .outdoor, endedAt: 40000)
        #expect(WatchLink.workout(from: try WatchLink.message(run)) == run)
        #expect(WatchLink.workout(from: ["other": 1]) == nil)
    }
}
