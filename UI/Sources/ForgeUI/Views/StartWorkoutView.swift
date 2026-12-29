import ForgeCore
import SharedUI
import SwiftUI

/// Home of the Workout tab when nothing is in progress. Today comes first: the day's items in the order a day runs
/// (mobility, strength, bodyweight, cardio, flexibility). Below, the Library: Strength workouts to start, Cardio sessions to start
/// indoors or outdoors, every Routine (the bodyweight list logged through the day first), then the last weeks at a glance.
public struct StartWorkoutView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: EditTarget?
    @State private var deleting: Routine?
    #if os(iOS)
    /// Owned here (and handed to the list) so this view can see when Edit is on.
    @State private var editMode: EditMode = .inactive
    private var isReordering: Bool { editMode.isEditing }
    #else
    private let isReordering = false
    #endif

    public init() {}

    private struct EditTarget: Identifiable {
        let routine: Routine?
        var kind: RoutineKind = .strength
        var id: String { routine?.id ?? "new-\(kind.rawValue)" }
    }

    public var body: some View {
        NavigationStack {
            List {
                if model.exercises.isEmpty && model.routines.isEmpty && model.workouts.isEmpty {
                    Section {
                        VStack(alignment: .leading, spacing: Space.m) {
                            Label("Welcome to Forge", systemImage: "flame.fill").textRole(.headline).foregroundStyle(ThemeColor.accent)
                            Text("Bring your history over from Hevy (Settings → Hevy), or start with a set of common exercises and build your Library from them.")
                                .textRole(.secondary).foregroundStyle(ThemeColor.dim)
                            Button("Add starter exercises") { Task { await model.addStarterLibrary() } }.buttonStyle(.secondary(fills: false))
                        }
                        .padding(.vertical, Space.xs)
                    }.listRowBackground(ThemeColor.card.view)
                }
                // Today: what the day's plan offers, marked done in place once done. Nothing is said about other days.
                // While reordering, Today steps aside and every list shows whole, so a drag saves the full order.
                let today = model.today()
                if !isReordering, !today.items.isEmpty {
                    Section {
                        if today.allDone { TodayDoneBanner(count: today.items.count) }
                        ForEach(today.items) { item in
                            switch item.source {
                            case let .guide(guide):
                                HStack(spacing: Space.s) {
                                    NavigationLink(value: GuideRoute(id: guide.id, editable: true)) { GuideRow(guide: guide) }
                                    GuideDoneButton(guide: guide)
                                }
                            case let .routine(r):
                                if item.kind == .bodyweight { bodyweightRow(r, item) } else { todayRow(r, label: item.label, done: item.isDone) }
                            }
                        }
                    } header: {
                        // A workout done today that is in none of these rows (an empty one) still shows something is done.
                        HStack {
                            Text("Today")
                            Spacer()
                            if today.otherWorkoutDone { Label("Done today", systemImage: "checkmark").textCase(nil) }
                        }
                    }.listRowBackground(ThemeColor.card.view)
                }
                // What the training is for, and how much of the Library serves each goal.
                if !isReordering { GoalsHomeSection() }
                let inToday = isReordering ? [] : Set(today.routines.map(\.id))
                let strength = model.routines(.strength).filter { !inToday.contains($0.id) }
                // The Library: everything kept to do again, by kind. Its name stands over the three lists.
                Section {} header: {
                    Text("Library").textRole(.titleSmall).foregroundStyle(ThemeColor.text).textCase(nil)
                        .accessibilityAddTraits(.isHeader)
                }
                Section("Strength") {
                    ForEach(strength) { r in routineRow(r) { model.startWorkout(routine: r) } }
                        .onMove { source, destination in Task { await model.moveRoutines(in: strength.map(\.id), from: source, to: destination) } }
                    Button { editing = EditTarget(routine: nil) } label: { Label("New Workout", systemImage: "plus") }
                }.listRowBackground(ThemeColor.card.view)
                // An indoor and an outdoor version of one thing are one entry; while reordering each shows, to be dragged.
                // A Today row that is still a choice of several hides none of them: each stays here to open or edit.
                let inTodayCardio = Set(today.routines.filter { !model.isCardioChoice($0, doneIDs: today.doneIDs) }.flatMap { model.cardioGroup($0).map(\.id) })
                let allCardio = model.routines(.cardio).filter { isReordering || !inTodayCardio.contains($0.id) }
                let cardio = isReordering ? allCardio : model.oneEntryPerCardio(allCardio)
                Section("Cardio") {
                    // A tap starts the session at once: no name to type, indoors or outdoors as the entry says.
                    ForEach(cardio) { r in routineRow(r) { model.startCardio(r) } }
                        .onMove { source, destination in Task { await model.moveRoutines(in: cardio.map(\.id), from: source, to: destination) } }
                    Button { editing = EditTarget(routine: nil, kind: .cardio) } label: { Label("New Session", systemImage: "plus") }
                }.listRowBackground(ThemeColor.card.view)
                // Every routine to check off or log through the day, Today's included, below the sessions to start.
                GuidesHomeSection(onReorder: reorder)
                if !model.workouts.isEmpty {
                    Section {
                        WeeklyActivityView()
                            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                    }.listRowBackground(Color.clear)
                }
            }
            .listSurface()
            #if os(iOS)
            .environment(\.editMode, $editMode)
            #endif
            .guideDestinations()
            .navigationTitle("Workout")
            .toolbar {
                #if os(iOS)
                ToolbarItem(placement: .primaryAction) {
                    // No Edit button: the lists are dragged after Reorder in a row's menu, and Done ends it.
                    if isReordering { Button("Done") { withAnimation { editMode = .inactive } }.bold() }
                }
                #endif
            }
            .sheet(item: $editing) { RoutineEditorView(routine: $0.routine, kind: $0.kind) }
            .confirmationDialog("Delete \(deleting?.title ?? "workout")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) { if let r = deleting { Task { await model.deleteRoutine(id: r.id) } } }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Past sessions from it are kept.") }
        }
    }

    /// Turns on the lists' drag handles, as Edit does; Done in the top bar confirms. Nil on the Mac, which drags at any time.
    private var reorder: (() -> Void)? {
        #if os(iOS)
        isReordering ? nil : { withAnimation { editMode = .active } }
        #else
        nil
        #endif
    }

    private func start(_ r: Routine) {
        if model.kind(of: r) == .cardio { model.startCardio(r) } else { model.startWorkout(routine: r) }
    }

    /// A Today row reads like the routines to check off under it: the name, then a circle that fills once the session is
    /// logged today. Tapping the row starts the session. A strength circle is no shortcut to logging; a cardio circle is
    /// its own button, since cardio can simply be ticked done (and unticked) without a session.
    private func todayRow(_ r: Routine, label: String, done: Bool) -> some View {
        // A session finished today is its own entry in History: its circle is not a tick to take back.
        let ticks = model.kind(of: r) == .cardio && (!done || model.cardioGroup(r).contains { model.isGuideDone($0.id) })
        let isChoice = !done && model.isCardioChoice(r, doneIDs: model.today().doneIDs)
        return HStack(spacing: Space.m) {
            Button { start(r) } label: {
                HStack(spacing: Space.m) {
                    IconTile(systemImage: isChoice ? "figure.run" : r.shownIcon).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(label).textRole(.headline).foregroundStyle(ThemeColor.text)
                        // Which cardio is chosen on opening it; the row names what there is to choose from.
                        if isChoice { Text(model.cardioChoices(r).map(model.cardioTitle).joined(separator: " · ")).textRole(.caption).foregroundStyle(ThemeColor.dim) }
                    }
                    Spacer(minLength: 0)
                    if !ticks { CheckCircle(isDone: done).frame(minWidth: Target.minimum, minHeight: Target.minimum) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(done ? "\(label), done today" : label)
            .accessibilityHint("Starts this session")
            if ticks { CardioDoneCircle(routine: r, name: label, done: done) }
        }
        .contextMenu {
            cardioDoneButton(r)
            Button("Edit", systemImage: "pencil") { editing = EditTarget(routine: r) }
            Button("Duplicate", systemImage: "plus.square.on.square") { Task { await model.duplicateRoutine(id: r.id) } }
        }
    }

    /// A bodyweight list due today: the row opens the list to log sets; its circle fills once every exercise has one.
    /// The circle sits last, after the arrow, so every circle in Today is in one column.
    private func bodyweightRow(_ r: Routine, _ item: AppModel.TodayItem) -> some View {
        HStack(spacing: Space.s) {
            NavigationLink(value: DailySetsRoute(id: r.id)) {
                HStack(spacing: Space.m) {
                    IconTile(systemImage: r.shownIcon).accessibilityHidden(true)
                    Text(item.label).textRole(.headline).foregroundStyle(ThemeColor.text)
                    Spacer(minLength: 0)
                }
            }
            .accessibilityLabel(item.isDone ? "\(item.label), done today" : item.label)
            .accessibilityHint("Opens the list to log sets")
            CheckCircle(isDone: item.isDone).frame(minWidth: Target.minimum, minHeight: Target.minimum).accessibilityHidden(true)
        }
    }

    /// For a cardio routine: tick it done today without starting a session, or take that tick away. Not offered once a
    /// session from it was finished today, which is its own entry in History.
    @ViewBuilder private func cardioDoneButton(_ r: Routine) -> some View {
        if model.kind(of: r) == .cardio {
            if model.isGuideDone(r.id) {
                Button("Unmark Done Today", systemImage: "circle") { Task { await model.toggleCardioDone(r) } }
            } else if model.isCardioChoice(r, doneIDs: model.today().doneIDs) {
                // Still a choice of several: the mark names which one was done.
                ForEach(model.cardioChoices(r)) { choice in
                    Button("Mark \(model.cardioTitle(choice)) Done Today", systemImage: "checkmark.circle") { Task { await model.toggleCardioDone(choice) } }
                }
            } else if !model.isCardioDone(r) {
                Button("Mark Done Today", systemImage: "checkmark.circle") { Task { await model.toggleCardioDone(r) } }
            }
        }
    }

    private func routineRow(_ r: Routine, start: @escaping () -> Void) -> some View {
        // Cardio opens on a sheet where indoors or outdoors is chosen; nothing starts until then.
        let isCardio = model.kind(of: r) == .cardio
        return HStack(spacing: Space.m) {
            Button(action: start) {
                HStack(spacing: Space.m) {
                    IconTile(systemImage: r.shownIcon).accessibilityHidden(true)
                    // The name alone: a list of the exercises under it was more to read than help.
                    HStack(spacing: Space.xs) {
                        Text(isCardio ? model.cardioTitle(r) : r.title).textRole(.headline).foregroundStyle(ThemeColor.text)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityHint(isCardio ? "Opens it to log indoors or start outdoors" : "Starts this session")
            // The whole row starts it too; the pill is the visible cue, so VoiceOver hears the row once.
            Button(isCardio ? "Open" : "Start", action: start)
                .buttonStyle(.primary(compact: true, capsule: true))
                .accessibilityHidden(true)
        }
        .contextMenu {
            cardioDoneButton(r)
            if let reorder { Button("Reorder", systemImage: "arrow.up.arrow.down", action: reorder) }
            Button("Edit", systemImage: "pencil") { editing = EditTarget(routine: r) }
            Button("Duplicate", systemImage: "plus.square.on.square") { Task { await model.duplicateRoutine(id: r.id) } }
            Button("Delete", systemImage: "trash", role: .destructive) { deleting = r }
        }
        .swipeActions {
            Button("Delete", role: .destructive) { deleting = r }.tint(ThemeColor.danger)
            Button("Edit") { editing = EditTarget(routine: r) }.tint(ThemeColor.info)
        }
    }
}
