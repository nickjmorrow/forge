import ForgeCore
import SharedUI
import SwiftUI

/// The line under a new record's exercise: the set, and which best it beat.
enum RecordText {
    static func detail(_ record: NewRecord, unit: WeightUnit) -> String {
        let set = "\(Units.format(kg: record.weightKg, unit: unit)) \(unit.rawValue) × \(record.reps)"
        switch record.kind {
        case .heaviest: return set + " · heaviest yet"
        case .estimatedMax(let kg):
            let estimate = unit == .lb ? Units.pounds(fromKg: kg) : kg        // an estimate: whole units, not false precision
            return set + " · best est. 1-rep max (\(Int(estimate.rounded())) \(unit.rawValue))"
        }
    }
}

struct FinishSummaryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let summary: FinishSummary

    private var workout: Workout? { model.workouts.first { $0.id == summary.workoutID } }

    private var durationSeconds: Int {
        guard let workout, let end = workout.endedAt else { return summary.durationSeconds }
        return Int((end - workout.startedAt) / 1000)
    }

    private func endBinding(_ workout: Workout) -> Binding<Date> {
        Binding(get: { Format.date(workout.endedAt ?? workout.startedAt) },
                set: { end in Task { await model.setWorkoutEnd(id: workout.id, to: end) } })
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: Space.m) {
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Label("Workout saved", systemImage: "checkmark").textRole(.caption).foregroundStyle(ThemeColor.accent)
                            Text(workout?.title ?? "Workout").textRole(.display)
                        }
                        StatTileRow {
                            StatTile(DisplayFormat.duration(seconds: durationSeconds), label: "Duration")
                            StatTile("\(summary.setCount)", label: summary.setCount == 1 ? "Set" : "Sets")
                            StatTile(Format.volume(kg: summary.volumeKg, unit: model.unit), label: "Volume")
                        }
                        // Only ever a count of what went well; nothing is said when no target was met.
                        if summary.targets.hit > 0 {
                            Label("\(summary.targets.hit) of \(summary.targets.total) targets hit", systemImage: "checkmark.seal.fill")
                                .textRole(.callout).foregroundStyle(ThemeColor.done)
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 12, leading: 4, bottom: Space.m, trailing: 4))
                }
                if let workout {
                    Section {
                        DateRow("Ended", date: endBinding(workout), in: Format.date(workout.startedAt)...Date.now, components: [.date, .hourAndMinute])
                    } footer: {
                        Text("Forgot to finish? Set when you actually stopped.").foregroundStyle(ThemeColor.dim)
                    }
                    .listRowBackground(ThemeColor.card.view)
                }
                if model.tendingConfigured, let status = model.tendStatus[summary.workoutID] {
                    Section {
                        TendStatusLine(status: status).textRole(.body)
                    } header: {
                        SectionLabel("Playlist")
                    }
                    .listRowBackground(ThemeColor.card.view)
                }
                if !summary.newRecords.isEmpty {
                    Section {
                        ForEach(Array(summary.newRecords.enumerated()), id: \.offset) { _, record in
                            Label {
                                VStack(alignment: .leading, spacing: Space.xxs) {
                                    Text(record.exerciseName).textRole(.body).foregroundStyle(ThemeColor.text)
                                    Text(RecordText.detail(record, unit: model.unit)).textRole(.figureFootnote).foregroundStyle(ThemeColor.dim)
                                }
                            } icon: { IconTile(systemImage: "trophy.fill", tone: .record) }
                                .accessibilityElement(children: .combine)
                        }
                    } header: {
                        SectionLabel("New records", count: summary.newRecords.count)
                    }
                    .listRowBackground(ThemeColor.card.view)
                }
                if workout?.isOffDay == true {
                    Section {
                        Label {
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                Text("Off day").textRole(.body)
                                Text("Saved to your history. Your routine and next time's numbers are unchanged.")
                                    .textRole(.footnote).foregroundStyle(ThemeColor.dim)
                            }
                        } icon: { IconTile(systemImage: "moon.fill") }
                    }
                    .listRowBackground(ThemeColor.card.view)
                }
                if let routine = summary.routineUpdate {
                    Section {
                        Label {
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                Text("\(routine.title) updated").textRole(.body)
                                Text("What you did today is now its plan. Nothing was removed.")
                                    .textRole(.footnote).foregroundStyle(ThemeColor.dim)
                            }
                        } icon: { IconTile(systemImage: "arrow.triangle.2.circlepath") }
                    }
                    .listRowBackground(ThemeColor.card.view)
                }
                if summary.orderBefore != nil {
                    Section {
                        Label {
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                Text("Exercise order saved").textRole(.body)
                                Text("Next time the exercises come in the order you did them today.")
                                    .textRole(.footnote).foregroundStyle(ThemeColor.dim)
                            }
                        } icon: { IconTile(systemImage: "arrow.up.arrow.down") }
                        Button("Keep the Old Order") { Task { await model.keepOldOrder() } }
                    } footer: {
                        Text("A routine can keep its order for good: edit it and turn on Keep This Order.").foregroundStyle(ThemeColor.dim)
                    }
                    .listRowBackground(ThemeColor.card.view)
                }
            }
            .rowsInList()
            .listSurface()
            .safeAreaInset(edge: .bottom) {
                Button("Done") { model.lastSummary = nil; dismiss() }
                    .buttonStyle(.primary)
                    .padding(.horizontal, Space.l).padding(.vertical, Space.m)
                    .bottomBarSurface()
            }
            .inlineTitle()
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 420)
        #endif
    }
}
