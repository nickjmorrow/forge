import ForgeCore
import SharedUI
import SwiftUI

/// Bodyweight: a short list of exercises to do through the day, with no session to start. Each set is logged on its own and
/// joins today's log; tomorrow starts empty, and every set stays in History. Each exercise shows today's sets and its best
/// single set (most reps, or longest hold).
struct DailySetsView: View {
    @Environment(AppModel.self) private var model
    let routineID: String
    /// What is typed for each exercise's next set.
    @State private var typed: [String: String] = [:]
    @State private var openGuide: GuideTarget?

    private struct GuideTarget: Identifiable { let id: String }

    var body: some View {
        if let routine = model.routines.first(where: { $0.id == routineID }) {
            List {
                let guideSteps = [routine.before, routine.after].compactMap(\.self).flatMap(\.steps).filter { $0.guideID != nil }
                if !guideSteps.isEmpty {
                    Section {
                        ForEach(Array(guideSteps.enumerated()), id: \.offset) { _, step in
                            Button { openGuide = step.guideID.map(GuideTarget.init) } label: {
                                Label(step.text, systemImage: "book").foregroundStyle(ThemeColor.accent)
                            }
                            .buttonStyle(.pressable)
                        }
                    }
                    .listRowBackground(ThemeColor.card.view)
                }
                let today = model.bodyweightToday(routine)
                let bests = model.bestSets(routine)
                ForEach(Array(routine.exercises.enumerated()), id: \.offset) { _, block in
                    exerciseSection(block.exerciseID, wanted: block.dailySets, today: today, best: bests[block.exerciseID])
                }
                Section {} footer: {
                    Text("Starts fresh each day. Every set stays in History.").textRole(.footnote).foregroundStyle(ThemeColor.dim)
                }
            }
            .listSurface()
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle(routine.title)
            .inlineTitle()
            .sheet(item: $openGuide) { target in
                NavigationStack {
                    GuideView(id: target.id, allowsEditing: false)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close") { openGuide = nil } } }
                }
                .sharedTheme(.forge)
            }
        } else {
            EmptyState("This list was deleted", systemImage: "figure.cross.training")
        }
    }

    private func isTimed(_ exerciseID: String) -> Bool {
        let tracking = model.exercise(for: exerciseID)?.tracking
        return tracking == .duration || tracking == .weightDuration
    }

    private func label(_ set: SetEntry, timed: Bool) -> String {
        timed ? "\(set.durationSeconds ?? 0) s" : "\(set.reps ?? 0)"
    }

    @ViewBuilder private func exerciseSection(_ exerciseID: String, wanted: Int, today: Workout?, best: SetEntry?) -> some View {
        let timed = isTimed(exerciseID)
        let sets = today?.exercises.first { $0.exerciseID == exerciseID }?.sets ?? []
        Section {
            HStack(spacing: Space.s) {
                Text("Today").textRole(.secondary).foregroundStyle(ThemeColor.dim)
                if sets.isEmpty {
                    Spacer()
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Space.xs) {
                            ForEach(Array(sets.enumerated()), id: \.offset) { i, set in
                                Chip(label(set, timed: timed))
                                    .contextMenu {
                                        if let today {
                                            Button("Remove Set", systemImage: "trash", role: .destructive) {
                                                Task { await model.removeBodyweightSet(workoutID: today.id, exerciseID: exerciseID, at: i) }
                                            }
                                        }
                                    }
                                    .accessibilityLabel("Set \(i + 1): \(timed ? "\(set.durationSeconds ?? 0) seconds" : "\(set.reps ?? 0) reps")")
                            }
                        }
                    }
                }
                if let best {
                    Label(label(best, timed: timed), systemImage: "trophy.fill")
                        .textRole(.secondary).monospacedDigit()
                        .foregroundStyle(ThemeColor.record)
                        .accessibilityLabel("Best \(timed ? "\(best.durationSeconds ?? 0) seconds" : "\(best.reps ?? 0) reps")")
                }
            }
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
            HStack(spacing: Space.s) {
                TextField(timed ? "Seconds" : "Reps", text: Binding(get: { typed[exerciseID] ?? "" }, set: { typed[exerciseID] = $0 }))
                    .numericKeyboard()
                    .monospacedDigit()
                    .fieldSurface()
                    .onSubmit { log(exerciseID, timed: timed) }
                Button("Log Set") { log(exerciseID, timed: timed) }
                    .buttonStyle(.primary(compact: true))
                    .disabled(value(exerciseID) == nil)
            }
        } header: {
            // The day asks for a few sets of each (three unless the list plans more); the count fills as they are logged.
            HStack {
                Text(model.name(for: exerciseID))
                Spacer()
                Label("\(min(sets.count, wanted)) of \(wanted)", systemImage: sets.count >= wanted ? "checkmark.circle.fill" : "circle")
                    .textCase(nil).monospacedDigit()
                    .foregroundStyle(sets.count >= wanted ? ThemeColor.done : ThemeColor.dim)
                    .accessibilityLabel("\(sets.count) of \(wanted) sets today")
            }
        }
        .listRowBackground(ThemeColor.card.view)
    }

    private func value(_ exerciseID: String) -> Int? {
        Int((typed[exerciseID] ?? "").trimmingCharacters(in: .whitespaces)).flatMap { $0 > 0 ? $0 : nil }
    }

    private func log(_ exerciseID: String, timed: Bool) {
        guard let routine = model.routines.first(where: { $0.id == routineID }), let n = value(exerciseID) else { return }
        typed[exerciseID] = nil
        Task { await model.logBodyweightSet(routine: routine, exerciseID: exerciseID, set: timed ? SetEntry(durationSeconds: n) : SetEntry(reps: n)) }
    }
}

/// A bodyweight list as a row: its icon and its name, with nothing under it.
struct DailySetsRow: View {
    let routine: Routine

    var body: some View {
        HStack(spacing: Space.m) {
            IconTile(systemImage: routine.shownIcon).accessibilityHidden(true)
            Text(routine.title).textRole(.headline).foregroundStyle(ThemeColor.text)
            Spacer(minLength: Space.s)
        }
    }
}
