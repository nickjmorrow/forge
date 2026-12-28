import ForgeCore
import SharedUI
import SwiftUI

/// An indoor run, typed in: one row per section with what the treadmill showed (distance and time, the pace worked
/// out), Add Section for a treadmill that was reset part-way, and the total. Nothing is timed. Opened again the same
/// day it shows the run already saved, so a section can be added later. A timer is still there for whoever wants one.
struct RunEntryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let routine: Routine
    @State private var rows: [Row] = [Row()]
    @State private var loaded = false
    @FocusState private var focus: Field?

    struct Row: Identifiable, Equatable {
        let id = UUID()
        var distance = ""
        var time = ""
    }

    private enum Field: Hashable { case distance(UUID), time(UUID) }

    private var unitName: String { model.unit == .lb ? "mi" : "km" }

    static func section(_ row: Row, unit: WeightUnit) -> RunSection {
        RunSection(id: row.id, seconds: Units.parseRunTime(row.time), meters: Units.parseMeters(row.distance, unit: unit))
    }

    /// Something typed that can't be read (a time like "12:75") blocks saving until it is fixed.
    static func isMalformed(_ row: Row, unit: WeightUnit) -> Bool {
        let typedTime = !row.time.trimmingCharacters(in: .whitespaces).isEmpty, typedDistance = !row.distance.trimmingCharacters(in: .whitespaces).isEmpty
        return (typedTime && Units.parseRunTime(row.time) == nil) || (typedDistance && Units.parseMeters(row.distance, unit: unit) == nil)
    }

    private var sections: [RunSection] { rows.map { Self.section($0, unit: model.unit) } }
    private var canSave: Bool { sections.contains { !$0.isEmpty } && !rows.contains { Self.isMalformed($0, unit: model.unit) } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in sectionRow(index: index, row: row) }
                        .onDelete { offsets in
                            rows.remove(atOffsets: offsets)
                            if rows.isEmpty { rows = [Row()] }
                        }
                    Button { add() } label: { Label("Add Section", systemImage: "plus") }
                } footer: {
                    Text("Type what the treadmill showed. Add a section if it was reset part-way.")
                }
                .listRowBackground(ThemeColor.card.view)
                Section {
                    LabeledContent("Total") { Text(totalText).textRole(.figureCallout).foregroundStyle(ThemeColor.text) }
                        .accessibilityElement(children: .combine)
                }
                .listRowBackground(ThemeColor.card.view)
                if model.session == nil, model.cardio == nil, model.runToday(of: routine) == nil {
                    Section {
                        Button { dismiss(); model.startCardioTimer(routine) } label: { Label("Use a Timer Instead", systemImage: "stopwatch") }
                    }
                    .listRowBackground(ThemeColor.card.view)
                }
            }
            .formStyle(.grouped)
            .listSurface()
            .navigationTitle(routine.title)
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { if await model.saveRun(routine: routine, sections: sections) { dismiss() } } }.disabled(!canSave)
                }
            }
        }
        .sharedTheme(.forge)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let run = model.runToday(of: routine) {
                let saved = IndoorRun.sections(of: run).map {
                    Row(distance: Units.distanceText(meters: $0.meters, unit: model.unit), time: $0.seconds.map { Units.clock(seconds: $0) } ?? "")
                }
                if !saved.isEmpty { rows = saved }
            } else if let first = rows.first {
                focus = .distance(first.id)
            }
        }
    }

    private func add() {
        let row = Row()
        rows.append(row)
        focus = .distance(row.id)
    }

    private var totalText: String {
        let seconds = IndoorRun.totalSeconds(sections), meters = IndoorRun.totalMeters(sections)
        guard seconds > 0 || meters > 0 else { return "–" }
        return [meters > 0 ? "\(Units.distanceText(meters: meters, unit: model.unit)) \(unitName)" : nil,
                seconds > 0 ? Units.clock(seconds: seconds) : nil,
                // A pace over the whole run only when every section has both numbers; else it would be wrong.
                sections.contains { !$0.isEmpty && (($0.seconds ?? 0) <= 0 || ($0.meters ?? 0) <= 0) } ? nil
                    : IndoorRun.pace(seconds: seconds, meters: meters, unit: model.unit).map { "\($0) /\(unitName)" }].compactMap(\.self).joined(separator: " · ")
    }

    private func sectionRow(index: Int, row: Row) -> some View {
        let section = Self.section(row, unit: model.unit)
        let binding = Binding(get: { rows.first { $0.id == row.id } ?? row }, set: { new in if let i = rows.firstIndex(where: { $0.id == row.id }) { rows[i] = new } })
        return VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.s) {
                Text("\(index + 1)").textRole(.headline).monospacedDigit().foregroundStyle(ThemeColor.dim).frame(width: 20, alignment: .leading)
                    .accessibilityHidden(true)
                field(binding.distance, prompt: unitName, focus: .distance(row.id), label: "Section \(index + 1) distance, \(model.unit == .lb ? "miles" : "kilometers")")
                    .numericKeyboard()
                field(binding.time, prompt: "min:sec", focus: .time(row.id), label: "Section \(index + 1) time, minutes and seconds")
                    #if os(iOS)
                    .keyboardType(.numbersAndPunctuation)
                    #endif
            }
            if Self.isMalformed(row, unit: model.unit) {
                Text("Can't read that. Time is minutes, or min:sec.").textRole(.footnote).foregroundStyle(ThemeColor.warning)
            } else if let pace = IndoorRun.pace(seconds: section.seconds, meters: section.meters, unit: model.unit) {
                Text("\(pace) /\(unitName)").textRole(.footnote).foregroundStyle(ThemeColor.dim).padding(.leading, 20 + Space.s)
                    .accessibilityLabel("Pace \(pace) per \(model.unit == .lb ? "mile" : "kilometer")")
            }
        }
    }

    private func field(_ text: Binding<String>, prompt: String, focus field: Field, label: String) -> some View {
        TextField("", text: text, prompt: Text(prompt).foregroundStyle(ThemeColor.dim))
            .focused($focus, equals: field)
            .textRole(.figure)
            .multilineTextAlignment(.center)
            .textFieldStyle(.plain)
            .fieldSurface(isFocused: focus == field)
            .accessibilityLabel(label)
    }
}
