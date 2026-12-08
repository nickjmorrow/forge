import ForgeCore
import SharedUI
import SwiftUI

/// Home of the Workout tab when nothing is in progress: this week against the plan, routines to start from, guides to read,
/// then the last weeks at a glance.
public struct StartWorkoutView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: EditTarget?
    @State private var deleting: Routine?

    public init() {}

    private struct EditTarget: Identifiable { let routine: Routine?; var id: String { routine?.id ?? "new" } }

    public var body: some View {
        NavigationStack {
            List {
                if model.exercises.isEmpty && model.routines.isEmpty && model.workouts.isEmpty {
                    Section {
                        VStack(alignment: .leading, spacing: Space.m) {
                            Label("Welcome to Forge", systemImage: "flame.fill").textRole(.headline).foregroundStyle(ThemeColor.accent)
                            Text("Bring your history over from Hevy (Settings → Hevy), or start with a set of common exercises and build your own workouts.")
                                .textRole(.secondary).foregroundStyle(ThemeColor.dim)
                            Button("Add starter exercises") { model.addStarterLibrary() }.buttonStyle(.secondary(fills: false))
                        }
                        .padding(.vertical, Space.xs)
                    }.listRowBackground(ThemeColor.card.view)
                }
                PlanWeekSection()
                Section("Workouts") {
                    ForEach(model.routines) { r in
                        HStack(spacing: Space.m) {
                            Button { model.startWorkout(routine: r) } label: {
                                HStack(spacing: Space.m) {
                                    IconTile(systemImage: r.shownIcon).accessibilityHidden(true)
                                    VStack(alignment: .leading, spacing: Space.xs) {
                                        Text(r.title).textRole(.headline).foregroundStyle(ThemeColor.text)
                                        Text(r.exercises.map { model.name(for: $0.exerciseID) }.prefix(4).joined(separator: ", ") + (r.exercises.count > 4 ? "…" : ""))
                                            .textRole(.caption).foregroundStyle(ThemeColor.dim).lineLimit(2)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.pressable)
                            .accessibilityHint("Starts this workout")
                            // The whole row starts the workout too; the pill is the visible cue, so VoiceOver hears the row once.
                            Button("Start") { model.startWorkout(routine: r) }
                                .buttonStyle(.primary(compact: true, capsule: true))
                                .accessibilityHidden(true)
                        }
                        .contextMenu {
                            Button("Edit", systemImage: "pencil") { editing = EditTarget(routine: r) }
                            Button("Duplicate", systemImage: "plus.square.on.square") { model.duplicateRoutine(id: r.id) }
                            Button("Delete", systemImage: "trash", role: .destructive) { deleting = r }
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) { deleting = r }.tint(ThemeColor.danger)
                            Button("Edit") { editing = EditTarget(routine: r) }.tint(ThemeColor.info)
                        }
                    }
                    .onMove { source, destination in
                        var ids = model.routines.map(\.id)
                        ids.move(fromOffsets: source, toOffset: destination)
                        model.reorderRoutines(ids)
                    }
                    Button { editing = EditTarget(routine: nil) } label: { Label("New Workout", systemImage: "plus") }
                }.listRowBackground(ThemeColor.card.view)
                GuidesHomeSection()
                if !model.workouts.isEmpty {
                    Section {
                        WeeklyActivityView()
                            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                    }.listRowBackground(Color.clear)
                }
            }
            .listSurface()
            .guideDestinations()
            .navigationTitle("Workout")
            .toolbar {
                #if os(iOS)
                ToolbarItem(placement: .primaryAction) { EditButton() }
                #endif
            }
            .sheet(item: $editing) { RoutineEditorView(routine: $0.routine) }
            .confirmationDialog("Delete \(deleting?.title ?? "workout")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible) {
                Button("Delete Workout", role: .destructive) { if let r = deleting { model.deleteRoutine(id: r.id) } }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Past workouts from it are kept.") }
        }
    }
}
