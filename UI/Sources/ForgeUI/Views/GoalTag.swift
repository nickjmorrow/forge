import ForgeCore
import SharedUI
import SwiftUI

/// The goals an exercise or step serves, each as its own small icon. Hovering one on the Mac, or tapping it anywhere,
/// says which goal it is.
struct GoalTags: View {
    /// Optional, so a card drawn without the app's model (a preview, a snapshot) just shows no goals.
    @Environment(AppModel.self) private var model: AppModel?
    let ids: [String]?

    var body: some View {
        let goals = model?.goals(ids) ?? []
        if !goals.isEmpty {
            HStack(spacing: 0) { ForEach(goals) { GoalTag(goal: $0) } }
        }
    }
}

struct GoalTag: View {
    let goal: Goal
    @State private var isShown = false

    var body: some View {
        Button { isShown = true } label: {
            Image(systemName: goal.icon)
                .textRole(.caption)
                .foregroundStyle(ThemeColor.accent)
                .frame(minWidth: Target.minimum * 0.7, minHeight: Target.minimum)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .help(goal.tooltip)
        .accessibilityLabel("For \(goal.tooltip)")
        .popover(isPresented: $isShown) {
            Text(goal.tooltip).textRole(.callout).foregroundStyle(ThemeColor.text)
                .padding(Space.m)
                .presentationCompactAdaptation(.popover)
        }
    }
}

/// A menu to choose which goals an exercise or step serves. Shown only once there is a goal to choose.
struct GoalPicker: View {
    @Environment(AppModel.self) private var model
    @Binding var ids: [String]?
    /// Just a flag button, for a toolbar-like row; otherwise a form row that names the chosen goals.
    var isCompact = false

    var body: some View {
        if !model.goals.isEmpty {
            Menu {
                ForEach(model.goals) { goal in
                    Toggle(isOn: Binding(get: { ids?.contains(goal.id) == true }, set: { isOn in
                        var next = (ids ?? []).filter { $0 != goal.id }
                        if isOn { next.append(goal.id) }
                        ids = next.isEmpty ? nil : next
                    })) { Label(goal.name, systemImage: goal.icon) }
                }
            } label: {
                if isCompact {
                    Label("Goals", systemImage: "flag").labelStyle(.iconOnly).foregroundStyle(ThemeColor.dim)
                } else {
                    HStack {
                        Text("Goals").foregroundStyle(ThemeColor.text)
                        Spacer()
                        let chosen = model.goals(ids)
                        Text(chosen.isEmpty ? "None" : chosen.map(\.name).joined(separator: ", ")).foregroundStyle(ThemeColor.dim).lineLimit(1)
                    }
                }
            }
            .fixedSize(horizontal: isCompact, vertical: false)
            .help("Goals this exercise serves")
            #if os(iOS)
            .menuActionDismissBehavior(.disabled)
            #endif
        }
    }
}

/// Settings: the list of goals, each with a name, an icon and an optional note.
struct GoalsSection: View {
    @Environment(AppModel.self) private var model
    @State private var editing: GoalDraft?

    var body: some View {
        Section {
            ForEach(model.goals) { goal in
                Button { editing = GoalDraft(id: goal.id, name: goal.name, icon: goal.icon, note: goal.note ?? "") } label: {
                    HStack(spacing: Space.m) {
                        Image(systemName: goal.icon).foregroundStyle(ThemeColor.accent).frame(width: Space.xl).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text(goal.name).foregroundStyle(ThemeColor.text)
                            if let note = goal.note { Text(note).textRole(.footnote).foregroundStyle(ThemeColor.dim) }
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
            }
            Button { editing = GoalDraft() } label: { Label("New Goal", systemImage: "plus") }
        } header: { Text("Goals") } footer: {
            Text("What your training is for. Tag exercises and steps with a goal in their editors; each shows as its icon.")
        }
        .listRowBackground(ThemeColor.card.view)
        .sheet(item: $editing) { GoalEditor(draft: $0) }
    }
}

struct GoalDraft: Identifiable {
    var id: String?
    var name = ""
    var icon = Goal.symbols[0]
    var note = ""
    var identity = UUID()
}

private struct GoalEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var draft: GoalDraft
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $draft.name)
                    TextField("Note (optional)", text: $draft.note)
                }.listRowBackground(ThemeColor.card.view)
                Section("Icon") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: Target.minimum))], spacing: Space.s) {
                        ForEach(Goal.symbols, id: \.self) { symbol in
                            Button { draft.icon = symbol } label: {
                                Image(systemName: symbol)
                                    .foregroundStyle(draft.icon == symbol ? ThemeColor.onAccent : ThemeColor.text)
                                    .frame(width: Target.minimum, height: Target.minimum)
                                    .background(RoundedRectangle(cornerRadius: Radius.small, style: .continuous).fill(draft.icon == symbol ? ThemeColor.accent : ThemeColor.field))
                            }
                            .buttonStyle(.pressable)
                            .accessibilityLabel(symbol)
                            .accessibilityAddTraits(draft.icon == symbol ? .isSelected : [])
                        }
                    }
                }.listRowBackground(ThemeColor.card.view)
                if let id = draft.id {
                    Section {
                        Button("Delete Goal", role: .destructive) { confirmDelete = true }
                            .confirmationDialog("Delete this goal? It comes off every exercise and step.", isPresented: $confirmDelete, titleVisibility: .visible) {
                                Button("Delete Goal", role: .destructive) { Task { await model.deleteGoal(id: id); dismiss() } }
                                Button("Cancel", role: .cancel) {}
                            }
                    }.listRowBackground(ThemeColor.card.view)
                }
            }
            .formStyle(.grouped)
            .listSurface()
            .navigationTitle(draft.id == nil ? "New Goal" : "Goal")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { await model.saveGoal(GoalInput(id: draft.id, name: draft.name, icon: draft.icon, note: draft.note)); dismiss() }
                    }
                    .disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .sharedTheme(.forge)
    }
}
