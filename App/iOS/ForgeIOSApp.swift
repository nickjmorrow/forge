import ForgeUI
import ForgeWidgetData
import SharedUI
import SwiftUI
import WidgetKit

@main
struct ForgeIOSApp: App {
    @State private var model: AppModel
    @State private var watch: PhoneWatchLink

    init() {
        SharedLook.current = SharedLook(appGroup: RoutinesWidget.appGroup)   // the look chosen in Settings
        SharedTheme.appDefault = .forge
        do {
            let model = try AppModel.openDefault(restAlerts: CombinedRestAlerts([LocalNotificationRestAlerts(), RestLiveActivity()]), health: HealthKitBridge())
            model.makeLocationFeed = { PhoneLocationFeed() }   // outdoor cardio sessions use the phone's GPS
            _model = State(initialValue: model)
            _watch = State(initialValue: PhoneWatchLink(model: model))
            // The Routines widget gets a fresh copy of what Today shows after every reload.
            model.afterShow = { [weak model] in model.map(Self.feedWidget) }
            Self.feedWidget(model)
        } catch { fatalError("Can't open the Forge database: \(error)") }
    }

    @Environment(\.scenePhase) private var scenePhase

    @MainActor private static func feedWidget(_ model: AppModel) {
        guard let store = RoutinesWidgetStore.shared else { return }
        do {
            if try store.write(model.routinesWidgetSnapshot()) { WidgetCenter.shared.reloadTimelines(ofKind: RoutinesWidget.kind) }
        } catch { AppLog.store.failed("writing the Routines widget", error) }
    }

    /// Saves the check-offs tapped in the widget since the app was last open, each for the day it was tapped.
    @MainActor private func saveWidgetMarks() async {
        guard let store = RoutinesWidgetStore.shared else { return }
        let saved = await model.applyWidgetMarks(store.pending())
        guard !saved.isEmpty else { return }
        do { try store.setPending(RoutinesWidget.remaining(store.pending(), after: saved)) } catch {
            AppLog.store.failed("clearing the Routines widget's saved marks", error)
        }
    }

    var body: some Scene {
        WindowGroup {
            PhoneRootView().environment(model)
                .onChange(of: model.routines) { watch.sendRoutines() }
                .onOpenURL { url in
                    // forge://start/<id> from the widget starts that routine; forge://today just opens the app.
                    if url.host() == "start", let id = url.pathComponents.last, id != "/" { model.startRoutine(id: id) }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await saveWidgetMarks() }
                Task { await model.syncHealth() }
                model.startAutoSync()
                watch.sendRoutines()
            } else {
                model.stopAutoSync()
                model.flushWorkoutDraft()
            }
        }
    }
}
