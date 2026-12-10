import ForgeCore
import Foundation
import HealthKit
import WatchConnectivity

/// The Watch's state: the cardio routines the phone sent (kept in a file so they're there without the phone), the run
/// going on, and the last one finished. Finished runs go to the phone, which saves and syncs them.
@Observable @MainActor
final class WatchModel: NSObject {
    private(set) var context: WatchLink.Context
    private(set) var run: WatchRun?
    private(set) var finished: Workout?
    private let health = HKHealthStore()
    private let file = URL.documentsDirectory.appending(path: "context.json")

    override init() {
        context = (try? Data(contentsOf: URL.documentsDirectory.appending(path: "context.json")))
            .flatMap { try? JSONDecoder().decode(WatchLink.Context.self, from: $0) } ?? WatchLink.Context(routines: [], usesMiles: true)
        super.init()
        #if DEBUG
            // Lets a headless simulator check reach the live screen: `simctl launch … -startFirstRun`.
            if ProcessInfo.processInfo.arguments.contains("-startFirstRun"), let first = context.routines.first { start(first, asksHealth: false) }
        #endif
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func start(_ routine: Routine, asksHealth: Bool = true) {
        guard run == nil else { return }
        let place = routine.place ?? .outdoor
        let run = WatchRun(routine: routine, place: place, unitMeters: context.unitMeters, store: health)
        self.run = run
        guard asksHealth else { return run.start() }
        // The workout session needs the answer first: started before it, the first run silently gets no heart rate.
        let heart = HKQuantityType(.heartRate)
        let shares: Set<HKSampleType> = [HKObjectType.workoutType(), HKSeriesType.workoutRoute(), heart,
                                         HKQuantityType(.distanceWalkingRunning), HKQuantityType(.activeEnergyBurned)]
        health.requestAuthorization(toShare: shares, read: [heart]) { _, _ in
            Task { @MainActor in run.start() }
        }
    }

    func end() {
        guard let run else { return }
        let workout = run.end()
        self.run = nil
        finished = workout
        do { try WCSession.default.transferUserInfo(WatchLink.message(workout)) } catch {
            ForgeLog.sync.error("sending run \(workout.id, privacy: .public) to the phone failed: \(ForgeLog.kind(error), privacy: .public)")
        }
    }

    func closeSummary() { finished = nil }

    fileprivate func take(_ received: WatchLink.Context) {
        context = received
        do { try JSONEncoder().encode(received).write(to: file, options: .atomic) } catch {
            // The routines stay on screen; only the copy for the next launch is missing.
            ForgeLog.store.error("saving the routines from the phone failed: \(ForgeLog.kind(error), privacy: .public)")
        }
    }
}

extension WatchModel: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith _: WCSessionActivationState, error _: Error?) {
        let latest = WatchLink.context(from: session.receivedApplicationContext)
        Task { @MainActor in if let latest { self.take(latest) } }
    }

    nonisolated func session(_: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let latest = WatchLink.context(from: applicationContext)
        Task { @MainActor in if let latest { self.take(latest) } }
    }
}
