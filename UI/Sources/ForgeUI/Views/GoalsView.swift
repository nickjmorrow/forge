import ForgeCore
import SharedUI
import SwiftUI

/// Where a goal shows up: one routine (a workout, a cardio session, a bodyweight list or a step list) and the moves in
/// it tagged with the goal.
public struct GoalUse: Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var icon: String
    public var moves: [String]
}

extension AppModel {
    /// Every routine with a move tagged with this goal, in the Library's order: workouts first, then step lists.
    public func uses(of goal: Goal) -> [GoalUse] {
        let inRoutines = routines.compactMap { routine -> GoalUse? in
            let moves = routine.exercises.filter { $0.goals?.contains(goal.id) == true }.map { name(for: $0.exerciseID) }
            return moves.isEmpty ? nil : GoalUse(id: routine.id, title: entryName(routine), icon: routine.shownIcon, moves: moves)
        }
        let inGuides = guides.compactMap { guide -> GoalUse? in
            let moves = guide.sections.flatMap(\.steps).filter { $0.goals?.contains(goal.id) == true }.map(\.name)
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

/// One goal: its note, then every routine that serves it with the tagged moves under each.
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
                                ForEach(Array(use.moves.enumerated()), id: \.offset) { _, move in
                                    Text(move).textRole(.secondary).foregroundStyle(ThemeColor.text)
                                        .frame(maxWidth: .infinity, alignment: .leading)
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
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", action: onClose) } }
        }
    }
}
