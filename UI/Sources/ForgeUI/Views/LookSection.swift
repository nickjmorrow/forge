import ForgeWidgetData
import SharedUI
import SwiftUI
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Where the chosen look goes. Forge's screens stay as they are in every look (decided 2026-12-29), whatever any
/// SharedUI version puts in a look: the app itself always draws in the standard look, and the look picked in
/// Settings is only stored where the home-screen widget and the rest timer's Live Activity read it.
public enum ForgeLook {
    /// Called once when the app starts, before any view is drawn.
    public static func startApp() {
        SharedLook.current = .standard
        SharedTheme.appDefault = .forge
    }

    /// The look stored for the widgets.
    public static func chosen(appGroup: String) -> SharedLook.ID { SharedLook(appGroup: appGroup).id }

    /// Stores a look for the widgets. The app's own look is left alone.
    public static func choose(_ id: SharedLook.ID, appGroup: String) { SharedLook.save(id, appGroup: appGroup) }
}

/// Settings: which of SharedUI's looks the home-screen widget wears.
struct LookSection: View {
    @State private var chosen = ForgeLook.chosen(appGroup: RoutinesWidget.appGroup)

    var body: some View {
        let looks = SharedLook.all
        if looks.count > 1 {
            Section {
                PickerRow("Theme", selection: Binding(get: { chosen }, set: choose), options: looks.map(\.id)) { id in
                    looks.first { $0.id == id }?.name ?? id.rawValue
                }
            } header: { Text("Appearance") } footer: {
                Text("Changes the home-screen widget. The app's screens stay as they are.")
            }
            .listRowBackground(ThemeColor.card.view)
        }
    }

    private func choose(_ id: SharedLook.ID) {
        chosen = id
        ForgeLook.choose(id, appGroup: RoutinesWidget.appGroup)
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}
