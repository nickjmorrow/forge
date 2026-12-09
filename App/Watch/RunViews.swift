import ForgeCore
import SharedUI
import SwiftUI

/// The cardio entries from the phone, each a big tile to start it.
struct RunListView: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        let routines = model.context.routines
        ScrollView {
            if routines.isEmpty {
                EmptyState("No runs yet", systemImage: "figure.run", message: "Open Forge on your iPhone to send your cardio here.") {}
            }
            VStack(spacing: Space.s) {
                ForEach(routines) { routine in
                    Button { model.start(routine) } label: {
                        HStack(spacing: Space.s) {
                            Image(systemName: routine.place == .indoor ? "figure.run.treadmill" : "figure.run")
                                .textRole(.title).foregroundStyle(ThemeColor.accent)
                            Text(routine.title).textRole(.headline).foregroundStyle(ThemeColor.text).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .padding(Space.m)
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .cardSurface(.rows)
                    }
                    .buttonStyle(.pressable)
                }
            }
        }
        .navigationTitle("Forge")
    }
}

/// A run going on: time, distance, pace and heart rate as four tiles (indoors, time and heart rate), then pause and end.
struct LiveRunView: View {
    @Environment(WatchModel.self) private var model
    let run: WatchRun
    @State private var confirmEnd = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            ScrollView {
                VStack(spacing: Space.s) {
                    if run.isPaused {
                        Chip(run.isAutoPaused ? "Auto-paused" : "Paused", tone: .warning)
                    }
                    let columns = [GridItem(.flexible(), spacing: Space.s), GridItem(.flexible(), spacing: Space.s)]
                    LazyVGrid(columns: columns, spacing: Space.s) {
                        RunTile(value: RunFormat.clock(run.movingSeconds(now: timeline.date)), label: "Time")
                        if run.place == .outdoor {
                            RunTile(value: RunFormat.distance(run.track.distanceMeters, unitMeters: run.unitMeters), label: run.unitMeters == 1000 ? "Km" : "Miles")
                            RunTile(value: RunFormat.pace(run.track.pace(at: WatchRun.millis(timeline.date)), unitMeters: run.unitMeters), label: "Pace")
                        }
                        RunTile(value: run.heartRate.map { "\(Int($0.rounded()))" } ?? "–", label: "BPM")
                    }
                    HStack(spacing: Space.s) {
                        Button(run.isPaused ? "Resume" : "Pause", systemImage: run.isPaused ? "play.fill" : "pause.fill") {
                            run.isPaused ? run.resume() : run.pause()
                        }
                        .buttonStyle(.secondary)
                        Button("End", systemImage: "stop.fill", role: .destructive) { confirmEnd = true }
                            .buttonStyle(.secondary)
                    }
                    .labelStyle(.iconOnly)
                }
            }
        }
        .confirmationDialog("End this run?", isPresented: $confirmEnd) {
            Button("End Run", role: .destructive) { model.end() }
            Button("Keep Going", role: .cancel) {}
        }
    }
}

/// One number on a rounded tile, big enough to read mid-stride.
struct RunTile: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: Space.xxs) {
            Text(value).textRole(.figureMedium).foregroundStyle(ThemeColor.text).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).textRole(.caption).foregroundStyle(ThemeColor.dim)
        }
        .frame(maxWidth: .infinity, minHeight: 56)
        .padding(Space.xs)
        .cardSurface(.rows)
    }
}

/// A finished run: its totals and splits, and Done.
struct RunSummaryView: View {
    @Environment(WatchModel.self) private var model
    let workout: Workout
    let unitMeters: Double

    var body: some View {
        let set = workout.exercises.first?.sets.first
        let seconds = set?.durationSeconds ?? 0
        let meters = set?.distanceMeters
        ScrollView {
            VStack(spacing: Space.s) {
                Text(workout.title).textRole(.headline).foregroundStyle(ThemeColor.text)
                let columns = [GridItem(.flexible(), spacing: Space.s), GridItem(.flexible(), spacing: Space.s)]
                LazyVGrid(columns: columns, spacing: Space.s) {
                    RunTile(value: RunFormat.clock(seconds), label: "Time")
                    if let meters {
                        RunTile(value: RunFormat.distance(meters, unitMeters: unitMeters), label: unitMeters == 1000 ? "Km" : "Miles")
                        RunTile(value: RunFormat.pace(meters > 0 ? Double(seconds) / meters * 1000 : nil, unitMeters: unitMeters), label: "Pace")
                    }
                }
                ForEach(Array(Splits.of(workout.route ?? [], unitMeters: unitMeters).enumerated()), id: \.offset) { i, split in
                    HStack {
                        Text(split.meters >= unitMeters - 0.5 ? "\(i + 1)" : "Last").textRole(.callout).foregroundStyle(ThemeColor.dim)
                        Spacer()
                        Text(RunFormat.pace(split.seconds / split.meters * 1000, unitMeters: unitMeters)).textRole(.figureCallout).foregroundStyle(ThemeColor.text)
                    }
                    .padding(.horizontal, Space.s)
                }
                Button("Done") { model.closeSummary() }.buttonStyle(.primary)
            }
        }
    }
}

enum RunFormat {
    static func clock(_ seconds: Int) -> String {
        seconds >= 3600 ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
            : String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    static func distance(_ meters: Double, unitMeters: Double) -> String { String(format: "%.2f", meters / unitMeters) }

    /// Minutes and seconds per unit from seconds per kilometer, like 8'32".
    static func pace(_ perKm: Double?, unitMeters: Double) -> String {
        guard let perKm, perKm.isFinite, perKm > 0 else { return "–'––\"" }
        let perUnit = Int((perKm * unitMeters / 1000).rounded())
        return "\(perUnit / 60)'\(String(format: "%02d", perUnit % 60))\""
    }
}
