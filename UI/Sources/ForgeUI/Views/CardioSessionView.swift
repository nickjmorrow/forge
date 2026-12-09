import ForgeCore
import SharedUI
import SwiftUI

/// A cardio session in progress, laid out like a workout watch face: the time big at the top, then distance and pace
/// (outdoors) and heart rate (when there is a source), with Pause/Resume, End and Lock at the bottom.
struct CardioSessionView: View {
    @Environment(AppModel.self) private var model
    let session: CardioSession
    @State private var confirmEnd = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            HStack(spacing: Space.s) {
                IconTile(systemImage: session.routine.shownIcon).accessibilityHidden(true)
                Text(session.routine.title).textRole(.headline).foregroundStyle(ThemeColor.text)
                Spacer()
                if session.isPaused { Chip("Paused", tone: .warning) }
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                metrics(now: context.date)
            }
            Spacer(minLength: 0)
            controls
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .screenSurface()
        .confirmationDialog("End this session?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("End and Save") { model.endCardio() }
            Button("Discard", role: .destructive) { model.discardCardio() }
            Button("Keep Going", role: .cancel) {}
        }
    }

    private func metrics(now: Date) -> some View {
        let seconds = session.movingSeconds(now: now)
        return VStack(alignment: .leading, spacing: Space.m) {
            Text(Units.clock(seconds: seconds))
                .textRole(.figureHero)
                .foregroundStyle(session.isPaused ? ThemeColor.dim : ThemeColor.accent)
                .accessibilityLabel("Time \(DisplayFormat.duration(seconds: seconds))")
            if session.place == .outdoor {
                metric(Units.distanceText(meters: session.track.distanceMeters, unit: model.unit).ifEmpty("0"), model.unit == .lb ? "MI" : "KM")
                metric(pace(now: now), model.unit == .lb ? "/MI PACE" : "/KM PACE")
            }
            if let bpm = session.heartRate { metric("\(bpm)", "BPM") }
            if session.place == .indoor, session.heartRate == nil {
                Text("Indoors: time only on the phone. Heart rate comes with the Watch.").textRole(.footnote).foregroundStyle(ThemeColor.dim)
            }
        }
    }

    private func metric(_ value: String, _ label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Text(value).textRole(.figureLarge).foregroundStyle(ThemeColor.text)
            Text(label).textRole(.secondary).fontWeight(.semibold).foregroundStyle(ThemeColor.dim)
        }
        .accessibilityElement(children: .combine)
    }

    /// Minutes and seconds per mile (or kilometre), or a dash before there is distance.
    private func pace(now: Date) -> String {
        guard let perKm = session.track.pace(at: CardioSession.millis(now)) else { return "–'––\"" }
        let perUnit = Int((model.unit == .lb ? perKm * Units.metersPerMile / 1000 : perKm).rounded())
        return "\(perUnit / 60)'\(String(format: "%02d", perUnit % 60))\""
    }

    @ViewBuilder private var controls: some View {
        if session.isLocked {
            Button {} label: {
                Label("Hold to Unlock", systemImage: "lock.fill").frame(maxWidth: .infinity, minHeight: 64)
            }
            .buttonStyle(.secondary(fills: true))
            .simultaneousGesture(LongPressGesture(minimumDuration: 1).onEnded { _ in session.isLocked = false })
            .accessibilityAction(named: "Unlock") { session.isLocked = false }
        } else {
            HStack(spacing: Space.m) {
                control("Lock", systemImage: "lock", tint: ThemeColor.info) { session.isLocked = true }
                control("End", systemImage: "xmark", tint: ThemeColor.danger) { confirmEnd = true }
                control(session.isPaused ? "Resume" : "Pause", systemImage: session.isPaused ? "arrow.clockwise" : "pause.fill", tint: ThemeColor.accent) {
                    if session.isPaused { session.resume() } else { session.pause() }
                }
            }
        }
    }

    private func control(_ title: String, systemImage: String, tint: ThemeColor, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: Space.xs) {
                Image(systemName: systemImage).font(.title2.weight(.semibold))
                    .frame(width: 72, height: 72)
                    .background(Circle().fill(tint.soft(.mark)))
                    .foregroundStyle(tint)
                Text(title).textRole(.caption).foregroundStyle(ThemeColor.text)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .sensoryFeedback(.impact, trigger: session.isPaused)
    }
}

/// A finished cardio session: time, and distance and pace when it was outdoors. It is already saved.
struct CardioSummaryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let workout: Workout

    var body: some View {
        let set = workout.exercises.first?.sets.first
        let seconds = set?.durationSeconds ?? Int(((workout.endedAt ?? workout.startedAt) - workout.startedAt) / 1000)
        NavigationStack {
            List {
                Section {
                    LabeledContent("Time", value: DisplayFormat.duration(seconds: seconds))
                    if let meters = set?.distanceMeters, meters > 0 {
                        LabeledContent("Distance", value: Units.distanceText(meters: meters, unit: model.unit) + (model.unit == .lb ? " mi" : " km"))
                        let perUnit = Int((Double(seconds) / (model.unit == .lb ? meters / Units.metersPerMile : meters / 1000)).rounded())
                        LabeledContent("Pace", value: "\(perUnit / 60)'\(String(format: "%02d", perUnit % 60))\" per \(model.unit == .lb ? "mile" : "km")")
                    }
                    LabeledContent("Where", value: workout.place == .indoor ? "Indoors" : "Outdoors")
                } footer: {
                    Text("Saved to History.").textRole(.footnote).foregroundStyle(ThemeColor.dim)
                }
                .listRowBackground(ThemeColor.card.view)
            }
            .listSurface()
            .navigationTitle(workout.title)
            .inlineTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

private extension String {
    func ifEmpty(_ other: String) -> String { isEmpty ? other : self }
}
