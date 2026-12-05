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
                set: { model.setWorkoutEnd(id: workout.id, to: $0) })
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
                        HStack(spacing: Space.s) {
                            StatTile(value: DisplayFormat.duration(seconds: durationSeconds), label: "Duration")
                            StatTile(value: "\(summary.setCount)", label: summary.setCount == 1 ? "Set" : "Sets")
                            StatTile(value: Format.volume(kg: summary.volumeKg, unit: model.unit), label: "Volume")
                        }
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
                    Section {
                        ForEach(Array(summary.newRecords.enumerated()), id: \.offset) { _, record in
                            Label {
                                VStack(alignment: .leading, spacing: Space.xxs) {
                                    Text(record.exerciseName).textRole(.body).foregroundStyle(ThemeColor.text)
                                    Text(RecordText.detail(record, unit: model.unit)).textRole(.figureFootnote).foregroundStyle(ThemeColor.dim)
                                }
                            } icon: { IconTile(systemImage: "trophy.fill", tint: ThemeColor.record) }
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
                                Text("The weights and reps you used are now its plan. Nothing was removed.")
                                    .textRole(.footnote).foregroundStyle(ThemeColor.dim)
                            }
                        } icon: { IconTile(systemImage: "arrow.triangle.2.circlepath") }
                    }
                    .listRowBackground(ThemeColor.card.view)
                }
            }
            .listSurface()
            .safeAreaInset(edge: .bottom) {
                Button("Done") { model.lastSummary = nil; dismiss() }
                    .buttonStyle(.primary)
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

/// One figure of the summary in a small tile: the value large, what it is under it.
/// Forge-local until shared-ui has a stat tile (requested).
private struct StatTile: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: Space.xxs) {
            Text(value).textRole(.headline).monospacedDigit().foregroundStyle(ThemeColor.text).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).textRole(.caption).foregroundStyle(ThemeColor.dim)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.s)
        .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(ThemeColor.field))
        .accessibilityElement(children: .combine)
    }
}

/// A row's icon on a small tinted square, as the redesign draws record and routine rows.
/// Forge-local until shared-ui has an icon tile (requested).
struct IconTile: View {
    let systemImage: String
    var tint: ThemeColor = .accent

    var body: some View {
        Image(systemName: systemImage)
            .textRole(.callout)
            .foregroundStyle(tint)
            .frame(width: Target.minimum * 0.7, height: Target.minimum * 0.7)
            .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(tint.soft(.chip)))
    }
}
