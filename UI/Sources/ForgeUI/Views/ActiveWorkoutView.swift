import ForgeCore
import SharedUI
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// The screen used while lifting: exercises, set rows, rest timer. Leaving is one tap away and writes nothing.
///
/// Every exercise and set has a stable identity, so rows animate in and out and keep their own state, and each card and row is
/// `Equatable` so typing in one set doesn't re-render the other fifty.
public struct ActiveWorkoutView: View {
    @Environment(AppModel.self) private var model
    let session: WorkoutSession
    @State private var showPicker = false
    @State private var swapIndex: Int?
    @State private var confirmLeave = false
    @State private var finishing = false
    @State private var message: String?
    /// Reordering shows each exercise as one draggable line; the cards come back when it ends.
    @State private var reordering = false

    public init(session: WorkoutSession) { self.session = session }

    private var allSets: [SetEntry] { session.workout.exercises.flatMap(\.sets) }
    private var loggedCount: Int { allSets.filter(\.completed).count }

    public var body: some View {
        NavigationStack {
            Group {
                if reordering { reorderList } else { cards }
            }
            .animate(value: reordering)
            .screenSurface()
            .safeAreaInset(edge: .bottom) { RestBar(session: session) }
            .navigationTitle(session.workout.title)
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { leave() } label: { Label("Leave workout", systemImage: "xmark") }
                }
                ToolbarItem(placement: .primaryAction) {
                    if reordering { Button("Done") { reordering = false }.bold() } else { Button("Finish") { finish() }.bold() }
                }
                #if os(iOS)
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                }
                #endif
            }
            .sheet(isPresented: $showPicker) { ExercisePickerView { session.addExercise($0) } }
            .sheet(item: Binding(get: { swapIndex.map(SwapTarget.init) }, set: { swapIndex = $0?.index })) { target in
                ExercisePickerView { session.swapExercise(at: target.index, with: $0) }
            }
            .confirmationDialog("Leave this workout?", isPresented: $confirmLeave, titleVisibility: .visible) {
                Button("Leave Without Saving", role: .destructive) { model.discardWorkout() }
                Button("Keep Working", role: .cancel) {}
            } message: { Text("The \(loggedCount) \(loggedCount == 1 ? "set" : "sets") you've logged won't be saved.") }
            .alert("Can't finish yet", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK") {}
            } message: { Text(message ?? "") }
        }
    }

    /// One line per exercise, dragged into order. Reached by a long press on an exercise's name.
    private var reorderList: some View {
        List {
            Section {
                ForEach(BlockRowItem.items(workout: session.workout, ids: session.blockIDs, setIDs: session.setIDs)) { row in
                    ReorderRow(name: model.name(for: row.block.exerciseID), setCount: row.block.sets.count)
                }
                .onMove { source, destination in
                    // One row is dragged at a time; the list reports where it lands as a gap, the session wants its final place.
                    guard let from = source.first else { return }
                    session.moveExercise(from: from, to: destination > from ? destination - 1 : destination)
                }
                .listRowBackground(ThemeColor.card.view)
            } footer: {
                Text("Drag to reorder, then tap Done.").foregroundStyle(ThemeColor.dim)
            }
        }
        .listSurface()
        #if os(iOS)
        .environment(\.editMode, .constant(.active))     // shows the drag handles
        #endif
    }

    private var cards: some View {
            ScrollView {
                LazyVStack(spacing: Space.m) {
                    ElapsedHeader(startedAt: session.workout.startedAt, offDay: session.workout.isOffDay) { session.setOffDay(!session.workout.isOffDay) }
                    let items = BlockRowItem.items(workout: session.workout, ids: session.blockIDs, setIDs: session.setIDs)
                    part(.before, items)
                    ForEach(items.filter { $0.block.phase == nil }) { card($0) }
                    Button { showPicker = true } label: { Label("Add Exercise", systemImage: "plus") }
                        .buttonStyle(.secondary)
                        .padding(.top, Space.xs)
                    part(.after, BlockRowItem.items(workout: session.workout, ids: session.blockIDs, setIDs: session.setIDs))
                    AlsoTodayView().padding(.top, Space.l)
                    // Finishing is also here, where the thumb already is after the last set; it lights up once every set is ticked.
                    if loggedCount > 0 {
                        if loggedCount == allSets.count {
                            Button("Finish Workout") { finish() }.buttonStyle(.primary)
                        } else {
                            Button("Finish Workout") { finish() }.buttonStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal, Space.l)
                .padding(.bottom, Space.xl)
                .animate(value: session.blockIDs)
            }
            .scrollDismissesKeyboard(.interactively)
    }

    /// The routine this workout started from, for its before and after steps.
    private var routine: Routine? { session.workout.routineID.flatMap { id in model.routines.first { $0.id == id } } }

    /// "Before you work out" or "After you work out": the routine's steps, then the exercises that sit there.
    @ViewBuilder private func part(_ phase: BlockPhase, _ items: [BlockRowItem]) -> some View {
        let inPart = items.filter { $0.block.phase == phase }
        let prep = routine?.prep(phase)
        if prep != nil || !inPart.isEmpty {
            PrepSectionView(phase: phase, prep: prep, embedsGuides: phase == .before && routine.map(model.kind(of:)) == .strength)
                .padding(.top, phase == .after ? Space.l : 0)
            ForEach(inPart) { card($0) }
        }
    }

    @ViewBuilder private func card(_ row: BlockRowItem) -> some View {
        let block = row.block
        let exercise = model.exercise(for: block.exerciseID)
        let target = session.blockIndex(row.id).flatMap { session.target(exercise: $0) }
        ExerciseCard(session: session, blockID: row.id, block: block,
                     setIDs: row.setIDs, previous: session.previous[block.exerciseID] ?? [],
                     alternatives: (block.alternatives ?? []).compactMap { id in model.exercise(for: id).map { Alternative(id: id, name: $0.name) } },
                     guidance: Guidance.make(block: block, previous: session.previous[block.exerciseID] ?? [], target: target,
                                             tracking: exercise?.tracking ?? .weightReps, unit: model.unit,
                                             offDay: session.workout.isOffDay, targetsOn: model.targetsOn),
                     stopwatch: session.stopwatch?.blockID == row.id ? session.stopwatch : nil,
                     name: model.name(for: block.exerciseID), isMainLift: model.isMainLift(block.exerciseID),
                     caption: [exercise?.primaryMuscle.map(Muscles.title), exercise?.equipment.map(Muscles.title)].compactMap { $0 }.joined(separator: " · "),
                     tracking: exercise?.tracking ?? .weightReps, unit: model.unit, defaultRest: model.defaultRestSeconds,
                     onSwap: { swapIndex = session.blockIndex(row.id) },
                     onReorder: session.blockIDs.count > 1 ? { reordering = true } : nil)
            .equatable()
            .enters(from: .bottom)
    }

    /// Nothing logged yet (a misclick) leaves straight away; otherwise it asks first.
    private func leave() {
        if session.hasLoggedSets { confirmLeave = true } else { model.discardWorkout() }
    }

    private func finish() {
        guard !finishing else { return }
        finishing = true
        Task {
            defer { finishing = false }
            do { try await model.finishWorkout() } catch WorkoutSessionError.nothingToSave {
                message = "Complete at least one set before finishing, or leave the workout."
            } catch { message = "\(error)" }
        }
    }

    private struct SwapTarget: Identifiable { let index: Int; var id: Int { index } }
}

/// One exercise card's data, taken together so a card SwiftUI is still animating out never looks itself up by a stale position.
struct BlockRowItem: Identifiable {
    let id: UUID
    let index: Int
    let block: ExerciseBlock
    let setIDs: [UUID]

    static func items(workout: Workout, ids: [UUID], setIDs: [[UUID]]) -> [BlockRowItem] {
        zip(ids, zip(workout.exercises, setIDs)).enumerated().map { i, pair in
            BlockRowItem(id: pair.0, index: i, block: pair.1.0, setIDs: pair.1.1)
        }
    }
}

/// One set row's data, for the same reason.
struct SetRowItem: Identifiable {
    let id: UUID
    let entry: SetEntry
    let previous: SetEntry?
    /// "W", "F", "D", or the set's number among the normal sets.
    let label: String

    static func items(sets: [SetEntry], ids: [UUID], previous: [SetEntry]) -> [SetRowItem] {
        var normalCount = 0
        let matched = WorkoutSession.matching(previous, to: sets)
        return zip(ids, sets).enumerated().map { j, pair in
            let label: String
            switch pair.1.type {
            case .warmup: label = pair.1.isRamp ? "R" : "W"
            case .failure: label = "F"
            case .drop: label = "D"
            case .normal: normalCount += 1; label = "\(normalCount)"
            }
            return SetRowItem(id: pair.0, entry: pair.1, previous: matched[j], label: label)
        }
    }
}

/// Another exercise that can fill a slot ("or …").
struct Alternative: Equatable, Identifiable {
    let id: String
    let name: String
}

/// The change beside a suggestion: its words, with the arrow only on a step up.
private struct ChangeLabelStyle: LabelStyle {
    let showsIcon: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Space.xxs) {
            if showsIcon { configuration.icon.accessibilityHidden(true) }
            configuration.title
        }
    }
}

/// An exercise as one line, for the reorder lists: its name and how many sets it has.
struct ReorderRow: View {
    let name: String
    let setCount: Int

    var body: some View {
        HStack {
            Text(name).foregroundStyle(ThemeColor.text).lineLimit(1)
            Spacer(minLength: Space.s)
            Text(RoutineMath.sets(setCount)).textRole(.secondary).foregroundStyle(ThemeColor.dim)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ElapsedHeader: View {
    let startedAt: Int64
    let offDay: Bool
    let toggleOffDay: () -> Void
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = Int(context.date.timeIntervalSince(Format.date(startedAt)))
            HStack(spacing: Space.s) {
                Image(systemName: "clock")
                Text(Units.clock(seconds: elapsed)).monospacedDigit().contentTransition(.numericText())
                    .accessibilityLabel("Elapsed").accessibilityValue(Units.clock(seconds: elapsed))
                Spacer()
                FilterChip(offDay ? "Off day · 80%" : "Off day", systemImage: offDay ? "moon.fill" : "moon", isOn: offDay, action: toggleOffDay)
                    .accessibilityLabel("Off day")
                .accessibilityValue(offDay ? "On, weights at 80 percent" : "Off")
                .accessibilityHint("Lighter weights today. Your routine and next time's numbers stay as they are.")
            }
            .textRole(.secondary)
            .foregroundStyle(ThemeColor.dim)
        }
    }
}

struct ExerciseCard: View, Equatable {
    let session: WorkoutSession
    let blockID: UUID
    let block: ExerciseBlock
    let setIDs: [UUID]
    let previous: [SetEntry]
    /// The exercises that can be done instead of this one.
    let alternatives: [Alternative]
    /// Last time, today's suggestion and why; nil when there is neither.
    let guidance: Guidance?
    /// This exercise's stopwatch, running or paused; nil when it has none going.
    let stopwatch: ExerciseStopwatch?
    let name: String
    /// A main lift stands out: its name a size up under a quiet label.
    var isMainLift = false
    let caption: String
    let tracking: TrackingType
    let unit: WeightUnit
    let defaultRest: Int
    let onSwap: () -> Void
    /// Switches the screen to the one-line-per-exercise list for dragging; nil when there is nothing to reorder.
    let onReorder: (() -> Void)?
    // Not private, so tests can build a card (the memberwise init).
    @State var customRest = false
    @State var showProgress = false

    /// Everything the card shows; the session and the closure are how it acts, not what it displays.
    static func == (a: ExerciseCard, b: ExerciseCard) -> Bool {
        a.blockID == b.blockID && (a.onReorder == nil) == (b.onReorder == nil) && a.block == b.block && a.setIDs == b.setIDs && a.previous == b.previous
            && a.alternatives == b.alternatives && a.guidance == b.guidance && a.stopwatch == b.stopwatch && a.name == b.name && a.isMainLift == b.isMainLift && a.caption == b.caption && a.tracking == b.tracking && a.unit == b.unit && a.defaultRest == b.defaultRest
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .top, spacing: Space.xs) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    ExerciseTitle(name: name, isMainLift: isMainLift)
                    if !caption.isEmpty { Text(caption).textRole(.caption).foregroundStyle(ThemeColor.dim) }
                }
                .longPressDims { onReorder?() }
                GoalTags(ids: block.goals)
                Spacer(minLength: 4)
                restChip
                Menu {
                    Button("Progress", systemImage: "chart.line.uptrend.xyaxis") { showProgress = true }
                    Button("Swap Exercise", systemImage: "arrow.left.arrow.right", action: onSwap)
                    if let onReorder { Button("Reorder Exercises", systemImage: "arrow.up.arrow.down", action: onReorder) }
                    Button("Remove Exercise", systemImage: "trash", role: .destructive) { if let i = session.blockIndex(blockID) { session.removeExercise(at: i) } }
                } label: {
                    Image(systemName: "ellipsis").font(.title3).foregroundStyle(ThemeColor.dim).frame(width: Target.minimum, height: Target.minimum)
                }
                .accessibilityLabel("Exercise options")
            }
            if let guidance { guidanceRows(guidance) }
            if !alternatives.isEmpty, !block.sets.contains(where: \.completed) { alternativesRow }
            TextField("", text: Binding(get: { block.notes ?? "" }, set: { text in if let i = session.blockIndex(blockID) { session.setNotes(exercise: i, text) } }),
                      prompt: Text("Notes").foregroundStyle(ThemeColor.dim))
                .textRole(.secondary)
                .padding(.bottom, Space.s)
            HStack(spacing: Space.s) {
                Text("SET").frame(width: 32)
                Text("PREVIOUS").frame(maxWidth: .infinity)
                ForEach(tracking.columns, id: \.self) { Text($0.title(unit: unit, tracking: tracking)).frame(width: 64) }
                Spacer().frame(width: Target.minimum)
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(ThemeColor.dim)
            VStack(spacing: Space.xs) {
                ForEach(SetRowItem.items(sets: block.sets, ids: setIDs, previous: previous)) { row in
                    SetRow(session: session, blockID: blockID, setID: row.id, entry: row.entry, previous: row.previous,
                           label: row.label, tracking: tracking, unit: unit)
                        .equatable()
                        .enters(from: .top)
                }
            }
            .animate(value: setIDs)
            if tracking.columns.contains(.duration) { stopwatchRow.padding(.top, Space.s) }
            Button { if let i = session.blockIndex(blockID) { session.addSet(toExercise: i) } } label: { Label("Add Set", systemImage: "plus") }
                .buttonStyle(.secondary)
                .padding(.top, Space.s)
        }
        .cardSurface()
        .sheet(isPresented: $showProgress) {
            NavigationStack {
                ExerciseDetailView(exerciseID: block.exerciseID)
                    .inlineTitle()
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { showProgress = false } } }
            }
            .sharedTheme(.forge)
        }
    }

    /// "or …": tap one to do it instead. Offered until a set is ticked.
    private var alternativesRow: some View {
        FilterBar {
            Text("or").textRole(.columnHeader).foregroundStyle(ThemeColor.dim)
            ForEach(alternatives) { choice in
                FilterChip(choice.name, isOn: false) { if let i = session.blockIndex(blockID) { session.chooseAlternative(exercise: i, choice.id) } }
                    .accessibilityLabel("Do \(choice.name) instead")
            }
        }
    }

    /// Timed exercises (a run, a hold) get a stopwatch; stopping it writes the time into the next set that isn't done.
    @ViewBuilder private var stopwatchRow: some View {
        if let stopwatch {
            HStack(spacing: Space.m) {
                if let startedAt = stopwatch.startedAt {
                    TimelineView(.periodic(from: startedAt, by: 1)) { context in
                        Text(Units.clock(seconds: stopwatch.elapsedSeconds(now: context.date)))
                            .font(.title.weight(.bold).monospacedDigit()).foregroundStyle(ThemeColor.accent)
                            .contentTransition(.numericText())
                    }
                    .accessibilityLabel("Stopwatch")
                } else {
                    Text(Units.clock(seconds: stopwatch.elapsedSeconds(now: Date())))
                        .font(.title.weight(.bold).monospacedDigit()).foregroundStyle(ThemeColor.dim)
                        .accessibilityLabel("Stopwatch, paused")
                }
                Spacer()
                if stopwatch.isPaused {
                    Button("Resume") { session.resumeStopwatch() }.buttonStyle(.secondary(fills: false))
                } else {
                    Button("Pause") { session.pauseStopwatch() }.buttonStyle(.secondary(fills: false))
                }
                Button("Stop") { session.stopStopwatch() }.buttonStyle(.primary(compact: true))
            }
        } else {
            Button { if let i = session.blockIndex(blockID) { session.startStopwatch(exercise: i) } } label: { Label("Start Stopwatch", systemImage: "stopwatch") }
                .buttonStyle(.secondary)
        }
    }

    /// Two labelled lines, read without a tap: what was done last time, and what is suggested today with how it differs
    /// (in the accent, with an arrow, on a step up). Under them, why. The chart button opens how the exercise has gone.
    private func guidanceRows(_ guidance: Guidance) -> some View {
        HStack(alignment: .top, spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Space.s, verticalSpacing: Space.xxs) {
                    if let lastTime = guidance.lastTime {
                        GridRow {
                            Text("Last time").textRole(.caption).foregroundStyle(ThemeColor.dim)
                            Text(lastTime).textRole(.figureFootnote).foregroundStyle(ThemeColor.text)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    GridRow {
                        Text("Suggested").textRole(.caption).foregroundStyle(ThemeColor.dim)
                        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                            Text(guidance.suggested ?? "None").textRole(.figureFootnote, weight: .semibold)
                                .foregroundStyle(guidance.suggested == nil ? ThemeColor.dim : ThemeColor.text)
                            if let change = guidance.change {
                                Label(change, systemImage: guidance.stepsUp ? "arrow.up" : "equal")
                                    .labelStyle(ChangeLabelStyle(showsIcon: guidance.stepsUp))
                                    .textRole(.figureFootnote, weight: .semibold)
                                    .foregroundStyle(guidance.stepsUp ? ThemeColor.accent : ThemeColor.dim)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                Text(guidance.note).textRole(.footnote).foregroundStyle(ThemeColor.dim).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button { showProgress = true } label: {
                Image(systemName: "chart.line.uptrend.xyaxis").foregroundStyle(ThemeColor.dim)
                    .frame(width: Target.minimum, height: Target.minimum).contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("Progress")
            .accessibilityHint("Shows how this exercise has gone over time")
        }
        .padding(.bottom, Space.xs)
    }

    /// The rest after this exercise's sets, adjustable per exercise: Off, the app default, or a fixed time.
    private var restChip: some View {
        let isOff = block.restSeconds == ExerciseBlock.restOff
        return MenuChip("Rest", systemImage: isOff ? "timer.slash" : "timer",
                        value: RestOptions.shortLabel(for: block.restSeconds, defaultSeconds: defaultRest), isActive: !isOff) {
            RestMenuItems(seconds: block.restSeconds, defaultSeconds: defaultRest) { seconds in
                if let i = session.blockIndex(blockID) { session.setRest(exercise: i, seconds: seconds) }
            } onCustom: { customRest = true }
        }
        // Plain: the time in the accent beside the exercise name, as before; a filled chip crowded long names.
        .menuChipStyle(.plain)
        .accessibilityLabel("Rest timer")
        .accessibilityValue(RestOptions.label(for: block.restSeconds, defaultSeconds: defaultRest))
        .sheet(isPresented: $customRest) {
            RestCustomSheet(initial: RestOptions.customStart(for: block.restSeconds, defaultSeconds: defaultRest)) { seconds in
                if let i = session.blockIndex(blockID) { session.setRest(exercise: i, seconds: seconds) }
            }
        }
    }
}

private struct SetRow: View, Equatable {
    let session: WorkoutSession
    let blockID: UUID
    let setID: UUID
    let entry: SetEntry
    let previous: SetEntry?
    let label: String
    let tracking: TrackingType
    let unit: WeightUnit

    /// The set's target as ghost numbers, else last time's.
    private var ghost: SetEntry? {
        entry.target.map { SetEntry(weightKg: $0.weightKg, reps: $0.reps) } ?? previous
    }

    static func == (a: SetRow, b: SetRow) -> Bool {
        a.blockID == b.blockID && a.setID == b.setID && a.entry == b.entry && a.previous == b.previous && a.label == b.label
            && a.tracking == b.tracking && a.unit == b.unit
    }

    private func edit(_ change: (WorkoutSession, Int, Int) -> Void) {
        guard let b = session.blockIndex(blockID), let j = session.setIndex(block: blockID, set: setID) else { return }
        change(session, b, j)
    }

    var body: some View {
        HStack(spacing: Space.s) {
            Menu {
                ForEach([SetType.normal, .warmup, .failure, .drop], id: \.self) { type in
                    Button(type.rawValue.capitalized) { edit { s, b, j in s.update(exercise: b, set: j) { $0.type = type; if type != .warmup { $0.rampPercent = nil } } } }
                }
                Button("Delete Set", systemImage: "trash", role: .destructive) { edit { s, b, j in s.removeSet(exercise: b, set: j) } }
            } label: {
                Text(label).font(.headline.monospacedDigit())
                    .foregroundStyle(entry.isRamp ? ThemeColor.dim : entry.type == .normal ? ThemeColor.text : ThemeColor.accent)
                    .frame(width: 32, height: Target.minimum)
            }
            .accessibilityLabel(entry.isRamp ? "Ramp set options" : "Set \(label) options")
            // A ramp-up set says what it is instead of last time's numbers: lighter sets ahead of the work.
            Group {
                if let share = entry.rampPercent {
                    // The row's "R" already says ramp, so at large text sizes the chip keeps just the share.
                    ViewThatFits(in: .horizontal) {
                        Chip("Ramp · \(Int((share * 100).rounded()))%")
                        Chip("\(Int((share * 100).rounded()))%")
                    }
                } else if let target = entry.target, Overload.hit(target, entry) {
                    // A quiet mark for a target met; a miss shows nothing different.
                    Label("Target", systemImage: "checkmark.seal.fill").textRole(.footnote).foregroundStyle(ThemeColor.done)
                        .accessibilityLabel("Target met")
                } else {
                    // A step up is said once, on the card's target chip, not again on every row.
                    Text(previous.map { SetFormat.describe($0, tracking: tracking, unit: unit) } ?? "–")
                        .textRole(.figureFootnote).foregroundStyle(ThemeColor.dim)
                }
            }
            .frame(maxWidth: .infinity)
            ForEach(tracking.columns, id: \.self) { column in
                ValueField(placeholder: ghost.map { column.text(of: $0, unit: unit) } ?? "", initial: column.text(of: entry, unit: unit)) { text in
                    edit { s, b, j in s.update(exercise: b, set: j) { column.apply(text, to: &$0, unit: unit) } }
                }
                .frame(width: 64)
            }
            Button { edit { s, b, j in s.toggleComplete(exercise: b, set: j) } } label: {
                CheckCircle(isDone: entry.completed)
                    .frame(width: Target.minimum, height: Target.minimum)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(entry.completed ? "Set \(label) done" : "Mark set \(label) done")
            #if os(iOS)
            .sensoryFeedback(.success, trigger: entry.completed) { _, done in done }          // the app's heartbeat: a set ticked off
            #endif
        }
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(entry.completed ? AnyShapeStyle(ThemeColor.done.soft(.mark)) : AnyShapeStyle(Color.clear)))
        .swipeToDelete(label: "Delete set \(label)") { edit { s, b, j in s.removeSet(exercise: b, set: j) } }
        .animate(value: entry.completed)
    }
}

private struct RestBar: View {
    let session: WorkoutSession

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let remaining = session.rest.remaining(at: context.date)
            let running = remaining > 0
            Group {
                if running {
                    // Studio Glass's rest capsule: the accent's chip tint over a solid raised ground (so the list
                    // scrolling under it never shows through), with a 1 pt accent outline.
                    HStack(spacing: Space.s) {
                        Image(systemName: "timer").foregroundStyle(ThemeColor.accent).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Rest").textRole(.caption).foregroundStyle(ThemeColor.dim)
                            Text(Units.clock(seconds: remaining))
                                .font(.title2.weight(.bold).monospacedDigit()).foregroundStyle(ThemeColor.text)
                                .contentTransition(.numericText(countsDown: true))
                                .animation(.snappy(duration: 0.2), value: remaining)
                        }
                        Spacer(minLength: Space.xs)
                        Button("−15") { session.adjustRest(by: -15) }.buttonStyle(.secondary(fills: false))
                        Button("+15") { session.adjustRest(by: 15) }.buttonStyle(.secondary(fills: false))
                        Button("Skip") { session.skipRest() }.buttonStyle(.primary(compact: true, capsule: true))
                    }
                    .padding(.leading, Space.l).padding(.trailing, Space.s).padding(.vertical, Space.xs)
                    .background {
                        Capsule(style: .continuous).fill(ThemeColor.raised)
                        Capsule(style: .continuous).fill(ThemeColor.accent.soft(.chip))
                        Capsule(style: .continuous).strokeBorder(ThemeColor.accent, lineWidth: 1)
                    }
                    .padding(.horizontal, Space.m).padding(.bottom, Space.s)
                    .accessibilityElement(children: .contain)
                    .enters(from: .bottom)
                }
            }
            .animate(value: running)
            #if os(iOS)
            .sensoryFeedback(.impact(weight: .medium), trigger: running) { was, now in was && !now }   // rest is over
            #endif
        }
    }
}
