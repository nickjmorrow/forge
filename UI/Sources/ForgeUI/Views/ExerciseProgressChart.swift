import Charts
import ForgeCore
import SharedUI
import SwiftUI

/// One line of how an exercise has gone, session by session, with a choice of measure where there is more than one.
/// Touching the chart reads out the session under the finger; the history list under it holds every number.
struct ExerciseProgressChart: View {
    let sessions: [ExerciseSession]
    let tracking: TrackingType
    let unit: WeightUnit
    @State private var metric: ExerciseProgress.Metric?
    @State private var selectedDate: Date?

    private var metrics: [ExerciseProgress.Metric] { ExerciseProgress.Metric.available(for: tracking) }
    private var shown: ExerciseProgress.Metric { metric ?? metrics[0] }

    var body: some View {
        let points = ExerciseProgress.points(sessions, metric: shown)
        VStack(alignment: .leading, spacing: Space.s) {
            if metrics.count > 1 {
                Picker("Measure", selection: Binding(get: { shown }, set: { metric = $0; selectedDate = nil })) {
                    ForEach(metrics) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            if points.count > 1 {
                let selected = selectedDate.flatMap { date in points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) } }
                // The newest value, or the one being touched, as words above the line.
                let read = selected ?? points[points.count - 1]
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                    Text(text(read.value)).textRole(.headline).foregroundStyle(ThemeColor.text).monospacedDigit()
                    Text(read.date.formatted(date: .abbreviated, time: .omitted)).textRole(.caption).foregroundStyle(ThemeColor.dim)
                }
                .accessibilityElement(children: .combine)
                Chart {
                    ForEach(points) {
                        LineMark(x: .value("Date", $0.date), y: .value(shown.title, display($0.value)))
                            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                            .foregroundStyle(ThemeColor.accent)
                        PointMark(x: .value("Date", $0.date), y: .value(shown.title, display($0.value)))
                            .symbolSize(points.count > 30 ? 16 : 40)
                            .foregroundStyle(ThemeColor.accent)
                    }
                    if let selected {
                        RuleMark(x: .value("Date", selected.date)).lineStyle(StrokeStyle(lineWidth: 1)).foregroundStyle(ThemeColor.line)
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXSelection(value: $selectedDate)
                .frame(height: 180)
                .accessibilityLabel("\(shown.title) over \(points.count) sessions")
                .accessibilityValue("From \(text(points[0].value)) to \(text(points[points.count - 1].value))")
            } else {
                Text("A line appears after two sessions.").textRole(.footnote).foregroundStyle(ThemeColor.dim)
            }
        }
    }

    /// The value in the unit it is drawn in: weights in the display unit, a hold in seconds, a distance in km or miles.
    private func display(_ value: Double) -> Double {
        switch shown {
        case .estimatedMax, .topWeight: unit == .lb ? Units.pounds(fromKg: value) : value
        case .distance: value / (unit == .lb ? 1609.344 : 1000)
        case .reps, .longest: value
        }
    }

    private func text(_ value: Double) -> String {
        switch shown {
        case .estimatedMax, .topWeight: "\(Units.format(kg: value, unit: unit)) \(unit.rawValue)"
        case .reps: "\(Int(value)) reps"
        case .longest: Units.clock(seconds: Int(value))
        case .distance: Units.distanceText(meters: value, unit: unit)
        }
    }
}
