import ForgeCore
import SharedUI
import SwiftUI

/// Home of the Workout tab when nothing is in progress: Strength workouts to start, Routines (mobility, flexibility and the
/// bodyweight list logged through the day), Cardio sessions to start indoors or outdoors, then the last weeks at a glance.
public struct StartWorkoutView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: EditTarget?
    @State private var deleting: Routine?
    /// The cardio session waiting for Indoor or Outdoor.
    @State private var startingCardio: Routine?

    public init() {}

    private struct EditTarget: Identifiable {
        let routine: Routine?
        var kind: RoutineKind = .strength
        var id: String { routine?.id ?? "new-\(kind.rawValue)" }
    }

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
                let strength = model.routines(.strength)
                Section("Strength") {
                    ForEach(strength) { r in routineRow(r) { model.startWorkout(routine: r) } }
                        .onMove { model.moveRoutines(in: strength.map(\.id), from: $0, to: $1) }
                    Button { editing = EditTarget(routine: nil) } label: { Label("New Workout", systemImage: "plus") }
                }.listRowBackground(ThemeColor.card.view)
                GuidesHomeSection()
                let cardio = model.routines(.cardio)
                Section("Cardio") {
                    ForEach(cardio) { r in routineRow(r) { startingCardio = r } }
                        .onMove { model.moveRoutines(in: cardio.map(\.id), from: $0, to: $1) }
                    Button { editing = EditTarget(routine: nil, kind: .cardio) } label: { Label("New Session", systemImage: "plus") }
                }.listRowBackground(ThemeColor.card.view)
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
            .sheet(item: $editing) { RoutineEditorView(routine: $0.routine, kind: $0.kind) }
            .confirmationDialog("Delete \(deleting?.title ?? "workout")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) { if let r = deleting { model.deleteRoutine(id: r.id) } }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Past sessions from it are kept.") }
            .confirmationDialog("Where are you going?", isPresented: Binding(get: { startingCardio != nil }, set: { if !$0 { startingCardio = nil } }),
                                titleVisibility: .visible, presenting: startingCardio) { r in
                Button("Outdoors") { model.startWorkout(routine: r, place: .outdoor) }
                Button("Indoors") { model.startWorkout(routine: r, place: .indoor) }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private func routineRow(_ r: Routine, start: @escaping () -> Void) -> some View {
        HStack(spacing: Space.m) {
            Button(action: start) {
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
            .accessibilityHint("Starts this session")
            // The whole row starts it too; the pill is the visible cue, so VoiceOver hears the row once.
            Button("Start", action: start)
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
}
