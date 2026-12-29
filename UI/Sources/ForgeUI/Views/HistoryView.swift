import ForgeCore
import SharedUI
import SwiftUI

enum WorkoutMath {
    static func volumeKg(_ w: Workout) -> Double {
        w.exercises.flatMap(\.sets).filter { $0.completed && $0.type != .warmup }.reduce(0) { $0 + ($1.weightKg ?? 0) * Double($1.reps ?? 0) }
    }

    /// What a session moved: the distance for cardio (a load lifted means nothing for a run), else the volume.
    static func load(_ w: Workout, unit: WeightUnit) -> String? {
        guard w.kind == .cardio else { return Format.volume(kg: volumeKg(w), unit: unit) }
        let meters = w.exercises.flatMap(\.sets).filter(\.completed).reduce(0) { $0 + ($1.distanceMeters ?? 0) }
        return meters > 0 ? Units.distanceText(meters: meters, unit: unit) + (unit == .lb ? " mi" : " km") : nil
    }

    /// A bodyweight log is a day of sets, not a timed session, so it has no duration to show.
    /// Cardio counts its moving time (pauses left out), matching its summary.
    static func seconds(_ w: Workout) -> Int? {
        if w.kind == .bodyweight { return nil }
        let moving = w.exercises.flatMap(\.sets).compactMap(\.durationSeconds).reduce(0, +)
        if w.kind == .cardio, moving > 0 { return moving }
        return w.endedAt.map { Int(($0 - w.startedAt) / 1000) }
    }
}

public struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @State private var month: Date?
    #if os(macOS)
    /// The picked day as a time interval, kept across launches on the Mac so a live reload comes back on the same day.
    @AppStorage("historySelectedDay") private var selectedDayInterval: Double?
    #else
    @State private var selectedDayInterval: Double?
    #endif
    private var selectedDay: Date? {
        get { selectedDayInterval.map(Date.init(timeIntervalSince1970:)) }
        nonmutating set { selectedDayInterval = newValue?.timeIntervalSince1970 }
    }
    @State private var deleting: Workout?
    @State private var editing: Workout?
    @State private var logging = false
    @State private var madeRoutine: String?

    public init() {}

    private var calendar: Calendar {
        var c = Calendar.current
        c.firstWeekday = 2
        return c
    }

    private var shownMonth: Date {
        month ?? selectedDay.flatMap { calendar.dateInterval(of: .month, for: $0)?.start }
            ?? HistoryCalendar.initialMonth(workouts: model.workouts, now: Date(), calendar: calendar)
    }

    /// The selected day's workouts, or everything in the month being shown.
    private var rows: [Workout] {
        if let day = selectedDay { return HistoryCalendar.workouts(on: day, in: model.workouts, calendar: calendar) }
        let range = calendar.dateInterval(of: .month, for: shownMonth)
        let from = Int64((range?.start.timeIntervalSince1970 ?? 0) * 1000), to = Int64((range?.end.timeIntervalSince1970 ?? 0) * 1000)
        return model.workouts.filter { $0.startedAt >= from && $0.startedAt < to }.sorted { $0.startedAt > $1.startedAt }
    }

    /// The selected day's done marks: what was ticked off, with the time it was. The month list stays workouts only.
    private var marks: [GuideDone] {
        guard let day = selectedDay else { return [] }
        return HistoryCalendar.marks(on: day, in: model.guideDays, calendar: calendar).filter { model.entryName(ofMarked: $0.guideID) != nil }
    }

    private func markRow(_ mark: GuideDone) -> some View {
        let time = HistoryCalendar.completionTime(of: mark, calendar: calendar)
        return ListRow(model.entryName(ofMarked: mark.guideID) ?? "", subtitle: time.map { "Done at " + $0.formatted(date: .omitted, time: .shortened) } ?? "Done")
            .rowsInList()
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button("Unmark") {
                    guard let day = selectedDay else { return }
                    Task { await model.toggleGuideDone(mark.guideID, on: day) }
                }.tint(ThemeColor.warning)
            }
    }

    private var rowsTitle: String {
        selectedDay.map { $0.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()) } ?? shownMonth.formatted(.dateTime.month(.wide).year())
    }

    private var calendarCard: some View {
        CalendarCard(month: shownMonth, counts: HistoryCalendar.counts(workouts: model.workouts, calendar: calendar),
                     activity: MonthActivity(workouts: model.workouts, kind: model.kind(of:), guideDays: model.guideDays, guides: model.guides,
                                            cardioRoutineIDs: Set(model.routines(.cardio).map(\.id)), calendar: calendar),
                     calendar: calendar,
                     selectedDay: Binding(get: { selectedDay }, set: { selectedDay = $0 }), onShift: { delta in
            month = HistoryCalendar.month(shownMonth, shiftedBy: delta, calendar: calendar)
            selectedDay = nil
        })
    }

    private var workoutRows: some View {
                Section {
                    ForEach(rows) { w in
                        NavigationLink(value: w.id) { WorkoutRow(workout: w) }
                            .rowsInList()
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button("Delete", role: .destructive) { deleting = w }.tint(ThemeColor.danger)
                                Button("Edit") { editing = w }.tint(ThemeColor.info)
                            }
                            .contextMenu {
                                Button("Edit", systemImage: "pencil") { editing = w }
                                Button("Save as Workout", systemImage: "list.bullet.rectangle") { Task { madeRoutine = await model.saveWorkoutAsRoutine(id: w.id)?.title } }
                                Button("Delete", systemImage: "trash", role: .destructive) { deleting = w }
                            }
                    }
                    ForEach(marks, id: \.self) { markRow($0) }
                    if rows.isEmpty, marks.isEmpty {
                        Text(selectedDay == nil ? "No workouts this month." : "No workouts that day.").foregroundStyle(ThemeColor.dim)
                    }
                } header: {
                    HStack {
                        Text(rowsTitle)
                        Spacer()
                        if selectedDay != nil { Button("Show month") { selectedDay = nil }.textRole(.secondary) }
                    }
                }
                .listRowBackground(ThemeColor.card.view)
    }

    /// On the phone the calendar scrolls with the list; a Mac window has the width to keep it beside the list instead.
    private var layout: some View {
        #if os(macOS)
        HStack(alignment: .top, spacing: 0) {
            calendarCard.frame(width: 380).padding(.leading, Space.xl).padding(.top, Space.m)
            List { workoutRows }.listSurface()
        }
        .screenSurface()
        #else
        List {
            Section { calendarCard }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0))
            workoutRows
        }
        .listSurface()
        #endif
    }

    public var body: some View {
        NavigationStack {
            layout
            .navigationTitle("History")
            .navigationDestination(for: String.self) { id in
                if let w = model.workouts.first(where: { $0.id == id }) { WorkoutDetailView(workout: w) }
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) { Button("Log a past workout", systemImage: "plus") { logging = true } }
            }
            .sheet(isPresented: $logging) {
                WorkoutEditorView(workout: Workout(title: "Workout", startedAt: Int64(Date().timeIntervalSince1970 * 1000)), isNew: true).sharedTheme(.forge)
            }
            .sheet(item: $editing) { WorkoutEditorView(workout: $0).sharedTheme(.forge) }
            .confirmationDialog("Delete this workout?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                Button("Delete Workout", role: .destructive) { if let w = deleting { Task { await model.deleteWorkout(id: w.id) } } }
                Button("Keep It", role: .cancel) {}
            } message: { Text("\(deleting?.title ?? "It") and its sets are removed. You can undo this from Settings → Changes.") }
            .alert("Workout saved", isPresented: Binding(get: { madeRoutine != nil }, set: { if !$0 { madeRoutine = nil } })) {
                Button("OK") {}
            } message: { Text("\(madeRoutine ?? "") is now in your workouts.") }
        }
    }
}

extension Workout: @retroactive Identifiable {}

/// A month of days with a dot in each kind's colour for what was done that day, the month's count of each kind below,
/// and a tap on a day with anything logged showing just that day.
private struct CalendarCard: View {
    let month: Date
    let counts: [Date: Int]
    let activity: MonthActivity
    let calendar: Calendar
    @Binding var selectedDay: Date?
    let onShift: (Int) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: Space.xs), count: 7)

    private var weekdayLetters: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        return (0..<7).map { symbols[($0 + calendar.firstWeekday - 1) % 7] }
    }

    var body: some View {
        VStack(spacing: Space.s) {
            HStack {
                Button { onShift(-1) } label: { Image(systemName: "chevron.left").frame(width: Target.minimum, height: Target.minimum).contentShape(Rectangle()) }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Previous month")
                Spacer()
                Text(month.formatted(.dateTime.month(.wide).year())).textRole(.headline)
                Spacer()
                Button { onShift(1) } label: { Image(systemName: "chevron.right").frame(width: Target.minimum, height: Target.minimum).contentShape(Rectangle()) }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Next month")
            }
            LazyVGrid(columns: columns, spacing: Space.xs) {
                ForEach(Array(weekdayLetters.enumerated()), id: \.offset) { _, letter in
                    Text(letter).font(.caption2.weight(.semibold)).foregroundStyle(ThemeColor.dim).frame(height: 20)
                }
                ForEach(Array(HistoryCalendar.cells(forMonthOf: month, calendar: calendar).enumerated()), id: \.offset) { _, day in
                    if let day { dayCell(day) } else { Color.clear.frame(height: 44) }
                }
            }
            monthCounts
        }
        .padding(Space.m)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(ThemeColor.card))
        .frame(maxWidth: 520)   // on a wide Mac window a full-width month is mostly empty circles
    }

    /// The month at a glance: one line per kind done this month, in the kind's colour. Kinds not done are left out.
    @ViewBuilder private var monthCounts: some View {
        let counts = activity.counts(inMonthOf: month, calendar: calendar)
        if !counts.isEmpty {
            FlowLayout(spacing: Space.xs, itemSpacing: Space.m) {
                ForEach(counts, id: \.0) { kind, n in
                    HStack(spacing: Space.xs) {
                        Circle().fill(kind.color).frame(width: 8, height: 8).accessibilityHidden(true)
                        Text(kind.title).textRole(.caption).foregroundStyle(ThemeColor.text)
                        Text(kind.countLabel(n)).textRole(.caption).monospacedDigit().foregroundStyle(ThemeColor.dim)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, Space.xs)
        }
    }

    private func dayCell(_ day: Date) -> some View {
        let count = counts[day] ?? 0
        let kinds = TrainingKind.allCases.filter { activity.days[day]?.contains($0) == true }
        let selected = selectedDay.map { calendar.isDate($0, inSameDayAs: day) } ?? false
        let today = calendar.isDateInToday(day)
        let hasEntries = count > 0 || activity.markedDays.contains(day)
        return Button {
            guard hasEntries else { return }
            selectedDay = selected ? nil : day
        } label: {
            VStack(spacing: 3) {
                Text("\(calendar.component(.day, from: day))")
                    .font(.subheadline.weight(kinds.isEmpty ? .regular : .bold).monospacedDigit())
                    .foregroundStyle(today ? ThemeColor.accent : (kinds.isEmpty ? ThemeColor.dim : ThemeColor.text))
                HStack(spacing: 2) {
                    ForEach(kinds, id: \.self) { Circle().fill($0.color).frame(width: 5, height: 5) }
                }
                .frame(height: 5)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(RoundedRectangle(cornerRadius: Radius.small, style: .continuous).fill(ThemeColor.raised.opacity(selected ? 1 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .disabled(!hasEntries)
        .accessibilityLabel(day.formatted(date: .abbreviated, time: .omitted) + (kinds.isEmpty ? "" : ", " + kinds.map(\.title).joined(separator: ", ")))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct WorkoutRow: View {
    @Environment(AppModel.self) private var model
    let workout: Workout

    var body: some View {
        let sets = workout.exercises.reduce(0) { $0 + $1.sets.count }
        // A bodyweight day is the day's sets, not a timed session with a start time and a load lifted.
        let meta = workout.kind == .bodyweight
            ? [Format.date(workout.startedAt).formatted(date: .abbreviated, time: .omitted), "\(sets) set\(sets == 1 ? "" : "s")"].joined(separator: " · ")
            : [Format.date(workout.startedAt).formatted(date: .abbreviated, time: .shortened),
                    WorkoutMath.seconds(workout).map(DisplayFormat.duration(seconds:)),
                    WorkoutMath.load(workout, unit: model.unit),
                workout.isOffDay ? "Off day" : nil].compactMap { $0 }.joined(separator: " · ")
        let exercises = workout.exercises.map { model.name(for: $0.exerciseID) }.joined(separator: ", ")
        // The subtitle is two lines at most: the facts, then the exercises (cut short when long).
        VStack(alignment: .leading, spacing: Space.xxs) {
            ListRow(model.entryName(workout), subtitle: exercises.isEmpty ? meta : meta + "\n" + exercises)
            // How its playlist tend went, kept with the workout: a result that came after the finish screen closed shows here.
            if let tend = model.tendStatus[workout.id] { TendRowLine(status: tend) }
        }
    }
}

struct WorkoutDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let workout: Workout
    @State private var confirmDelete = false
    @State private var editing = false
    @State private var madeRoutine: String?

    var body: some View {
        List {
            Section {
                StatLine(parts: [WorkoutMath.seconds(workout).map(DisplayFormat.duration(seconds:)),
                                 WorkoutMath.load(workout, unit: model.unit),
                                 "\(workout.exercises.flatMap(\.sets).count) sets", workout.isOffDay ? "Off day" : nil].compactMap { $0 })
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0))
            }
            if let route = workout.route, route.count > 1 { RunRouteSection(route: route, unit: model.unit) }
            if let r = model.recovery(for: workout) {
                Section("Recovery that morning") {
                    if let sleep = r.sleepSeconds { LabeledContent("Sleep", value: DisplayFormat.duration(seconds: sleep)) }
                    if let score = r.sleepScore { LabeledContent("Sleep score", value: Units.trimmed(score, places: 0)) }
                    if let hrv = r.hrvMs { LabeledContent("HRV", value: Units.trimmed(hrv, places: 0) + " ms") }
                    if let hr = r.restingHR { LabeledContent("Resting heart rate", value: Units.trimmed(hr, places: 0) + " bpm") }
                    Text(r.source == "eight_sleep" ? "From Eight Sleep" : "From Apple Health").textRole(.caption).foregroundStyle(ThemeColor.dim)
                }.listRowBackground(ThemeColor.card.view)
            }
            if let tend = model.tendStatus[workout.id] {
                Section("Playlist") { TendStatusLine(status: tend).textRole(.body) }.listRowBackground(ThemeColor.card.view)
            }
            if let notes = workout.notes { Section("Notes") { Text(notes) }.listRowBackground(ThemeColor.card.view) }
            ForEach(Array(workout.exercises.enumerated()), id: \.offset) { _, block in
                let tracking = model.exercises.first { $0.id == block.exerciseID }?.tracking ?? .weightReps
                Section(model.name(for: block.exerciseID)) {
                    ForEach(Array(block.sets.enumerated()), id: \.offset) { j, set in
                        HStack {
                            Text(set.type == .normal ? "\(j + 1)" : String(set.type.rawValue.first!).uppercased()).foregroundStyle(ThemeColor.dim).frame(width: 28, alignment: .leading)
                            Text(SetFormat.describe(set, tracking: tracking, unit: model.unit))
                            if let target = set.target {
                                let goal = SetFormat.describe(SetEntry(weightKg: target.weightKg, reps: target.reps), tracking: tracking, unit: model.unit)
                                Text(Overload.hit(target, set) ? "target met" : "target \(goal)").textRole(.caption)
                                    .foregroundStyle(Overload.hit(target, set) ? ThemeColor.done : ThemeColor.dim)
                            }
                            if let rpe = set.rpe { Spacer(); Text("RPE \(Units.trimmed(rpe))").textRole(.caption).foregroundStyle(ThemeColor.dim) }
                        }
                    }
                    if let notes = block.notes { Text(notes).textRole(.footnote).foregroundStyle(ThemeColor.dim) }
                }.listRowBackground(ThemeColor.card.view)
            }
        }
        .listSurface()
            .navigationTitle(workout.title)
        .inlineTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Edit", systemImage: "pencil") { editing = true }
                    Button("Save as Workout", systemImage: "list.bullet.rectangle") { Task { madeRoutine = await model.saveWorkoutAsRoutine(id: workout.id)?.title } }
                    Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .sheet(isPresented: $editing) { WorkoutEditorView(workout: workout).sharedTheme(.forge) }
        .alert("Workout saved", isPresented: Binding(get: { madeRoutine != nil }, set: { if !$0 { madeRoutine = nil } })) {
            Button("OK") {}
        } message: { Text("\(madeRoutine ?? "") is now in your workouts.") }
        .confirmationDialog("Delete this workout?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Workout", role: .destructive) { dismiss(); Task { await model.deleteWorkout(id: workout.id) } }
            Button("Cancel", role: .cancel) {}
        }
    }
}

extension TrainingKind {
    /// Each kind's colour, from the theme: Strength the accent, Cardio blue, Mobility gold, Flexibility bone, Bodyweight grey.
    var color: AnyShapeStyle {
        switch self {
        case .strength: AnyShapeStyle(ThemeColor.accent)
        case .cardio: AnyShapeStyle(ThemeColor.info)
        case .mobility: AnyShapeStyle(ThemeColor.record)
        case .flexibility: AnyShapeStyle(ThemeExtra("bone"))
        case .bodyweight: AnyShapeStyle(ThemeColor.faint)
        }
    }
}
