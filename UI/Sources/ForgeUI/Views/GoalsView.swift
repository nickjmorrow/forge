import ForgeCore
import SharedUI
import SwiftUI

/// Where a goal shows up: one routine (a workout, a cardio session, a bodyweight list or a step list) and the moves in
/// it tagged with the goal.
public struct GoalUse: Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var icon: String
    public var moves: [GoalMove]
}

/// One move tagged with a goal: an exercise of a routine or a step of a step list, with what its detail page shows.
public struct GoalMove: Identifiable, Hashable, Sendable {
    /// The routine or step list, then the move's place in it.
    public var id: String
    public var name: String
    /// Where the goal keeps its line about this move (`Goal.moveNotes`).
    public var key: String
    /// Set for an exercise; nil for a step.
    public var exerciseID: String?
    /// How to do it: the routine's note on the exercise, or the step's cue.
    public var cue: String?
    public var figure: Figure?
    /// How the move serves the goal, when the goal has a line for it.
    public var goalNote: String?

    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

extension AppModel {
    /// Every routine with a move tagged with this goal, in the Library's order: workouts first, then step lists.
    public func uses(of goal: Goal) -> [GoalUse] {
        let inRoutines = routines.compactMap { routine -> GoalUse? in
            let moves = routine.exercises.enumerated().filter { $0.element.goals?.contains(goal.id) == true }.map { index, block in
                let key = Goal.key(exerciseID: block.exerciseID)
                return GoalMove(id: "\(routine.id)/\(index)", name: name(for: block.exerciseID), key: key, exerciseID: block.exerciseID,
                                cue: block.notes, goalNote: goal.moveNotes?[key])
            }
            return moves.isEmpty ? nil : GoalUse(id: routine.id, title: entryName(routine), icon: routine.shownIcon, moves: moves)
        }
        let inGuides = guides.compactMap { guide -> GoalUse? in
            let moves = guide.sections.flatMap(\.steps).enumerated().filter { $0.element.goals?.contains(goal.id) == true }.map { index, step in
                let key = Goal.key(step: step.name)
                return GoalMove(id: "\(guide.id)/\(index)", name: step.name, key: key, cue: step.cue, figure: step.figure,
                                goalNote: goal.moveNotes?[key])
            }
            return moves.isEmpty ? nil : GoalUse(id: guide.id, title: entryName(guide), icon: guide.shownIcon, moves: moves)
        }
        return inRoutines + inGuides
    }

    /// "12 moves in 4 routines"; "Nothing tagged yet" for a goal no move serves.
    public func summary(of uses: [GoalUse]) -> String {
        let moves = uses.reduce(0) { $0 + $1.moves.count }
        guard moves > 0 else { return "Nothing tagged yet" }
        return "\(moves) \(moves == 1 ? "move" : "moves") in \(uses.count) \(uses.count == 1 ? "routine" : "routines")"
    }
}

/// The Workout tab's goals: what the training is for, each with how much of the Library serves it. A row opens the
/// goal's page.
struct GoalsHomeSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if !model.goals.isEmpty {
            Section("Goals") { ForEach(model.goals) { GoalHomeRow(goal: $0) } }
                .listRowBackground(ThemeColor.card.view)
        }
    }
}

private struct GoalHomeRow: View {
    @Environment(AppModel.self) private var model
    let goal: Goal
    @State private var isOpen = false

    var body: some View {
        Button { isOpen = true } label: {
            HStack(spacing: Space.m) {
                IconTile(systemImage: goal.icon).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(goal.name).textRole(.headline).foregroundStyle(ThemeColor.text)
                    Text(model.summary(of: model.uses(of: goal))).textRole(.footnote).foregroundStyle(ThemeColor.dim)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").textRole(.caption).foregroundStyle(ThemeColor.dim).accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityHint("Shows what serves this goal")
        .sheet(isPresented: $isOpen) {
            GoalPage(goal: goal) { isOpen = false }.environment(model).sharedTheme(.forge)
        }
    }
}

/// One goal: its note, then every routine that serves it with the tagged moves under each. A move opens its detail,
/// with the goal's line about it on top.
struct GoalPage: View {
    @Environment(AppModel.self) private var model
    let goal: Goal
    let onClose: () -> Void

    var body: some View {
        let uses = model.uses(of: goal)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    HStack(spacing: Space.m) {
                        IconTile(systemImage: goal.icon).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            if let note = goal.note { Text(note).textRole(.secondary).foregroundStyle(ThemeColor.text) }
                            Text(model.summary(of: uses)).textRole(.footnote).foregroundStyle(ThemeColor.dim)
                        }
                    }
                    if uses.isEmpty {
                        Text("Tag an exercise or a step with this goal in its editor and it shows here.")
                            .textRole(.secondary).foregroundStyle(ThemeColor.dim)
                    }
                    ForEach(uses) { use in
                        VStack(alignment: .leading, spacing: Space.s) {
                            Label(use.title, systemImage: use.icon).textRole(.headline).foregroundStyle(ThemeColor.text)
                                .accessibilityAddTraits(.isHeader)
                            VStack(alignment: .leading, spacing: Space.xs) {
                                ForEach(use.moves) { move in
                                    NavigationLink(value: move) {
                                        HStack(spacing: Space.s) {
                                            Text(move.name).textRole(.secondary).foregroundStyle(ThemeColor.text)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                            Image(systemName: "chevron.right").textRole(.caption).foregroundStyle(ThemeColor.dim)
                                                .accessibilityHidden(true)
                                        }
                                        .frame(minHeight: Target.minimum)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.pressable)
                                    .accessibilityHint("Shows the move and how it serves \(goal.name)")
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .cardSurface()
                    }
                }
                .padding(Space.l)
            }
            .screenSurface()
            .navigationTitle(goal.name)
            .inlineTitle()
            .navigationDestination(for: GoalMove.self) { GoalMoveDetail(goalID: goal.id, move: $0) }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", action: onClose) } }
        }
    }
}

/// A move opened from a goal: the exercise's own page, or a step's drawing and cue, with the goal's line on top.
struct GoalMoveDetail: View {
    let goalID: String
    let move: GoalMove

    var body: some View {
        if let exerciseID = move.exerciseID {
            ExerciseDetailView(exerciseID: exerciseID, goalID: goalID, cue: move.cue)
        } else {
            List {
                GoalLineSection(goalID: goalID, moveKey: move.key)
                MoveHowSection(cue: move.cue, figure: move.figure)
            }
            .listSurface()
            .navigationTitle(move.name)
            .inlineTitle()
        }
    }
}

/// How to do a move: its drawing when it has one, then the cue. Left out when there is neither.
struct MoveHowSection: View {
    let cue: String?
    var figure: Figure?
    var caption: String?

    var body: some View {
        if cue != nil || figure != nil || caption != nil {
            Section(cue == nil && figure == nil ? "About" : "How to Do It") {
                if let figure {
                    FigureView(figure: figure).frame(width: 220, height: 220).frame(maxWidth: .infinity)
                        .accessibilityLabel("A drawing of the move")
                }
                if let cue { Text(cue).textRole(.secondary).foregroundStyle(ThemeColor.text) }
                if let caption { Text(caption).textRole(.footnote).foregroundStyle(ThemeColor.dim) }
            }
            .listRowBackground(ThemeColor.card.view)
        }
    }
}

/// The goal's line about one move, on top of the move's detail: read it, tap it to change it, or add one. With no line
/// yet only the quiet Add row shows, so nothing is made up.
struct GoalLineSection: View {
    @Environment(AppModel.self) private var model
    let goalID: String
    let moveKey: String
    @State private var isEditing = false
    @State private var draft = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        if let goal = model.goals.first(where: { $0.id == goalID }) {
            let line = goal.moveNotes?[moveKey]
            Section {
                if isEditing {
                    TextField("How this serves \(goal.name)", text: $draft, axis: .vertical).lineLimit(1...4).focused($isFocused)
                    HStack {
                        Button("Cancel") { isEditing = false }.buttonStyle(.secondary)
                        Spacer()
                        Button("Save") { save(goal) }.buttonStyle(.primary)
                    }
                } else if let line {
                    Button { begin(line) } label: {
                        Text(line).textRole(.secondary).foregroundStyle(ThemeColor.text).frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityHint("Changes this line")
                } else {
                    Button("Add How It Serves \(goal.name)", systemImage: "plus") { begin("") }
                }
            } header: { Label("For \(goal.name)", systemImage: goal.icon) }
            .listRowBackground(ThemeColor.card.view)
        }
    }

    private func begin(_ text: String) {
        draft = text
        isEditing = true
        isFocused = true
    }

    private func save(_ goal: Goal) {
        let text = draft
        isEditing = false
        Task { await model.saveGoal(GoalInput(id: goal.id, moveNotes: [moveKey: text])) }
    }
}
