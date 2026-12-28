#if os(macOS)
import SharedUI
import SwiftUI

/// The Mac app: a sidebar for reviewing data and managing routines, guides and the library. Workouts are logged on the phone.
public struct MacRootView: View {
    @AppStorage("macSection") private var section: Section = .dashboard

    /// True while the open routine or guide has unsaved edits; switching sections then asks first.
    @Environment(AppModel.self) private var model
    @State private var routineHasUnsavedEdits = false
    @State private var guideHasUnsavedEdits = false
    @State private var pendingSection: Section?

    public init() {}

    enum Section: String, CaseIterable, Identifiable {
        case dashboard = "Dashboard", routines = "Routines", cardio = "Cardio", guides = "Mobility & Flexibility", history = "History", exercises = "Exercises",
             settings = "Settings"
        var id: String { rawValue }
        /// Shown in the sidebar. The raw values stay as they were because `@AppStorage("macSection")` saves them.
        var title: String {
            switch self {
            case .routines: return "Strength"
            case .guides: return "Routines"
            default: return rawValue
            }
        }
        var icon: String {
            switch self {
            case .dashboard: return "chart.bar.xaxis"
            case .routines: return "figure.strengthtraining.traditional"
            case .guides: return "figure.flexibility"
            case .cardio: return "figure.run"
            case .history: return "clock"
            case .exercises: return "dumbbell"
            case .settings: return "gearshape"
            }
        }
    }

    public var body: some View {
        NavigationSplitView {
            // The Library is everything kept to do again: strength workouts, cardio sessions, routines and the exercises.
            List(selection: Binding<Section?>(get: { section }, set: { if let s = $0 { open(s) } })) {
                ForEach([Section.dashboard, .history]) { s in Label(s.title, systemImage: s.icon).tag(s) }
                SwiftUI.Section("Library") {
                    ForEach([Section.routines, .cardio, .guides, .exercises]) { s in Label(s.title, systemImage: s.icon).tag(s) }
                }
                SwiftUI.Section {
                    Label(Section.settings.title, systemImage: Section.settings.icon).tag(Section.settings)
                }
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 190)
            .scrollContentBackground(.hidden)
            .background(ThemeColor.bar, ignoresSafeAreaEdges: .all)   // oxblood instead of the system's neutral sidebar gray
        } detail: {
            switch section {
            case .dashboard: DashboardView()
            case .routines: RoutinesView(kind: .strength, hasUnsavedEdits: $routineHasUnsavedEdits)
            case .cardio: RoutinesView(kind: .cardio, hasUnsavedEdits: $routineHasUnsavedEdits)
            case .guides: GuidesView(hasUnsavedEdits: $guideHasUnsavedEdits)
            case .history: HistoryView()
            case .exercises: ExerciseListView()
            case .settings: SettingsView()
            }
        }
        .holdsLiveReload(routineHasUnsavedEdits || guideHasUnsavedEdits)   // a new build waits while a draft is open
        .sharedTheme(model.theme)   // drawn again when the look changes in Settings
        .frame(minWidth: 900, minHeight: 600)
        .confirmationDialog("Discard your changes?", isPresented: Binding(get: { pendingSection != nil }, set: { if !$0 { pendingSection = nil } }),
                            titleVisibility: .visible) {
            Button("Discard Changes", role: .destructive) { if let s = pendingSection { section = s } }
            Button("Keep Editing", role: .cancel) {}
        } message: { Text(guideHasUnsavedEdits ? "This routine has edits that haven't been saved." : "This workout has edits that haven't been saved.") }
    }

    private func open(_ s: Section) {
        if (routineHasUnsavedEdits || guideHasUnsavedEdits) && s != section { pendingSection = s } else { section = s }
    }
}
#endif
