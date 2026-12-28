#if os(macOS)
import ForgeCore
import SharedUI
import SwiftUI

/// Mac routines: the list on the left (drag to reorder), the whole selected routine on the right, read-only until you press Edit.
struct RoutinesView: View {
    @Environment(AppModel.self) private var model
    /// Strength or Cardio: which routines this page lists and what a new one is.
    let kind: RoutineKind
    /// Kept across launches, so a live reload comes back on the same workout.
    @AppStorage("macRoutineSelection") private var strengthSelection: String?
    @AppStorage("macCardioSelection") private var cardioSelection: String?
    private var selection: String? {
        get { kind == .cardio ? cardioSelection : strengthSelection }
        nonmutating set { if kind == .cardio { cardioSelection = newValue } else { strengthSelection = newValue } }
    }
    private var listed: [Routine] { model.routines(kind) }
    private var noun: String { kind == .cardio ? "Session" : "Workout" }
    @State private var created: String?
    @State private var deleting: Routine?
    /// Set by the open routine while it has unsaved edits; leaving it then asks first.
    @Binding var hasUnsavedEdits: Bool
    @State private var pendingLeave: Leave?

    private enum Leave { case select(String), new }

    var body: some View {
        NavigationStack {
            HStack(spacing: 0) {
                routineList.frame(width: 240)
                Rectangle().fill(ThemeColor.line.opacity(0.5)).frame(width: 1).ignoresSafeArea()
                detail.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .screenSurface()
            .navigationTitle(kind.title)
            .toolbar {
                ToolbarItem(placement: .primaryAction) { Button("New \(noun)", systemImage: "plus") { leave(.new) }.help("New \(noun)") }
            }
            .onAppear { if selection == nil || !listed.contains(where: { $0.id == selection }) { selection = listed.first?.id } }
            .onChange(of: listed.map(\.id)) { _, ids in
                if let s = selection, !ids.contains(s) { selection = ids.first }
            }
            .confirmationDialog("Delete \(deleting?.title ?? "workout")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible) {
                Button("Delete Workout", role: .destructive) { if let r = deleting { Task { await model.deleteRoutine(id: r.id) } } }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Past workouts from it are kept.") }
            .confirmationDialog("Discard your changes?", isPresented: Binding(get: { pendingLeave != nil }, set: { if !$0 { pendingLeave = nil } }),
                                titleVisibility: .visible) {
                Button("Discard Changes", role: .destructive) { if let l = pendingLeave { go(l) } }
                Button("Keep Editing", role: .cancel) {}
            } message: { Text("This workout has edits that haven't been saved.") }
        }
    }

    /// Switching routines with unsaved edits asks first, since the draft would be lost.
    private func leave(_ to: Leave) {
        if case .select(let id) = to, id == selection { return }
        if hasUnsavedEdits { pendingLeave = to } else { go(to) }
    }

    private func go(_ to: Leave) {
        switch to {
        case .select(let id): selection = id
        case .new: newRoutine()
        }
    }

    private var routineList: some View {
        // Selection is drawn here rather than by the system, which would paint it in the Mac's accent color instead of ink.
        List {
            ForEach(listed) { r in
                Button { leave(.select(r.id)) } label: {
                    HStack(spacing: Space.s) {
                        IconTile(systemImage: r.shownIcon).accessibilityHidden(true)
                        Text(r.title.isEmpty ? "Untitled" : r.title).font(.body.weight(.medium)).foregroundStyle(ThemeColor.text).lineLimit(1)
                    }
                    .padding(.horizontal, Space.m).padding(.vertical, Space.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Radius.small, style: .continuous).fill(ThemeColor.raised.opacity(selection == r.id ? 1 : 0)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .listRowInsets(EdgeInsets(top: 1, leading: 10, bottom: 1, trailing: 10))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .accessibilityAddTraits(selection == r.id ? .isSelected : [])
                .contextMenu {
                    Button("Duplicate", systemImage: "plus.square.on.square") { Task { await model.duplicateRoutine(id: r.id) } }
                    Divider()
                    Button("Delete", systemImage: "trash", role: .destructive) { deleting = r }
                }
            }
            .onMove { source, destination in Task { await model.moveRoutines(in: listed.map(\.id), from: source, to: destination) } }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(ThemeColor.bar)
    }

    @ViewBuilder private var detail: some View {
        if let routine = listed.first(where: { $0.id == selection }) {
            RoutineDetail(routine: routine, startsEditing: created == routine.id, hasUnsavedEdits: $hasUnsavedEdits, onDelete: { deleting = routine })
                .id(routine.id)
        } else if listed.isEmpty {
            EmptyState(kind == .cardio ? "No cardio sessions yet" : "No workouts yet", systemImage: kind == .cardio ? "figure.run" : "list.bullet.rectangle",
                       message: kind == .cardio ? "A cardio session is a run, ride or row your phone or Watch starts, indoors or outdoors."
                           : model.exercises.isEmpty ? "Add the starter exercises, then build a workout from them." : "A workout is the lifting plan your phone starts a session from.") {
                if model.exercises.isEmpty { Button("Add Starter Exercises") { Task { await model.addStarterLibrary() } } }
                Button("New \(noun)") { leave(.new) }.buttonStyle(.primary(compact: true))
            }
        } else {
            EmptyState("Select a \(noun.lowercased())", systemImage: "list.bullet.rectangle")
        }
    }

    private func newRoutine() {
        let routine = Routine(title: "New \(noun)", position: model.routines.count, kind: kind)
        Task {
            await model.saveRoutine(routine)
            created = routine.id
            selection = routine.id
        }
    }
}

/// One routine laid out whole. It opens read-only; Edit starts a draft that is written only by Save, and Reorder (while editing)
/// collapses every exercise to one draggable line.
private struct RoutineDetail: View {
    @Environment(AppModel.self) private var model
    let routine: Routine
    let onDelete: () -> Void
    /// True while the draft differs from the saved routine, so the list can ask before switching away.
    @Binding var hasUnsavedEdits: Bool
    @State private var draft: Routine
    @State private var editing: Bool
    @State private var reordering = false
    @State private var showPicker = false
    @FocusState private var titleFocused: Bool

    init(routine: Routine, startsEditing: Bool, hasUnsavedEdits: Binding<Bool>, onDelete: @escaping () -> Void) {
        self.routine = routine
        self.onDelete = onDelete
        _hasUnsavedEdits = hasUnsavedEdits
        _draft = State(initialValue: routine)
        _editing = State(initialValue: startsEditing)
    }

    /// What is on screen: the draft while editing, otherwise the saved routine (so changes from Claude, sync or the phone show up).
    private var shown: Routine { editing ? draft : routine }

    var body: some View {
        List {
            header
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 24, leading: 28, bottom: 16, trailing: 28))
            if reordering {
                ForEach(Array(shown.exercises.indices), id: \.self) { i in listRow(i) }
                    .onMove { source, destination in draft.exercises.move(fromOffsets: source, toOffset: destination) }
            } else {
                // Before you work out, the lifting, After you work out: each exercise under the part it belongs to.
                part(.before)
                ForEach(indices(nil), id: \.self) { i in listRow(i) }
                part(.after)
            }
            if editing && !reordering {
                Button { showPicker = true } label: { Label("Add Exercise", systemImage: "plus") }
                    .buttonStyle(.secondary(fills: false))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 16, leading: 28, bottom: 32, trailing: 28))
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .animate(value: reordering)
        .sheet(isPresented: $showPicker) {
            ExercisePickerView { id in
                draft.exercises.append(.planned(exerciseID: id, tracking: model.exercise(for: id)?.tracking ?? .weightReps))
            }
            .sharedTheme(.forge)
        }
        .onAppear { if editing { titleFocused = true } }
        .onChange(of: editing ? draft != routine : false) { _, dirty in hasUnsavedEdits = dirty }
        .onDisappear { hasUnsavedEdits = false }
    }

    private func indices(_ phase: BlockPhase?) -> [Int] { shown.exercises.indices.filter { shown.exercises[$0].phase == phase } }

    @ViewBuilder private func part(_ phase: BlockPhase) -> some View {
        if shown.hasSection(phase) {
            PrepSectionView(phase: phase, prep: shown.prep(phase))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: phase == .before ? 4 : 24, leading: 28, bottom: 4, trailing: 28))
            ForEach(indices(phase), id: \.self) { i in listRow(i) }
        }
    }

    @ViewBuilder private func listRow(_ i: Int) -> some View {
        if shown.exercises.indices.contains(i) {
            row(i)
                .listRowInsets(EdgeInsets(top: reordering ? 6 : 12, leading: 28, bottom: reordering ? 6 : 12, trailing: 28))
                .listRowBackground(Color.clear)
                .listRowSeparatorTint(SharedTheme.forge.color(.line).opacity(0.6))   // this API takes a Color, not a style
                // Full-width rules: left alone, the rule starts at the row's last text (the rest label) and reads as a stub.
                .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                .alignmentGuide(.listRowSeparatorTrailing) { d in d.width }
        }
    }

    @ViewBuilder private func row(_ i: Int) -> some View {
        if reordering {
            HStack(spacing: Space.m) {
                Image(systemName: "line.3.horizontal").font(.body.weight(.medium)).foregroundStyle(ThemeColor.dim).accessibilityHidden(true)
                Text(model.name(for: shown.exercises[i].exerciseID)).textRole(.headline).lineLimit(1)
                Spacer(minLength: 8)
                Text(RoutineMath.sets(shown.exercises[i].sets.count)).textRole(.callout).foregroundStyle(ThemeColor.dim)
            }
            .contentShape(Rectangle())
            .help("Drag to reorder")
        } else if editing {
            ExerciseRow(block: block(i), onRemove: { draft.exercises.remove(at: i) })
        } else {
            ExerciseSummaryRow(block: shown.exercises[i])
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.m) {
                IconTile(systemImage: (editing ? draft : routine).shownIcon).accessibilityHidden(true)
                if editing {
                    TextField("Workout name", text: $draft.title)
                        .textRole(.display)
                        .textFieldStyle(.plain)
                        .focused($titleFocused)
                } else {
                    Text(routine.title.isEmpty ? "Untitled" : routine.title).textRole(.display)
                }
            }
            HStack(spacing: Space.m) {
                StatLine(parts: [RoutineMath.summary(shown)])
                Spacer(minLength: 12)
                if editing {
                    if draft.exercises.count > 1 {
                        Button(reordering ? "Done Reordering" : "Reorder", systemImage: reordering ? "checkmark" : "arrow.up.arrow.down") { reordering.toggle() }
                            .buttonStyle(.secondary(fills: false))
                    }
                    Toggle("Keep This Order", isOn: Binding(get: { draft.fixedOrder == true }, set: { draft.fixedOrder = $0 ? true : nil }))
                        .help("Off, the order you do the exercises in becomes the order next time.")
                    Button("Cancel", action: cancel).buttonStyle(.secondary(fills: false)).keyboardShortcut(.cancelAction)
                    Button("Save", action: save).buttonStyle(.primary(compact: true)).keyboardShortcut("s")
                } else {
                    Button("Edit", systemImage: "pencil", action: startEditing).buttonStyle(.secondary(fills: false)).keyboardShortcut("e")
                    Menu {
                        Button("Duplicate", systemImage: "plus.square.on.square") { Task { await model.duplicateRoutine(id: routine.id) } }
                        Divider()
                        Button("Delete Workout", systemImage: "trash", role: .destructive, action: onDelete)
                    } label: { Image(systemName: "ellipsis.circle") }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .tint(ThemeColor.dim)
                        .help("More")
                }
            }
        }
    }

    /// A binding that tolerates the row outliving its exercise for a frame after a removal.
    private func block(_ i: Int) -> Binding<ExerciseBlock> {
        Binding(get: { draft.exercises.indices.contains(i) ? draft.exercises[i] : ExerciseBlock(exerciseID: "") },
                set: { if draft.exercises.indices.contains(i) { draft.exercises[i] = $0 } })
    }

    private func startEditing() {
        draft = routine
        editing = true
    }

    private func cancel() {
        reordering = false
        editing = false
        draft = routine
    }

    private func save() {
        var toSave = draft
        if toSave.title.trimmingCharacters(in: .whitespaces).isEmpty { toSave.title = routine.title }
        guard toSave != routine else { reordering = false; editing = false; return }
        // Edit mode closes once the save is on screen, so the old version never shows in between.
        Task {
            await model.saveRoutine(toSave)
            reordering = false
            editing = false
        }
    }
}

/// An exercise in a routine as you read it: its rest time and every set as plain text.
private struct ExerciseSummaryRow: View {
    @Environment(AppModel.self) private var model
    let block: ExerciseBlock

    /// "A or B" for the exercises that can be done instead; nil when there are none.
    private var alternativeNames: String? {
        let names = (block.alternatives ?? []).compactMap { model.exercise(for: $0)?.name }
        return names.isEmpty ? nil : names.joined(separator: " or ")
    }

    var body: some View {
        let tracking = model.exercise(for: block.exerciseID)?.tracking ?? .weightReps
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.m) {
                ExerciseTitle(name: model.name(for: block.exerciseID), isMainLift: model.isMainLift(block.exerciseID)).lineLimit(1)
                GoalTags(ids: block.goals)
                Spacer(minLength: 8)
                if let range = block.repRange, Overload.applies(to: tracking) {
                    Label(RepRangeOptions.label(for: range), systemImage: "arrow.up.right")
                        .textRole(.figureCallout).foregroundStyle(ThemeColor.accent)
                }
                Label("Rest " + RestOptions.shortLabel(for: block.restSeconds, defaultSeconds: model.defaultRestSeconds), systemImage: "timer")
                    .textRole(.figureCallout).foregroundStyle(ThemeColor.dim)
            }
            if let names = alternativeNames { Text("or " + names).textRole(.callout).foregroundStyle(ThemeColor.dim).lineLimit(2) }
            FlowLayout(spacing: Space.s) {
                ForEach(Array(SetRowItem.items(sets: block.sets, ids: block.sets.map { _ in UUID() }, previous: []).enumerated()), id: \.offset) { _, set in
                    HStack(spacing: Space.s) {
                        Text(set.label).font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(set.entry.type == .normal ? AnyShapeStyle(ThemeColor.dim) : AnyShapeStyle(ThemeColor.accent.onField))
                        Text(SetFormat.describe(set.entry, tracking: tracking, unit: model.unit)).textRole(.figureCallout)
                    }
                    .padding(.horizontal, Space.m)
                    .frame(height: 30)
                    .background(Capsule().fill(ThemeColor.field))
                }
            }
        }
    }
}

/// An exercise in a routine being edited: its rest time, and every set as a compact chip you can type into.
private struct ExerciseRow: View {
    @Environment(AppModel.self) private var model
    @Binding var block: ExerciseBlock
    let onRemove: () -> Void
    @State private var pickingAlternative = false
    @State private var customRest = false

    private var tracking: TrackingType { model.exercise(for: block.exerciseID)?.tracking ?? .weightReps }

    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack(spacing: Space.m) {
                    ExerciseTitle(name: model.name(for: block.exerciseID), isMainLift: model.isMainLift(block.exerciseID)).lineLimit(1)
                    GoalTags(ids: block.goals)
                    Spacer(minLength: 8)
                    GoalPicker(ids: $block.goals, isCompact: true)
                    if Overload.applies(to: tracking) {
                        MenuChip("No targets", systemImage: "arrow.up.right", selection: $block.progression,
                                 options: RepRangeOptions.choices(including: block.progression).compactMap { $0 }, noneLabel: RepRangeOptions.label(for: nil)) { RepRangeOptions.label(for: $0) }
                            .help("Rep range to progress in: reps climb to the top, then the weight goes up")
                            .accessibilityValue(RepRangeOptions.label(for: block.repRange))
                    }
                    MenuChip("Rest", systemImage: block.restSeconds == ExerciseBlock.restOff ? "timer.slash" : "timer",
                             value: RestOptions.shortLabel(for: block.restSeconds, defaultSeconds: model.defaultRestSeconds),
                             isActive: block.restSeconds != ExerciseBlock.restOff) {
                        RestMenuItems(seconds: block.restSeconds, defaultSeconds: model.defaultRestSeconds) { block.restSeconds = $0 } onCustom: { customRest = true }
                    }
                    .help("Rest between sets")
                    .accessibilityValue(RestOptions.label(for: block.restSeconds, defaultSeconds: model.defaultRestSeconds))
                    .sheet(isPresented: $customRest) {
                        RestCustomSheet(initial: RestOptions.customStart(for: block.restSeconds, defaultSeconds: model.defaultRestSeconds)) { block.restSeconds = $0 }
                    }
                    Menu {
                        Button("Add Set", systemImage: "plus", action: addSet)
                        Button("Add Alternative…", systemImage: "arrow.triangle.branch") { pickingAlternative = true }
                        Divider()
                        Button("Remove Exercise", systemImage: "trash", role: .destructive, action: onRemove)
                    } label: { Image(systemName: "ellipsis") }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .tint(ThemeColor.dim)
                        .help("More")
                }
                // As on the phone: the rep range and rest in the accent with a chevron, no filled ground.
                .menuChipStyle(.plain)
                if let alternatives = block.alternatives {
                    FlowLayout(spacing: Space.s) {
                        Text("or").textRole(.callout).foregroundStyle(ThemeColor.dim).frame(height: 26)
                        ForEach(alternatives, id: \.self) { id in
                            FilterChip(model.name(for: id), trailingSystemImage: "xmark", isOn: false) { removeAlternative(id) }
                                .help("Remove this alternative")
                                .accessibilityLabel("Remove \(model.name(for: id)) as an alternative")
                        }
                    }
                }
                FlowLayout(spacing: Space.s) {
                    ForEach(Array(block.sets.indices), id: \.self) { j in
                        if block.sets.indices.contains(j) { setChip(j) }
                    }
                    Button(action: addSet) {
                        Image(systemName: "plus").font(.caption.weight(.bold)).frame(width: 30, height: 30)
                            .background(Circle().fill(ThemeColor.field))
                    }
                    .buttonStyle(.pressable)
                    .foregroundStyle(ThemeColor.accent)
                    .help("Add Set")
                    .accessibilityLabel("Add Set")
                }
            }
        }
        .contentShape(Rectangle())
        .sheet(isPresented: $pickingAlternative) {
            ExercisePickerView { id in
                guard id != block.exerciseID, !(block.alternatives ?? []).contains(id) else { return }
                block.alternatives = (block.alternatives ?? []) + [id]
            }
        }
    }

    private func removeAlternative(_ id: String) {
        let rest = (block.alternatives ?? []).filter { $0 != id }
        block.alternatives = rest.isEmpty ? nil : rest
    }

    private func label(_ j: Int) -> String {
        switch block.sets[j].type {
        case .warmup: return block.sets[j].isRamp ? "R" : "W"
        case .failure: return "F"
        case .drop: return "D"
        case .normal: return "\(block.sets[..<j].filter { $0.type == .normal }.count + 1)"
        }
    }

    private func setChip(_ j: Int) -> some View {
        let columns = tracking.columns
        return HStack(spacing: Space.xs) {
            Menu {
                ForEach([SetType.normal, .warmup, .failure, .drop], id: \.self) { t in
                    Button(t == .normal ? "Normal" : t.rawValue.capitalized) { block.sets[j].type = t; if t != .warmup { block.sets[j].rampPercent = nil } }
                }
                Divider()
                Button("Delete Set", role: .destructive) { block.sets.remove(at: j) }
                    .disabled(block.sets.count == 1)
            } label: {
                Text(label(j)).font(.caption.weight(.semibold).monospacedDigit())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .tint(block.sets[j].type == .normal ? ThemeColor.dim : ThemeColor.accent)
            .frame(minWidth: 18)
            .help("Set type")
            ForEach(Array(columns.enumerated()), id: \.offset) { k, column in
                if k > 0 { Text(columns == [.weight, .reps] ? "×" : "·").textRole(.caption).foregroundStyle(ThemeColor.faint) }
                ValueField(placeholder: column == .duration ? "0:00" : "0", initial: column.text(of: block.sets[j], unit: model.unit),
                           alignment: column == .reps ? .leading : .trailing, compact: true) { text in
                    guard block.sets.indices.contains(j) else { return }
                    column.apply(text, to: &block.sets[j], unit: model.unit)
                }
                .frame(width: column == .reps ? 28 : 44)
                if let suffix = suffix(column, in: columns) { Text(suffix).textRole(.caption).foregroundStyle(ThemeColor.dim) }
            }
        }
        .padding(.leading, Space.s).padding(.trailing, Space.m)
        .frame(height: 30)
        .background(Capsule().fill(ThemeColor.field))
        .contextMenu {
            Button("Duplicate Set") { block.sets.insert(block.sets[j], at: j + 1) }
            Button("Delete Set", role: .destructive) { block.sets.remove(at: j) }.disabled(block.sets.count == 1)
        }
    }

    /// "200 lb × 6" needs no "reps"; reps on their own do. Times read as times without a unit.
    private func suffix(_ column: SetColumn, in columns: [SetColumn]) -> String? {
        switch column {
        case .weight: return model.unit.rawValue
        case .reps: return columns.contains(.weight) ? nil : "reps"
        case .duration: return nil
        case .distance: return model.unit == .lb ? "mi" : "km"
        }
    }

    private func addSet() {
        block.sets.append(block.sets.last.map { var s = $0; s.completed = false; return s } ?? SetEntry())
    }
}
#endif
