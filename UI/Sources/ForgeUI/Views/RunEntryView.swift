import ForgeCore
import SharedUI
import SwiftUI

/// A cardio entry opened: indoors or outdoors is chosen at the top. Outdoors starts a timed, tracked session.
/// Indoors is a run typed in: one row per section with what the treadmill showed (distance and time, the pace worked
/// out), Add Section for a treadmill that was reset part-way, and the total. Nothing is timed. Opened again the same
/// day it shows the run already saved, so a section can be added later. A timer is still there for whoever wants one.
struct RunEntryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// The entry opened. Where several cardio are linked (running, cycling, …) it is a choice among them.
    let opened: Routine
    @State private var picked: Routine?
    private var choices: [Routine] { model.cardioChoices(opened) }
    /// The cardio being logged: the one picked, else the one already done today, else the last one done, else the one
    /// opened. Where it has an indoor and an outdoor version, each side of the choice uses its own.
    private var entry: Routine {
        if let picked { return picked }
        guard choices.count > 1 else { return opened }
        if let done = choices.first(where: { model.isCardioDone($0) || model.runToday(of: model.cardioMember(of: $0, place: .indoor)) != nil }) { return done }
        let last = model.workouts.lazy.compactMap { w in choices.first { c in model.cardioGroup(c).contains { $0.id == w.routineID } } }.first
        return last ?? choices.first { c in model.cardioGroup(c).contains { $0.id == opened.id } } ?? opened
    }

    @State private var place: CardioPlace?
    private var routine: Routine { model.cardioMember(of: entry, place: .indoor) }
    private var outdoor: Routine { model.cardioMember(of: entry, place: .outdoor) }
    /// Indoors when a run was typed in today or the last session was indoors; else as the entry says.
    private var shownPlace: CardioPlace {
        if let place { return place }
        if model.runToday(of: routine) != nil { return .indoor }
        let ids = Set(model.cardioGroup(entry).map(\.id))
        return model.workouts.first { $0.routineID.map(ids.contains) == true }?.place ?? entry.place ?? .indoor
    }

    init(routine: Routine) { opened = routine }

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
            ScrollView {
                VStack(spacing: Space.m) {
                    if choices.count > 1 {
                        // Which cardio: one tap, the last one done already chosen.
                        FilterBar {
                            ForEach(choices) { choice in
                                FilterChip(model.cardioTitle(choice), isOn: model.cardioGroup(choice).contains { $0.id == entry.id }) { pick(choice) }
                            }
                        }
                    }
                    Picker("Where", selection: Binding(get: { shownPlace }, set: { place = $0; focus = nil })) {
                        Text("Indoor").tag(CardioPlace.indoor)
                        Text("Outdoor").tag(CardioPlace.outdoor)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    if shownPlace == .outdoor { outdoorCard } else { indoorCards }
                }
                .padding(Space.l)
                .animate(value: rows.map(\.id))
                .animate(value: shownPlace)
            }
            .screenSurface()
            .navigationTitle(choices.count > 1 ? EntryKind.cardio.title : model.cardioTitle(entry))
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                if shownPlace == .indoor {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { Task { if await model.saveRun(routine: routine, sections: sections) { dismiss() } } }.disabled(!canSave)
                    }
                }
            }
        }
        .sharedTheme(.forge)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            load()
        }
    }

    /// Another cardio chosen: its own run of today, if one was typed in, takes the rows.
    private func pick(_ choice: Routine) {
        picked = choice
        place = nil
        rows = [Row()]
        focus = nil
        load()
    }

    private func load() {
        do {
            if let run = model.runToday(of: routine) {
                let saved = IndoorRun.sections(of: run).map {
                    Row(distance: Units.distanceText(meters: $0.meters, unit: model.unit), time: $0.seconds.map { Units.clock(seconds: $0) } ?? "")
                }
                if !saved.isEmpty { rows = saved }
            } else if shownPlace == .indoor, let first = rows.first {
                focus = .distance(first.id)
            }
        }
    }

    /// Outdoors: a session on a stopwatch, with distance, pace and the route from GPS. It takes the screen, so it can't
    /// start over an open workout.
    private var outdoorCard: some View {
        let isBusy = model.session != nil || model.cardio != nil
        return VStack(alignment: .leading, spacing: Space.m) {
            Label("Timed, with distance, pace and a map from GPS.", systemImage: "location.fill")
                .textRole(.secondary).foregroundStyle(ThemeColor.dim)
            Button { dismiss(); model.startCardioTimer(outdoor, place: .outdoor) } label: { Label("Start", systemImage: "play.fill") }
                .buttonStyle(.primary)
                .disabled(isBusy)
            if isBusy {
                Text("Finish what is open first: a timed session takes the whole screen.").textRole(.footnote).foregroundStyle(ThemeColor.dim)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }

    /// Indoors: what the machine showed, typed in, a section each time it was reset.
    @ViewBuilder private var indoorCards: some View {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in sectionCard(index: index, row: row) }
                    Button { add() } label: { Label("Add Section", systemImage: "plus") }
                        .buttonStyle(DashedAddButtonStyle())
                        .accessibilityHint("For a treadmill that was reset part-way")
                    totalCard
                    if model.session == nil, model.cardio == nil, model.runToday(of: routine) == nil {
                        Button { dismiss(); model.startCardioTimer(routine, place: .indoor) } label: {
                            Label("Use a Timer Instead", systemImage: "stopwatch").textRole(.footnote).foregroundStyle(ThemeColor.dim)
                                .frame(minHeight: Target.minimum).contentShape(Rectangle())
                        }
                        .buttonStyle(.pressable)
                        .padding(.top, Space.l)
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

    /// The run's sum, on a card warmed by the accent so it reads as the result.
    private var totalCard: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        return VStack(alignment: .leading, spacing: Space.xs) {
            Text("TOTAL").textRole(.label).foregroundStyle(ThemeColor.accent)
            Text(totalText).textRole(.figureMedium).foregroundStyle(ThemeColor.text).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.m)
        .background(shape.fill(ThemeColor.accent.soft()))
        .overlay(shape.strokeBorder(ThemeColor.accent.opacity(0.34), lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Total \(totalText)")
    }

    private func sectionCard(index: Int, row: Row) -> some View {
        let section = Self.section(row, unit: model.unit)
        let binding = Binding(get: { rows.first { $0.id == row.id } ?? row }, set: { new in if let i = rows.firstIndex(where: { $0.id == row.id }) { rows[i] = new } })
        return VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                Text("\(index + 1)").textRole(.figureSmall).fontWeight(.semibold).foregroundStyle(ThemeColor.text)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(ThemeColor.field)).overlay(Circle().strokeBorder(ThemeColor.line, lineWidth: 1))
                    .accessibilityHidden(true)
                Text("Section \(index + 1)").textRole(.columnHeader).foregroundStyle(ThemeColor.dim).accessibilityAddTraits(.isHeader)
                Spacer()
                if let pace = IndoorRun.pace(seconds: section.seconds, meters: section.meters, unit: model.unit) {
                    Text("\(pace) /\(unitName)").textRole(.figureFootnote).foregroundStyle(ThemeColor.dim)
                        .accessibilityLabel("Pace \(pace) per \(model.unit == .lb ? "mile" : "kilometer")")
                }
                // Not in the design: a second section has to be removable, and a card can't be swiped away.
                if rows.count > 1 {
                    Button { rows.removeAll { $0.id == row.id } } label: {
                        Image(systemName: "xmark").textRole(.caption).foregroundStyle(ThemeColor.dim)
                            .frame(width: Target.minimum, height: 22).contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Remove section \(index + 1)")
                }
            }
            HStack(spacing: Space.s) {
                field(binding.distance, title: "DISTANCE", unit: unitName, focus: .distance(row.id),
                      label: "Section \(index + 1) distance, \(model.unit == .lb ? "miles" : "kilometers")")
                    .numericKeyboard()
                field(binding.time, title: "TIME", unit: "min", focus: .time(row.id), label: "Section \(index + 1) time, minutes and seconds")
                    #if os(iOS)
                    .keyboardType(.numbersAndPunctuation)
                    #endif
            }
            if Self.isMalformed(row, unit: model.unit) {
                Text("Can't read that. Time is minutes, or min:sec.").textRole(.footnote).foregroundStyle(ThemeColor.warning)
            }
        }
        .cardSurface()
    }

    /// An input with its name over the number and its unit at the trailing edge, all inside the one box.
    private func field(_ text: Binding<String>, title: String, unit: String, focus field: Field, label: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(title).textRole(.label).foregroundStyle(ThemeColor.dim).accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                TextField("", text: text, prompt: Text("0").foregroundStyle(ThemeColor.faint))
                    .focused($focus, equals: field)
                    .textRole(.figure)
                    .textFieldStyle(.plain)
                    .accessibilityLabel(label)
                Text(unit).textRole(.caption).foregroundStyle(ThemeColor.dim).accessibilityHidden(true)
            }
        }
        .fieldSurface(isFocused: focus == field)
    }
}
