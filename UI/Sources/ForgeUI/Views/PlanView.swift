import ForgeCore
import SharedUI
import SwiftUI

/// One plan line with this week's standing, worked out from the model's workouts.
struct PlanLine: Identifiable {
    let item: PlanItem
    let progress: PlanProgress
    let forToday: Bool
    var id: String { item.id }

    @MainActor static func all(_ model: AppModel, now: Date = .now) -> [PlanLine] {
        model.plan.map { item in
            let progress = item.progress(workouts: model.workouts, guideDays: model.guideDays, now: now)
            return PlanLine(item: item, progress: progress, forToday: item.isForToday(progress, now: now))
        }
    }

    /// The icon of the first workout or routine the line names, or a calendar for a line that names none.
    @MainActor func icon(_ model: AppModel) -> String {
        item.routineIDs.lazy.compactMap { id in model.routines.first { $0.id == id }?.shownIcon }.first
            ?? item.guideIDs.lazy.compactMap { id in model.guides.first { $0.id == id }?.shownIcon }.first
            ?? "calendar"
    }

    /// "4 days a week · Chest + Shoulders, Legs, Back", naming the workouts that count and the routines that go with it.
    @MainActor func subtitle(_ model: AppModel) -> String {
        let names = item.routineIDs.compactMap { id in model.routines.first { $0.id == id }?.title }
            + item.guideIDs.compactMap { id in model.guides.first { $0.id == id }?.title }
        return ([item.cadence] + (names.isEmpty ? [] : [names.joined(separator: ", ")])).joined(separator: " · ")
    }

    /// The week at a glance, said by what was done and never by what wasn't: "Done" once the week's count is reached,
    /// "Done today", "Today" (with "· 2 this week" when some are in), "2 this week", or nothing before the first one.
    /// There is no "behind" and no warning color: the plan is a habit to come back to, not a grade.
    static func chipText(_ progress: PlanProgress, forToday: Bool) -> String? {
        let soFar = progress.doneCount > 0 ? "\(progress.doneCount) this week" : nil
        switch progress.status {
        case .done: return "Done"
        case .open:
            if progress.doneToday { return "Done today" }
            if progress.dueToday { return (["Today"] + [soFar].compactMap(\.self)).joined(separator: " · ") }
            return soFar
        case .notTracked: return forToday ? "Today" : nil
        }
    }

    @ViewBuilder var statusChip: some View {
        if let text = Self.chipText(progress, forToday: forToday) {
            if progress.status == .done || progress.doneToday {
                Chip(text, systemImage: "checkmark", tone: .done)
            } else if text.hasPrefix("Today") {
                Chip(text, tone: .accent)
            } else {
                Chip(text)
            }
        }
    }
}

/// The Workout tab's "This week": each plan line and where it stands, opening the plan.
struct PlanWeekSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            let lines = PlanLine.all(model)
            if lines.isEmpty {
                NavigationLink { PlanScreen() } label: {
                    ListRow("Plan your week", subtitle: "How often each kind of training should happen")
                }
            }
            ForEach(lines) { line in
                NavigationLink { PlanScreen() } label: {
                    ListRow(line.item.title, subtitle: line.subtitle(model), leading: { IconTile(systemImage: line.icon(model)).accessibilityHidden(true) }, trailing: { line.statusChip })
                }
            }
        } header: {
            SectionLabel("This week")
        }
        .listRowBackground(ThemeColor.card.view)
    }
}

/// The plan: every line with its cadence and this week day by day. Tap a line to change it.
struct PlanScreen: View {
    @Environment(AppModel.self) private var model
    @State private var editing: EditTarget?
    @State private var deleting: PlanItem?

    private struct EditTarget: Identifiable { let item: PlanItem?; var id: String { item?.id ?? "new" } }

    var body: some View {
        List {
            Section {
                ForEach(PlanLine.all(model)) { line in
                    Button { editing = EditTarget(item: line.item) } label: {
                        VStack(alignment: .leading, spacing: Space.s) {
                            ListRow(line.item.title, subtitle: line.subtitle(model), leading: { IconTile(systemImage: line.icon(model)).accessibilityHidden(true) }, trailing: { line.statusChip })
                            if line.progress.status != .notTracked { WeekStrip(line: line) }
                            if let notes = line.item.notes {
                                Text(notes).textRole(.footnote).foregroundStyle(ThemeColor.dim)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityHint("Edits this line")
                    .contextMenu {
                        Button("Edit", systemImage: "pencil") { editing = EditTarget(item: line.item) }
                        Button("Delete", systemImage: "trash", role: .destructive) { deleting = line.item }
                    }
                    .swipeActions { Button("Delete", role: .destructive) { deleting = line.item }.tint(ThemeColor.danger) }
                }
                Button { editing = EditTarget(item: nil) } label: { Label("New Line", systemImage: "plus") }
            } footer: {
                Text("A day counts when a workout from the line is logged that day, or one of its routines is marked done. Weeks start on Monday.")
                    .textRole(.footnote).foregroundStyle(ThemeColor.dim)
            }
            .listRowBackground(ThemeColor.card.view)
        }
        .listSurface()
        .navigationTitle("Plan")
        .sheet(item: $editing) { PlanItemEditor(item: $0.item) }
        .confirmationDialog("Delete \(deleting?.title ?? "line")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Delete Line", role: .destructive) { if let p = deleting { model.deletePlanItem(id: p.id) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Workouts and routines are kept.") }
    }
}

/// Monday to Sunday for one line: a tick on a day done, an open ring on a day it may still fall on, a dash on a day it
/// doesn't fall on, with today's letter in the accent.
struct WeekStrip: View {
    let line: PlanLine
    var now: Date = .now

    private static let letters = ["M", "T", "W", "T", "F", "S", "S"]
    private static let names = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

    private var days: [(index: Int, done: Bool, allowed: Bool, isToday: Bool)] {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let done = Set(line.progress.doneDays)
        let allowed = Set(line.item.weekdays ?? Array(1...7))
        return (0..<7).map { i in
            let date = calendar.date(byAdding: .day, value: i, to: start) ?? start
            return (i, done.contains(formatter.string(from: date)), allowed.contains(i + 1), calendar.isDate(date, inSameDayAs: now))
        }
    }

    var body: some View {
        let days = days
        HStack(spacing: 0) {
            ForEach(days, id: \.index) { day in
                VStack(spacing: Space.xxs) {
                    Text(Self.letters[day.index]).textRole(.fine, weight: day.isToday ? .bold : .regular)
                        .foregroundStyle(day.isToday ? ThemeColor.accent : ThemeColor.dim)
                    Image(systemName: day.done ? "checkmark.circle.fill" : day.allowed ? "circle" : "minus")
                        .textRole(.callout)
                        .foregroundStyle(day.done ? ThemeColor.done : day.allowed ? ThemeColor.dim : ThemeColor.faint)
                        .frame(height: 20)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.summary(days.filter(\.done).map(\.index)))
    }

    /// "Done Monday and Wednesday", or "None yet this week".
    static func summary(_ done: [Int]) -> String {
        let words = done.map { names[$0] }
        guard let last = words.last else { return "None yet this week" }
        return "Done " + (words.count == 1 ? last : words.dropLast().joined(separator: ", ") + " and " + last)
    }
}

/// Adds or changes one plan line.
struct PlanItemEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private let isNew: Bool
    @State private var draft: PlanItem

    private static let weekdayNames = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

    init(item: PlanItem?) {
        isNew = item == nil
        _draft = State(initialValue: item ?? PlanItem(title: "", daysPerWeek: 7))
    }

    private var weekdays: Set<Int> { Set(draft.weekdays ?? []) }

    /// Why Save is off, if it is.
    private var problem: String? {
        if draft.title.trimmingCharacters(in: .whitespaces).isEmpty { return "Give the line a name." }
        if let days = draft.weekdays, draft.daysPerWeek > days.count {
            return "\(draft.daysPerWeek) days a week don't fit in \(days.count) picked day\(days.count == 1 ? "" : "s")."
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("Name, like Strength", text: $draft.title) }.listRowBackground(ThemeColor.card.view)
                Section {
                    PickerRow("How often", selection: $draft.daysPerWeek, options: Array(1...7)) { Self.often($0) }
                    PickerRow("Time of day", selection: $draft.partOfDay, options: [nil] + PartOfDay.allCases) { $0?.rawValue.capitalized ?? "Any time" }
                } footer: {
                    Text(draft.cadence).textRole(.footnote).foregroundStyle(ThemeColor.dim)
                }
                .listRowBackground(ThemeColor.card.view)
                Section {
                    FlowLayout(spacing: Space.s) {
                        ForEach(1...7, id: \.self) { day in
                            FilterChip(Self.weekdayNames[day - 1], isOn: weekdays.contains(day)) { toggle(day) }
                        }
                    }
                    .padding(.vertical, Space.xs)
                } header: {
                    SectionLabel("Days")
                } footer: {
                    Text(draft.weekdays == nil ? "Any day. Pick days to keep it to them, like Sat and Sun." : "Only on the days picked.")
                        .textRole(.footnote).foregroundStyle(ThemeColor.dim)
                }
                .listRowBackground(ThemeColor.card.view)
                Section {
                    MultiPickerRow("Workouts that count", selection: idSet(\.routineIDs), options: model.routines.map(\.id), noneLabel: "None") { id in
                        model.routines.first { $0.id == id }?.title ?? ""
                    }
                    MultiPickerRow("Routines", selection: idSet(\.guideIDs), options: model.guides.map(\.id), noneLabel: "None") { id in
                        model.guides.first { $0.id == id }?.title ?? ""
                    }
                } footer: {
                    Text("A day with a logged workout from any of these, or one of these routines marked done, counts toward the week.")
                        .textRole(.footnote).foregroundStyle(ThemeColor.dim)
                }
                .listRowBackground(ThemeColor.card.view)
                Section {
                    NoteField("Notes", text: Binding(get: { draft.notes ?? "" }, set: { draft.notes = $0 }), minLines: 2)
                } footer: {
                    if let problem { Text(problem).textRole(.footnote).foregroundStyle(ThemeColor.warning) }
                }
                .listRowBackground(ThemeColor.card.view)
            }
            .formStyle(.grouped)
            .rowsInList()
            .listSurface()
            .navigationTitle(isNew ? "New Line" : "Edit Line")
            .inlineTitle()
            .sheetActions(doneTitle: "Save", doneDisabled: problem != nil, onCancel: { dismiss() }, onDone: {
                if isNew { draft.position = model.plan.count }
                if model.savePlanItem(draft) { dismiss() }
            })
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 600)
        #endif
        .sharedTheme(.forge)   // a sheet root
    }

    /// "Every day", "Once a week", "4 days a week".
    static func often(_ n: Int) -> String { n == 7 ? "Every day" : n == 1 ? "Once a week" : "\(n) days a week" }

    private func toggle(_ day: Int) {
        var days = weekdays
        if days.contains(day) { days.remove(day) } else { days.insert(day) }
        draft.weekdays = days.isEmpty || days.count == 7 ? nil : days.sorted()
    }

    private func idSet(_ path: WritableKeyPath<PlanItem, [String]>) -> Binding<Set<String>> {
        Binding(get: { Set(draft[keyPath: path]) }, set: { new in
            // Keep the order the ids were picked in, then the newly picked ones in list order.
            let kept = draft[keyPath: path].filter(new.contains)
            let added = (path == \PlanItem.routineIDs ? model.routines.map(\.id) : model.guides.map(\.id)).filter { new.contains($0) && !kept.contains($0) }
            draft[keyPath: path] = kept + added
        })
    }
}
