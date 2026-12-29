import ForgeWidgetData
import SharedUI
import SwiftUI
#if canImport(WidgetKit)
import WidgetKit
#endif

extension AppModel {
    /// Forge's theme in the look chosen now; reading the revision draws the screens again when the look changes.
    var theme: SharedTheme {
        _ = lookRevision
        return .forge
    }
}

/// Settings: which of SharedUI's looks the home-screen widget wears. Forge's screens are meant to stay as they are
/// in every look (decided 2026-12-29): the pin stays below the SharedUI release that gives Forge cold winter
/// screens, and a look's small hue shift cannot be seen on the near-black theme.
struct LookSection: View {
    @Environment(AppModel.self) private var model
    @State private var chosen = SharedLook.current.id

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
        SharedLook.save(id, appGroup: RoutinesWidget.appGroup)
        if let look = SharedLook.named(id) { SharedLook.current = look }
        model.lookRevision += 1
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}
