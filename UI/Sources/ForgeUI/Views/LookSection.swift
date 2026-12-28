import ForgeWidgetData
import SharedUI
import SwiftUI
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Settings: which of SharedUI's looks the app wears. A look restyles what it covers (today the home-screen widget's
/// plate; the screens keep Forge's own colours in every look), so the picker gains reach as the looks do. The widget
/// changes at once; anything on screen follows the next time the app opens (SharedUI reads the look at launch).
struct LookSection: View {
    @State private var chosen = SharedLook.current.id

    var body: some View {
        let looks = SharedLook.all
        if looks.count > 1 {
            Section {
                PickerRow("Theme", selection: Binding(get: { chosen }, set: choose), options: looks.map(\.id)) { id in
                    looks.first { $0.id == id }?.name ?? id.rawValue
                }
            } header: { Text("Appearance") } footer: {
                Text("Changes the look of the home-screen widget.")
            }
            .listRowBackground(ThemeColor.card.view)
        }
    }

    private func choose(_ id: SharedLook.ID) {
        chosen = id
        SharedLook.save(id, appGroup: RoutinesWidget.appGroup)
        if let look = SharedLook.named(id) { SharedLook.current = look }
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}
