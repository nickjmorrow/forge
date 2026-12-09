import SharedUI
import SwiftUI

/// The iPhone app: three tabs; the Workout tab turns into the live workout while one is in progress.
public struct PhoneRootView: View {
    @Environment(AppModel.self) private var model

    public init() {}

    public var body: some View {
        @Bindable var model = model
        TabView {
            Tab("Workout", systemImage: "figure.strengthtraining.traditional") {
                if let session = model.session {
                    ActiveWorkoutView(session: session)
                } else if let cardio = model.cardio {
                    CardioSessionView(session: cardio)
                } else {
                    StartWorkoutView()
                }
            }
            Tab("History", systemImage: "clock") { HistoryView() }
            Tab("Settings", systemImage: "gearshape") { SettingsView() }
        }
        .sharedTheme(.forge)
        .sheet(item: $model.lastSummary) { FinishSummaryView(summary: $0).sharedTheme(.forge) }
        .sheet(item: $model.lastCardio) { CardioSummaryView(workout: $0).sharedTheme(.forge) }
    }
}
