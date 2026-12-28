import ForgeCore
import SharedUI
import SwiftUI

/// Edits a list of exercises with their sets: used for routines (planned sets) and for past workouts (logged sets).
/// Place it inside a `Form`; it contributes the exercise sections and an "Add Exercise" row. A long press on an exercise's name
/// (or Reorder in its menu) sets `reordering`, which swaps the sections for one draggable line per exercise.
struct BlocksEditor: View {
    @Environment(AppModel.self) private var model
    @Binding var blocks: [ExerciseBlock]
    @Binding var reordering: Bool
    var showsRest = true
    var showsCompletion = false
    @State private var showPicker = false
    /// The exercise an alternative is being picked for.
    @State private var alternativeFor: Int?
    @State private var customRestFor: Int?
    @State private var revision = 0

    private func tracking(_ id: String) -> TrackingType { model.exercises.first { $0.id == id }?.tracking ?? .weightReps }

    var body: some View {
        if reordering { reorderSections } else { editSections }
    }

    @ViewBuilder private var reorderSections: some View {
        Section {
            ForEach(Array(blocks.indices), id: \.self) { i in
                ReorderRow(name: model.name(for: blocks[i].exerciseID), setCount: blocks[i].sets.count)
            }
            .onMove { source, destination in blocks.move(fromOffsets: source, toOffset: destination); revision += 1 }
        } footer: {
            Text("Drag to reorder.").foregroundStyle(ThemeColor.dim)
        }.listRowBackground(ThemeColor.card.view)
        Section {
            Button { reordering = false } label: { Label("Done Reordering", systemImage: "checkmark") }
        }.listRowBackground(ThemeColor.card.view)
    }

    private var editSections: some View {
        Group {
            ForEach(Array(blocks.indices), id: \.self) { i in
                if blocks.indices.contains(i) { blockSection(i) }
            }
            Section {
                // The sheet hangs off this one button: on the Group it would be attached to every section, and two sheets
                // presenting at once close the whole editor.
                Button { showPicker = true } label: { Label("Add Exercise", systemImage: "plus") }
                    .sheet(isPresented: $showPicker) {
                        ExercisePickerView { id in
                            blocks.append(showsCompletion ? ExerciseBlock(exerciseID: id, restSeconds: 90, sets: [SetEntry(completed: true)]) : .planned(exerciseID: id, tracking: tracking(id)))
                            revision += 1
                        }
                    }
            }.listRowBackground(ThemeColor.card.view)
        }
        .id(revision)
    }

    @ViewBuilder private func blockSection(_ i: Int) -> some View {
        let trackingType = tracking(blocks[i].exerciseID)
        Section {
            if showsRest {
                PickerRow("Rest", selection: $blocks[i].restSeconds, options: RestOptions.menuChoices(including: blocks[i].restSeconds)) {
                    RestOptions.label(for: $0, defaultSeconds: model.defaultRestSeconds)
                }
                .menuFooter { Button("Custom…", systemImage: "slider.horizontal.3") { customRestFor = i } }
                .sheet(isPresented: Binding(get: { customRestFor == i }, set: { if !$0 { customRestFor = nil } })) {
                    RestCustomSheet(initial: RestOptions.customStart(for: blocks[i].restSeconds, defaultSeconds: model.defaultRestSeconds)) { blocks[i].restSeconds = $0 }
                }
                if Overload.applies(to: trackingType) {
                    PickerRow("Progress in", selection: $blocks[i].progression, options: RepRangeOptions.choices(including: blocks[i].progression)) { RepRangeOptions.label(for: $0) }
                }
                if Progression.applies(to: trackingType), blocks[i].repRange != nil {
                    PickerRow("Weight step", selection: $blocks[i].stepKg, options: StepOptions.choices(unit: model.unit, including: blocks[i].stepKg)) {
                        StepOptions.label(for: $0, unit: model.unit)
                    }
                }
            }
            if showsRest { GoalPicker(ids: $blocks[i].goals) }
            if showsRest {
                ForEach(blocks[i].alternatives ?? [], id: \.self) { id in
                    HStack {
                        Text("or").foregroundStyle(ThemeColor.dim)
                        Text(model.name(for: id))
                        Spacer()
                        Button("Remove \(model.name(for: id)) as an alternative", systemImage: "minus.circle") { removeAlternative(i, id) }
                            .labelStyle(.iconOnly).buttonStyle(.pressable).foregroundStyle(ThemeColor.dim)
                    }
                }
            }
            ForEach(Array(blocks[i].sets.indices), id: \.self) { j in
                if blocks[i].sets.indices.contains(j) { setRow(i, j, trackingType) }
            }
            Button {
                var next = blocks[i].sets.last ?? SetEntry()
                if showsCompletion { next.completed = true }
                blocks[i].sets.append(next)
                revision += 1
            } label: { Label("Add Set", systemImage: "plus") }
        } header: {
            HStack {
                ExerciseTitle(name: model.name(for: blocks[i].exerciseID), isMainLift: model.isMainLift(blocks[i].exerciseID))
                    .textCase(nil)
                    .longPressDims { if blocks.count > 1 { reordering = true } }
                if let phase = blocks[i].phase { Chip(phase == .before ? "Before" : "After").outlined() }
                Spacer()
                Menu {
                    Menu("Part of the Workout", systemImage: "square.split.1x2") {
                        Picker("Part of the Workout", selection: Binding(get: { blocks.indices.contains(i) ? blocks[i].phase : nil },
                                                                         set: { if blocks.indices.contains(i) { blocks[i].phase = $0; revision += 1 } })) {
                            Text("Before you work out").tag(BlockPhase?.some(.before))
                            Text("The workout").tag(BlockPhase?.none)
                            Text("After you work out").tag(BlockPhase?.some(.after))
                        }
                    }
                    if showsRest { Button("Add Alternative", systemImage: "arrow.triangle.branch") { alternativeFor = i } }
                    if blocks.count > 1 { Button("Reorder Exercises", systemImage: "arrow.up.arrow.down") { reordering = true } }
                    Button("Remove", systemImage: "trash", role: .destructive) { blocks.remove(at: i); revision += 1 }
                } label: { Image(systemName: "ellipsis.circle") }
            }
            // On this exercise's own header (the list is lazy, so a row further down may not exist to present from), and only
            // for this exercise, so one sheet presents.
            .sheet(isPresented: Binding(get: { alternativeFor == i }, set: { if !$0 { alternativeFor = nil } })) {
                ExercisePickerView { id in
                    guard blocks.indices.contains(i), id != blocks[i].exerciseID, !(blocks[i].alternatives ?? []).contains(id) else { return }
                    blocks[i].alternatives = (blocks[i].alternatives ?? []) + [id]
                    revision += 1
                }
            }
        }.listRowBackground(ThemeColor.card.view)
    }

    private func setRow(_ i: Int, _ j: Int, _ trackingType: TrackingType) -> some View {
        HStack(spacing: Space.s) {
            Menu {
                ForEach([SetType.normal, .warmup, .failure, .drop], id: \.self) { t in
                    Button(t.rawValue.capitalized) { blocks[i].sets[j].type = t; if t != .warmup { blocks[i].sets[j].rampPercent = nil }; revision += 1 }
                }
                Button("Delete Set", role: .destructive) { blocks[i].sets.remove(at: j); revision += 1 }
            } label: {
                Text(blocks[i].sets[j].type == .normal ? "\(j + 1)" : String(blocks[i].sets[j].type.rawValue.first!).uppercased()).frame(width: 30)
            }
            Spacer()
            ForEach(trackingType.columns, id: \.self) { column in
                ValueField(placeholder: column.title(unit: model.unit, tracking: trackingType),
                           initial: column.text(of: blocks[i].sets[j], unit: model.unit)) { text in
                    guard blocks.indices.contains(i), blocks[i].sets.indices.contains(j) else { return }
                    column.apply(text, to: &blocks[i].sets[j], unit: model.unit)
                }
                .frame(width: 70)
            }
            if showsCompletion {
                Button { blocks[i].sets[j].completed.toggle(); revision += 1 } label: {
                    CheckCircle(isDone: blocks[i].sets[j].completed)
                        .frame(width: Target.minimum, height: Target.minimum)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(blocks[i].sets[j].completed ? "Set \(j + 1) done" : "Mark set \(j + 1) done")
            }
        }
        .swipeActions(edge: .trailing) {
            Button("Delete", systemImage: "trash", role: .destructive) { blocks[i].sets.remove(at: j); revision += 1 }.tint(ThemeColor.danger)
        }
    }

    private func removeAlternative(_ i: Int, _ id: String) {
        let rest = (blocks[i].alternatives ?? []).filter { $0 != id }
        blocks[i].alternatives = rest.isEmpty ? nil : rest
        revision += 1
    }
}
