import ForgeCore
import SharedUI
import SwiftUI

/// Search the library and pick one exercise (or create a new one).
struct ExercisePickerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let onPick: (String) -> Void
    @State private var search = ""
    @State private var muscle: String?
    @State private var showNew = false

    private var muscles: [String] { Array(Set(model.exercises.compactMap(\.primaryMuscle))).sorted() }

    private var results: [Exercise] {
        ExerciseSearch.results(search, in: model.exercises.filter { muscle == nil || $0.primaryMuscle == muscle })
    }

    private var typedName: String { search.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        NavigationStack {
            List {
                if !muscles.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            chip("All", selected: muscle == nil) { muscle = nil }
                            ForEach(muscles, id: \.self) { m in chip(Muscles.title(m), selected: muscle == m) { muscle = m } }
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 0)).listRowBackground(Color.clear)
                }
                ForEach(results) { e in
                    Button { onPick(e.id); dismiss() } label: {
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text(e.name).foregroundStyle(ThemeColor.text)
                            Text([e.primaryMuscle.map(Muscles.title), e.equipment.map(Muscles.title)].compactMap { $0 }.joined(separator: " · "))
                                .textRole(.caption).foregroundStyle(ThemeColor.dim)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(ThemeColor.card.view)
                }
                // The toolbar's New button is hidden while the search field is open, so creating is offered in the results too.
                if !typedName.isEmpty, !model.exercises.contains(where: { $0.name.caseInsensitiveCompare(typedName) == .orderedSame }) {
                    Button { showNew = true } label: { Label("Create “\(typedName)”", systemImage: "plus") }
                        .listRowBackground(ThemeColor.card.view)
                }
                if results.isEmpty {
                    ContentUnavailableView(model.exercises.isEmpty ? "No exercises yet" : "No matches",
                                           systemImage: "dumbbell",
                                           description: Text(model.exercises.isEmpty ? "Create one, or add the starter set in Settings." : "Try another search."))
                }
            }
            .searchable(text: $search)
            .themedList()
            .navigationTitle("Add Exercise")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button("New", systemImage: "plus") { showNew = true } }
            }
            .sheet(isPresented: $showNew) { ExerciseEditorView(exercise: nil, suggestedName: search) { id in onPick(id); dismiss() } }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 520)
        #endif
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(selected ? .semibold : .regular))
                .padding(.horizontal, Space.l).frame(minHeight: Target.minimum)
                .background(Capsule().fill(selected ? ThemeColor.accent : ThemeColor.field))
                .foregroundStyle(selected ? ThemeColor.onAccent : ThemeColor.text)
        }
        .buttonStyle(PressableStyle())
    }
}
