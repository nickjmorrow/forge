import ForgeCore
import SharedUI
import SwiftUI

@main
struct ForgeWatchApp: App {
    @State private var model = WatchModel()

    init() { SharedTheme.appDefault = .forge }

    var body: some Scene {
        WindowGroup {
            WatchRootView().environment(model).sharedTheme(.forge)
        }
    }
}

/// Picks a run, shows it live while it runs, then its summary.
struct WatchRootView: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        if let run = model.run {
            LiveRunView(run: run)
        } else if let done = model.finished {
            RunSummaryView(workout: done, unitMeters: model.context.unitMeters)
        } else {
            NavigationStack { RunListView() }
        }
    }
}
