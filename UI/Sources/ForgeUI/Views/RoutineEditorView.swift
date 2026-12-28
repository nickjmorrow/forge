import ForgeCore
import SharedUI
import SwiftUI

struct RoutineEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private let isNew: Bool
    @State private var draft: Routine
    /// Reordering (a long press on an exercise's name) shows each exercise as one draggable line; the sets come back when it ends.
    @State private var reordering = false

    /// A new routine starts as `kind` (Strength from the Strength list, Cardio from the Cardio list).
    init(routine: Routine?, kind: RoutineKind = .strength) {
        isNew = routine == nil
        _draft = State(initialValue: routine ?? Routine(title: "", kind: kind))
    }

    private var noun: String { draft.kind == .cardio ? "Session" : "Workout" }

    /// Other cardio sessions that are versions of this one (an indoor and an outdoor run): one done fills the day for all.
    @ViewBuilder private var alternativesSection: some View {
        let others = model.routines(.cardio).filter { $0.id != draft.id }
        if !others.isEmpty {
            Section {
                ForEach(others) { other in
                    let on = draft.alternatives?.contains(other.id) == true || other.alternatives?.contains(draft.id) == true
                    Toggle(other.title, isOn: Binding(get: { on }, set: { isOn in
                        var ids = (draft.alternatives ?? []).filter { $0 != other.id }
                        if isOn { ids.append(other.id) }
                        draft.alternatives = ids.isEmpty ? nil : ids
                    }))
                    // Named from the other side, it is that session's to change.
                    .disabled(other.alternatives?.contains(draft.id) == true && draft.alternatives?.contains(other.id) != true)
                }
            } header: {
                Text("Done instead of")
            } footer: {
                Text("Versions of the same session. Doing one takes the others off Today.").textRole(.footnote).foregroundStyle(ThemeColor.dim)
            }
            .listRowBackground(ThemeColor.card.view)
        }
    }

    /// The weekdays it is usually done: on those days it is listed first with a Suggested tag.
    private var weekdaySection: some View {
        Section {
            HStack(spacing: Space.xs) {
                ForEach(1...7, id: \.self) { day in
                    let on = draft.days?.contains(day) == true
                    Button {
                        var days = Set(draft.days ?? [])
                        if on { days.remove(day) } else { days.insert(day) }
                        draft.days = days.isEmpty ? nil : days.sorted()
                    } label: {
                        Text(Self.letters[day - 1])
                            .textRole(.secondary).fontWeight(.semibold)
                            .foregroundStyle(on ? ThemeColor.onAccent : ThemeColor.dim)
                            .frame(maxWidth: .infinity, minHeight: Target.minimum)
                            .background(Circle().fill(on ? AnyShapeStyle(ThemeColor.accent) : AnyShapeStyle(ThemeColor.field)))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(Self.names[day - 1])
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        } header: {
            Text("Usually on")
        } footer: {
            Text("Shown first, marked Suggested, on these days.").textRole(.footnote).foregroundStyle(ThemeColor.dim)
        }
        .listRowBackground(ThemeColor.card.view)
    }

    private static let letters = ["M", "T", "W", "T", "F", "S", "S"]
    private static let names = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: Space.m) {
                        IconTile(systemImage: draft.shownIcon).accessibilityHidden(true)
                        TextField("\(noun) name", text: $draft.title)
                    }
                }
                .listRowBackground(ThemeColor.card.view)
                if draft.kind == .cardio {
                    Section {
                        Picker("Where", selection: Binding(get: { draft.place ?? .outdoor }, set: { draft.place = $0 })) {
                            Text("Outdoors").tag(CardioPlace.outdoor)
                            Text("Indoors").tag(CardioPlace.indoor)
                        }
                    } footer: {
                        Text("Outdoors records distance and pace from GPS; indoors records time.").textRole(.footnote).foregroundStyle(ThemeColor.dim)
                    }
                    .listRowBackground(ThemeColor.card.view)
                    alternativesSection
                } else {
                    weekdaySection
                    Section {
                        Toggle("Keep This Order", isOn: Binding(get: { draft.fixedOrder == true }, set: { draft.fixedOrder = $0 ? true : nil }))
                    } footer: {
                        Text("Off, the order you do the exercises in becomes the order next time.").textRole(.footnote).foregroundStyle(ThemeColor.dim)
                    }
                    .listRowBackground(ThemeColor.card.view)
                }
                if draft.hasSection(.before) { prepSection(.before) }
                BlocksEditor(blocks: $draft.exercises, reordering: $reordering)
                if draft.hasSection(.after) { prepSection(.after) }
            }
            .formStyle(.grouped)
            .rowsInList()
            .listSurface()
            #if os(iOS)
            .environment(\.editMode, .constant(reordering ? .active : .inactive))     // shows the drag handles
            #endif
            .animate(value: reordering)
            .navigationTitle(isNew ? "New \(noun)" : "Edit \(noun)")
            .inlineTitle()
            .sheetActions(doneTitle: "Save", doneDisabled: draft.title.trimmingCharacters(in: .whitespaces).isEmpty,
                          onCancel: { dismiss() }, onDone: {
                if isNew { draft.position = model.routines.count }
                let saving = draft
                Task { await model.saveRoutine(saving); dismiss() }
            })
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
        #endif
        .sharedTheme(.forge)   // a sheet root
    }

    /// The routine's before or after steps, read-only here (Claude sets them); its exercises stay in the list below, each
    /// marked with the part it sits in.
    private func prepSection(_ phase: BlockPhase) -> some View {
        Section { PrepSectionView(phase: phase, prep: draft.prep(phase)) }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
    }
}

enum RoutineMath {
    /// "6 exercises · 18 sets"
    static func summary(_ r: Routine) -> String {
        "\(r.exercises.count) \(r.exercises.count == 1 ? "exercise" : "exercises") · \(sets(r.exercises.reduce(0) { $0 + $1.sets.count }))"
    }

    /// "1 set", "4 sets"
    static func sets(_ count: Int) -> String { "\(count) \(count == 1 ? "set" : "sets")" }
}
