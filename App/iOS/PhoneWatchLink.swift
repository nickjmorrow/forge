import ForgeCore
import ForgeUI
import Foundation
import WatchConnectivity

/// The phone's end of the Watch link: sends the cardio entries and the distance unit, and saves runs the Watch finishes.
@MainActor
final class PhoneWatchLink: NSObject, WCSessionDelegate {
    private let model: AppModel

    init(model: AppModel) {
        self.model = model
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Sends the latest cardio entries; WatchConnectivity keeps only the newest, so calling it often is fine.
    func sendRoutines() {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated, WCSession.default.isWatchAppInstalled else { return }
        let context = WatchLink.Context(routines: model.routines(.cardio), usesMiles: model.unit == .lb)
        do { try WCSession.default.updateApplicationContext(WatchLink.message(context)) } catch {
            ForgeLog.sync.error("sending routines to the Watch failed: \(ForgeLog.kind(error), privacy: .public)")
        }
    }

    nonisolated func session(_: WCSession, activationDidCompleteWith _: WCSessionActivationState, error _: Error?) {
        Task { @MainActor in self.sendRoutines() }
    }

    nonisolated func session(_: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let run = WatchLink.workout(from: userInfo) else { return }
        Task { @MainActor in await self.model.saveWatchRun(run) }
    }

    /// The Watch app was just installed (or the Watch changed): it has no entries yet.
    nonisolated func sessionWatchStateDidChange(_: WCSession) {
        Task { @MainActor in self.sendRoutines() }
    }

    nonisolated func sessionDidBecomeInactive(_: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}
