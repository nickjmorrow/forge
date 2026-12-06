import ForgeCore
import SharedUI
import SwiftUI

public struct ExerciseListView: View {
    @Environment(AppModel.self) private var model
    @State private var search = ""
    @State private var muscle: String?
    @State private var showNew = false

    public init() {}

    private var results: [Exercise] {
        ExerciseSearch.results(search, in: model.exercises.filter { muscle == nil || $0.primaryMuscle == muscle })
    }

    public var body: some View {
        NavigationStack {
            List {
                ForEach(results) { e in
                    NavigationLink(value: e.id) {
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            HStack {
                                Text(e.name)
                                if e.isCustom { Chip("custom") }
                            }
                            Text([e.primaryMuscle.map(Muscles.title), e.equipment.map(Muscles.title)].compactMap { $0 }.joined(separator: " · "))
                                .textRole(.caption).foregroundStyle(ThemeColor.dim)
                        }
                    }
                    .listRowBackground(ThemeColor.card.view)
                }
                if results.isEmpty {
                    EmptyState(model.exercises.isEmpty ? "No exercises yet" : "No matches", systemImage: "dumbbell",
                               message: model.exercises.isEmpty ? "Add a starter set in Settings, import from Hevy, or create your own." : "Try another search.")
                }
            }
            .searchable(text: $search)
            .listSurface()
            .navigationTitle("Exercises")
            .navigationDestination(for: String.self) { ExerciseDetailView(exerciseID: $0) }
            .toolbar {
                ToolbarItem(placement: .primaryAction) { Button("New", systemImage: "plus") { showNew = true } }
                ControlToolbarItem(placement: .automatic) {
                    MenuChip("Muscle", systemImage: "line.3.horizontal.decrease.circle", selection: $muscle,
                             options: Array(Set(model.exercises.compactMap(\.primaryMuscle))).sorted(), noneLabel: "All muscles") { Muscles.title($0) }
                }
            }
            .sheet(isPresented: $showNew) { ExerciseEditorView(exercise: nil, suggestedName: search) }
        }
    }
}
