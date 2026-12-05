import ForgeCore
import SharedUI
import SwiftUI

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
                set: { model.setWorkoutEnd(id: workout.id, to: $0) })
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: Space.s) {
                        Text("Workout saved").textRole(.display)
                        StatLine(parts: [Format.duration(seconds: durationSeconds),
                                         Format.volume(kg: summary.volumeKg, unit: model.unit),
                                         "\(summary.setCount) \(summary.setCount == 1 ? "set" : "sets")"])
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 12, leading: 4, bottom: 4, trailing: 4))
                }
                if let workout {
                    Section {
                        DatePicker("Ended", selection: endBinding(workout), in: Format.date(workout.startedAt)...Date.now)
                    } footer: {
                        Text("Forgot to finish? Set when you actually stopped.").foregroundStyle(ThemeColor.dim)
                    }
                    .listRowBackground(ThemeColor.card.view)
                }
                if !summary.newRecords.isEmpty {
                    Section("New records") {
                        ForEach(summary.newRecords, id: \.self) { name in
                            Label { Text(name).foregroundStyle(ThemeColor.text) } icon: { Image(systemName: "trophy.fill").foregroundStyle(ThemeColor.record) }
                        }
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
                        } icon: { Image(systemName: "moon.fill").foregroundStyle(ThemeColor.accent) }
                    }
                    .listRowBackground(ThemeColor.card.view)
                }
                if let routine = summary.routineUpdate {
                    Section {
                        Label {
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                Text("\(routine.title) updated").textRole(.body)
                                Text("The weights and reps you used are now its plan. Nothing was removed.")
                                    .textRole(.footnote).foregroundStyle(ThemeColor.dim)
                            }
                        } icon: { Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(ThemeColor.accent) }
                    }
                    .listRowBackground(ThemeColor.card.view)
                }
            }
            .themedList()
            .safeAreaInset(edge: .bottom) {
                Button("Done") { model.lastSummary = nil; dismiss() }
                    .buttonStyle(AccentButtonStyle())
                    .padding(.horizontal, Space.l).padding(.vertical, Space.m)
                    .background(.bar)
            }
            .inlineTitle()
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 420)
        #endif
    }
}
