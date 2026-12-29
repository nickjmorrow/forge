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
    @State private var confirmKeepOrder = false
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
                // The day's other routines, reachable from anywhere in the workout: always in the bar, never scrolled away.
                ToolbarItem(placement: .primaryAction) { if !reordering { AlsoTodayPill() } }
                ToolbarItem(placement: .primaryAction) {
                    if reordering { Button("Done") { reordering = false }.bold() } else { Button("Finish") { finish() }.buttonStyle(.primary(compact: true, capsule: true)) }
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
            // The exercises were dragged into a new order: leaving can keep it on the routine, with no workout recorded.
            .confirmationDialog("Keep this order for \(session.workout.title)?", isPresented: $confirmKeepOrder, titleVisibility: .visible) {
                Button("Keep Order and Leave") { Task { await model.discardWorkoutKeepingOrder() } }
                Button("Leave Without Keeping", role: .destructive) { model.discardWorkout() }
                Button("Keep Working", role: .cancel) {}
            } message: {
                Text(loggedCount == 0 ? "No workout is recorded either way."
                    : "No workout is recorded either way: the \(loggedCount) \(loggedCount == 1 ? "set" : "sets") you've logged won't be saved.")
            }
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
                    if model.tendingConfigured { TendingRow() }
                    let items = BlockRowItem.items(workout: session.workout, ids: session.blockIDs, setIDs: session.setIDs)
                    part(.before, items)
                    ForEach(items.filter { $0.block.phase == nil }) { card($0) }
                    Button { showPicker = true } label: { Label("Add Exercise", systemImage: "plus") }
                        .buttonStyle(.secondary)
                        .padding(.top, Space.xs)
                    part(.after, BlockRowItem.items(workout: session.workout, ids: session.blockIDs, setIDs: session.setIDs))
                    AlsoTodayView(excluding: Set(startGuides.map(\.id))).padding(.top, Space.l)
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

    /// The day's mobility, offered at the start of the workout. A guide that a routine's own steps name is never among
    /// the day's entries (`listedGuides`), so it shows once, in those steps.
    private var startGuides: [Guide] { model.startGuides() }

    /// "Before you work out" or "After you work out": the routine's steps, then the exercises that sit there.
    @ViewBuilder private func part(_ phase: BlockPhase, _ items: [BlockRowItem]) -> some View {
        let inPart = items.filter { $0.block.phase == phase }
        let prep = routine?.prep(phase)
        let guides = phase == .before ? startGuides : []
        if prep != nil || !inPart.isEmpty || !guides.isEmpty {
            PrepSectionView(phase: phase, prep: prep, embedsGuides: phase == .before && routine.map(model.kind(of:)) == .strength, guides: guides)
                .padding(.top, phase == .after ? Space.l : 0)
            ForEach(inPart) { card($0) }
        }
    }

    @ViewBuilder private func card(_ row: BlockRowItem) -> some View {
        let block = row.block
        let exercise = model.exercise(for: block.exerciseID)
        let target = session.blockIndex(row.id).flatMap { session.target(exercise: $0) }
        let tracking = exercise?.tracking ?? .weightReps
        let previous = session.previous[block.exerciseID] ?? []
        let rules = Guidance.make(block: block, previous: previous, target: target, tracking: tracking, unit: model.unit,
                                  offDay: session.workout.isOffDay, targetsOn: model.targetsOn)
        // A step up he asked for shows as today's numbers, with what the rules said kept beside it.
        let guidance = session.steppedUp.contains(row.id)
            ? rules?.steppingUp(to: block.sets.filter { $0.type != .warmup && !$0.isRamp }.compactMap(\.target), previous: previous, tracking: tracking, unit: model.unit)
            : rules
        let canStepUp = session.blockIndex(row.id).map { session.canStepUp(exercise: $0) } ?? false
        ExerciseCard(session: session, blockID: row.id, block: block,
                     setIDs: row.setIDs, previous: session.previous[block.exerciseID] ?? [],
                     alternatives: (block.alternatives ?? []).compactMap { id in model.exercise(for: id).map { Alternative(id: id, name: $0.name) } },
                     guidance: guidance, canStepUp: canStepUp,
                     stopwatch: session.stopwatch?.blockID == row.id ? session.stopwatch : nil,
                     // The card states the equipment under the name, so a bracket that only repeats it is left off.
                     name: ExerciseNaming.short(model.name(for: block.exerciseID), equipment: exercise?.equipment,
                                                among: session.workout.exercises.map { b in (model.name(for: b.exerciseID), model.exercise(for: b.exerciseID)?.equipment) }),
                     isMainLift: model.isMainLift(block.exerciseID),
                     caption: [exercise?.primaryMuscle.map(Muscles.title), exercise?.equipment.map(Muscles.title)].compactMap { $0 }.joined(separator: " · "),
                     equipmentSymbol: exercise?.primaryMuscle == nil ? nil : ExerciseNaming.symbol(for: exercise?.equipment),
                     tracking: exercise?.tracking ?? .weightReps, unit: model.unit, defaultRest: model.defaultRestSeconds,
                     onSwap: { swapIndex = session.blockIndex(row.id) },
                     onReorder: session.blockIDs.count > 1 ? { reordering = true } : nil)
            .equatable()
            .enters(from: .bottom)
    }

    /// Nothing logged yet (a misclick) leaves straight away; otherwise it asks first.
    private func leave() {
        if session.routineInDraggedOrder() != nil { confirmKeepOrder = true } else if session.hasLoggedSets { confirmLeave = true } else { model.discardWorkout() }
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
            case .warmup: label = "W"   // a ramp set is a warm-up, and reads as one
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
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                // The workout's clock is the one big number on the screen.
                Text(Units.clock(seconds: elapsed)).textRole(.figureMedium).foregroundStyle(ThemeColor.text).contentTransition(.numericText())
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
    /// A step up in weight can be asked for by hand (a weighted exercise done before, with a set still open).
    var canStepUp = false
    /// This exercise's stopwatch, running or paused; nil when it has none going.
    let stopwatch: ExerciseStopwatch?
    let name: String
    /// A main lift stands out: its name a size up under a quiet label.
    var isMainLift = false
    let caption: String
    /// A symbol for the equipment, drawn before its word in the caption; nil where none reads well.
    var equipmentSymbol: String?
    let tracking: TrackingType
    let unit: WeightUnit
    let defaultRest: Int
    let onSwap: () -> Void
    /// Switches the screen to the one-line-per-exercise list for dragging; nil when there is nothing to reorder.
    let onReorder: (() -> Void)?
    // Not private, so tests can build a card (the memberwise init).
    @State var customRest = false
    @State var showProgress = false
    @State private var showWhy = false

    /// Everything the card shows; the session and the closure are how it acts, not what it displays.
    static func == (a: ExerciseCard, b: ExerciseCard) -> Bool {
        a.blockID == b.blockID && (a.onReorder == nil) == (b.onReorder == nil) && a.block == b.block && a.setIDs == b.setIDs && a.previous == b.previous
            && a.alternatives == b.alternatives && a.guidance == b.guidance && a.canStepUp == b.canStepUp && a.stopwatch == b.stopwatch && a.name == b.name && a.isMainLift == b.isMainLift && a.equipmentSymbol == b.equipmentSymbol && a.caption == b.caption && a.tracking == b.tracking && a.unit == b.unit && a.defaultRest == b.defaultRest
    }

    private func stepUp(_ isOn: Bool) {
        guard let i = session.blockIndex(blockID) else { return }
        withAnimation { session.setStepUp(exercise: i, isOn) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .center, spacing: Space.xs) {
                ExerciseTitle(name: name, isMainLift: isMainLift)
                    .longPressDims { onReorder?() }
                GoalTags(ids: block.goals)
                Spacer(minLength: 4)
                restChip
                // How the exercise has gone, one tap away. It also says why today's numbers.
                Button { showProgress = true } label: {
                    // Narrower than it is tall, like the menu beside it, so the exercise's name keeps its line.
                    Image(systemName: "chart.line.uptrend.xyaxis").textRole(.secondary).foregroundStyle(ThemeColor.dim)
                        .frame(width: 32, height: Target.minimum).contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("Progress")
                .accessibilityHint(guidance?.note ?? "Shows how this exercise has gone over time")
                .help(guidance?.note ?? "Progress")
                Menu {
                    Button("Progress", systemImage: "chart.line.uptrend.xyaxis") { showProgress = true }
                    // Why today's numbers are what they are, or why there are none.
                    // One tap asks for more weight today whatever the rules said; the same place takes it back.
                    if guidance?.isChosen == true {
                        Button("Back to Suggested", systemImage: "arrow.uturn.backward") { stepUp(false) }
                    } else if canStepUp, guidance?.stepsUp != true {
                        Button("Step Up Today", systemImage: "arrow.up.circle") { stepUp(true) }
                    }
                    if guidance != nil { Button(guidance?.suggested == nil ? "Why No Target" : "Why This Target", systemImage: "questionmark.circle") { showWhy = true } }
                    if Overload.applies(to: tracking) {
                        // The range the targets climb in, changeable here as in the routine; it is kept for next time.
                        Picker(selection: Binding(get: { block.repRange }, set: { range in if let i = session.blockIndex(blockID) { session.setRepRange(exercise: i, range) } })) {
                            ForEach(RepRangeOptions.choices(including: block.repRange), id: \.self) { Text(RepRangeOptions.label(for: $0)).tag($0) }
                        } label: {
                            Label("Rep Range", systemImage: "arrow.up.right")
                            Text(RepRangeOptions.label(for: block.repRange))
                        }
                        .pickerStyle(.menu)
                    }
                    Button("Swap Exercise", systemImage: "arrow.left.arrow.right", action: onSwap)
                    if let onReorder { Button("Reorder Exercises", systemImage: "arrow.up.arrow.down", action: onReorder) }
                    Button("Remove Exercise", systemImage: "trash", role: .destructive) { if let i = session.blockIndex(blockID) { session.removeExercise(at: i) } }
                } label: {
                    Image(systemName: "ellipsis").font(.title3).foregroundStyle(ThemeColor.dim).frame(width: 36, height: Target.minimum)
                }
                .accessibilityLabel("Exercise options")
            }
            // On its own line under the header, so the equipment is never cut short by the chips beside the name.
            if !caption.isEmpty {
                captionLine.textRole(.caption).foregroundStyle(ThemeColor.dim).lineLimit(2).accessibilityLabel(caption)
                    .padding(.top, -Space.s)
            }
            if !alternatives.isEmpty, !block.sets.contains(where: \.completed) { alternativesRow }
            // The whole note shows, on as many lines as it needs: it holds the cues read between sets.
            TextField("", text: Binding(get: { block.notes ?? "" }, set: { text in if let i = session.blockIndex(blockID) { session.setNotes(exercise: i, text) } }),
                      prompt: Text("Notes").foregroundStyle(ThemeColor.dim), axis: .vertical)
                .lineLimit(1...20)
                .textRole(.secondary)
                // A written note carries a rule down its side, so it reads as the exercise's cue and not as a field.
                .padding(.leading, (block.notes ?? "").isEmpty ? 0 : Space.s)
                .overlay(alignment: .leading) {
                    if !(block.notes ?? "").isEmpty { Rectangle().fill(ThemeColor.accent.opacity(0.6)).frame(width: 2).accessibilityHidden(true) }
                }
                .padding(.bottom, Space.s)
            // Column names sit over the leading edge of their inputs, as the inputs' numbers do.
            HStack(spacing: Space.s) {
                Text("SET").frame(width: 32)
                Text("LAST").frame(width: SetRow.lastWidth, alignment: .leading)
                ForEach(tracking.columns, id: \.self) { Text($0.title(unit: unit, tracking: tracking)).frame(maxWidth: .infinity, alignment: .leading) }
                Color.clear.frame(width: Target.minimum, height: 0)
            }
            .textRole(.label)
            .lineLimit(1)
            .minimumScaleFactor(0.5)     // at the largest text sizes a heading shrinks, it never wraps
            .foregroundStyle(ThemeColor.dim)
            .accessibilityHidden(true)   // each input says its own column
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
        .sheet(isPresented: $showWhy) {
            if let guidance {
                TargetWhyView(name: name, guidance: guidance, range: block.repRange,
                              onStepUp: guidance.isChosen || (canStepUp && !guidance.stepsUp) ? { stepUp(!guidance.isChosen) } : nil) { showWhy = false }
                    .sharedTheme(.forge)
                    #if os(iOS)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    #endif
            }
        }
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
    /// "Lats · Barbell", with the equipment's symbol before its word where one reads well.
    private var captionLine: Text {
        guard let equipmentSymbol, let cut = caption.range(of: " · ", options: .backwards) else { return Text(caption) }
        return Text("\(caption[..<cut.upperBound])\(Image(systemName: equipmentSymbol)) \(caption[cut.upperBound...])")
    }

    private var alternativesRow: some View {
        // One inset bar (design/juice/exercise-card): "Swap" names what a tap does, then each exercise that can be
        // done instead; a tap switches to it.
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.xs) {
                Label("Swap", systemImage: "arrow.left.arrow.right").textRole(.caption).fontWeight(.semibold).foregroundStyle(ThemeColor.accent)
                    .padding(.horizontal, Space.xs)
                    .accessibilityHidden(true)
                ForEach(alternatives) { choice in
                    Button { if let i = session.blockIndex(blockID) { session.chooseAlternative(exercise: i, choice.id) } } label: {
                        Text(choice.name).textRole(.footnote).fontWeight(.medium).foregroundStyle(ThemeColor.text).lineLimit(1)
                            .padding(.horizontal, Space.s)
                            .frame(minHeight: Target.minimum - Space.s)
                            .background(RoundedRectangle(cornerRadius: Radius.small, style: .continuous).fill(ThemeColor.raised))
                            .overlay(RoundedRectangle(cornerRadius: Radius.small, style: .continuous).strokeBorder(ThemeColor.line, lineWidth: 1))
                            .frame(minHeight: Target.minimum).contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Do \(choice.name) instead")
                }
            }
            .padding(.horizontal, Space.xs)
        }
        .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(ThemeColor.field))
        .padding(.bottom, Space.xs)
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

struct SetRow: View, Equatable {
    let session: WorkoutSession
    let blockID: UUID
    let setID: UUID
    let entry: SetEntry
    let previous: SetEntry?
    let label: String
    let tracking: TrackingType
    let unit: WeightUnit

    static func == (a: SetRow, b: SetRow) -> Bool {
        a.blockID == b.blockID && a.setID == b.setID && a.entry == b.entry && a.previous == b.previous && a.label == b.label
            && a.tracking == b.tracking && a.unit == b.unit
    }

    /// The last-time column: room for "135 × 5", shrinking a longer one to fit.
    static let lastWidth: CGFloat = 68

    private func edit(_ change: (WorkoutSession, Int, Int) -> Void) {
        guard let b = session.blockIndex(blockID), let j = session.setIndex(block: blockID, set: setID) else { return }
        change(session, b, j)
    }

    var body: some View {
        HStack(spacing: Space.s) {
            Menu {
                // The menu's heading says what the letter stands for; the kinds below it are spelled out.
                Section(entry.type.title) {
                    ForEach([SetType.normal, .warmup, .failure, .drop], id: \.self) { type in
                        Button { edit { s, b, j in s.update(exercise: b, set: j) { $0.type = type; if type != .warmup { $0.rampPercent = nil } } } } label: {
                            if type == entry.type { Label(type.choice, systemImage: "checkmark") } else { Text(type.choice) }
                        }
                    }
                }
                Button("Delete Set", systemImage: "trash", role: .destructive) { edit { s, b, j in s.removeSet(exercise: b, set: j) } }
            } label: {
                Text(label).font(.headline.monospacedDigit())
                    .foregroundStyle(entry.type == .normal ? ThemeColor.text : ThemeColor.accent)
                    .frame(width: 32, height: Target.minimum)
            }
            .accessibilityLabel(entry.type == .normal ? "Set \(label)" : entry.type.title)
            .accessibilityHint("Changes the kind of set, or deletes it")
            .help(entry.type.title)
            // How the set went last time, in its own column. A warm-up worked out from the working weight says its share instead.
            Group {
                if let share = entry.rampPercent {
                    Chip("\(Int((share * 100).rounded()))%").accessibilityLabel("\(Int((share * 100).rounded())) percent of the working weight")
                        .help("\(Int((share * 100).rounded()))% of the first working set's weight")
                } else {
                    HStack(spacing: Space.xxs) {
                        // A quiet mark for a target met; a miss shows nothing different.
                        if let target = entry.target, Overload.hit(target, entry) {
                            Image(systemName: "checkmark.seal.fill").imageScale(.small).foregroundStyle(ThemeColor.done).accessibilityLabel("Target met")
                        }
                        Text(previous.map { SetFormat.describe($0, tracking: tracking, unit: unit) } ?? "–")
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .accessibilityLabel(previous.map { "Last time \(SetFormat.describe($0, tracking: tracking, unit: unit))" } ?? "No last time")
                    }
                    .textRole(.figureFootnote).foregroundStyle(ThemeColor.dim)
                }
            }
            .frame(width: Self.lastWidth, alignment: .leading)
            ForEach(tracking.columns, id: \.self) { column in
                // The number to aim for is the input's ghost number; the increase on last time sits in its corner.
                let hint = SetFieldHint.make(column: column, entry: entry, previous: previous, unit: unit)
                ValueField(placeholder: hint.placeholder, initial: column.text(of: entry, unit: unit), alignment: .leading,
                           mark: hint.mark(column: column, entry: entry, previous: previous, unit: unit)) { text in
                    edit { s, b, j in s.update(exercise: b, set: j) { column.apply(text, to: &$0, unit: unit) } }
                }
                .accessibilityLabel(hint.spoken)
                .frame(maxWidth: .infinity)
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
