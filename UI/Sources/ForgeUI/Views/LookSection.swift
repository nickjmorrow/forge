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

/// Settings: which of SharedUI's looks the app wears. A look restyles the home-screen widget's plate and moves the
/// screens' grounds, lines and text to its hue; on Forge's near-black theme that is too small to see, and the warm
/// glow and accent stay (a winter theme for Forge is asked of SharedUI). Both are drawn again at once.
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
                Text("Changes the home-screen widget. The app's screens are dark in every theme, so they barely change yet.")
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
