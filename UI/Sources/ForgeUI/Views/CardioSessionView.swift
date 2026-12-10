import ForgeCore
import SharedUI
import SwiftUI

/// A cardio session in progress, laid out like a workout watch face: the time big at the top, then distance and pace and
/// heart rate (when there is a source), with Pause/Resume, End and Lock at the bottom. Time and distance are fields the
/// whole time: type over the time and the stopwatch carries on from it (or stays there while paused); type a distance and
/// outdoors the fixes add to it. Typing both and ending without ever running the clock is a session too.
struct CardioSessionView: View {
    @Environment(AppModel.self) private var model
    let session: CardioSession
    @FocusState private var focus: Field?
    @State private var timeText = ""
    @State private var distanceText = ""

    private enum Field { case time, distance }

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
        .onChange(of: focus) { old, _ in
            if old == .time, let seconds = Units.parseRunTime(timeText) { session.setMovingSeconds(seconds) }
            if old == .distance, let typed = Units.parseMeters(distanceText, unit: model.unit) { session.setDistance(meters: typed) }
            // Cleared on the way out, so a field is already empty when the next tap lands and typing never joins the old value.
            if old == .time { timeText = "" }
            if old == .distance { distanceText = "" }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focus = nil }
            }
        }
    }

    /// Straight to the finish screen, which saves or discards: anything still being typed counts.
    private func end() {
        if focus == .time, let seconds = Units.parseRunTime(timeText) { session.setMovingSeconds(seconds) }
        if focus == .distance, let typed = Units.parseMeters(distanceText, unit: model.unit) { session.setDistance(meters: typed) }
        focus = nil
        model.endCardio()
    }

    private func metrics(now: Date) -> some View {
        let seconds = session.movingSeconds(now: now)
        let meters = session.track.distanceMeters
        return VStack(alignment: .leading, spacing: Space.m) {
            figureField(.time, text: $timeText,
                        placeholder: Units.clock(seconds: seconds), role: .figureHero, color: session.isPaused ? ThemeColor.dim : ThemeColor.accent)
                .accessibilityLabel("Time")
                .accessibilityValue(DisplayFormat.duration(seconds: seconds))
                .accessibilityHint("Type a time; the stopwatch carries on from it")
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                figureField(.distance, text: $distanceText,
                            placeholder: meters > 0 ? Units.distanceText(meters: meters, unit: model.unit) : "0", role: .figureLarge, color: ThemeColor.text)
                    .frame(maxWidth: 180, alignment: .leading)
                    .accessibilityLabel(model.unit == .lb ? "Miles" : "Kilometers")
                Text(model.unit == .lb ? "MI" : "KM").textRole(.secondary).fontWeight(.semibold).foregroundStyle(ThemeColor.dim).accessibilityHidden(true)
            }
            if meters > 0 { metric(pace(now: now), model.unit == .lb ? "/MI PACE" : "/KM PACE") }
            if let bpm = session.heartRate { metric("\(bpm)", "BPM") }
        }
    }

    /// A figure that is also a field. Its text is empty except while typing and the live value is its placeholder, so a tap
    /// never leaves an old value for the typing to join; focused, the value dims behind the cursor.
    private func figureField(_ field: Field, text: Binding<String>, placeholder: String, role: TextRole, color: ThemeColor) -> some View {
        TextField("", text: text, prompt: Text(placeholder).foregroundStyle(focus == field ? ThemeColor.dim : color))
            .focused($focus, equals: field)
            .textRole(role)
            .foregroundStyle(focus == field ? ThemeColor.text : color)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .textFieldStyle(.plain)
            #if os(iOS)
            .keyboardType(field == .time ? .numbersAndPunctuation : .decimalPad)
            #endif
            .onSubmit { focus = nil }
            .padding(.horizontal, Space.s)
            .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(ThemeColor.field))
            .disabled(session.isLocked)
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
                control("End", systemImage: "xmark", tint: ThemeColor.danger) { end() }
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

/// A finished cardio session, the one step after End: time, distance and pace, and where. Time and distance can still be
/// typed over (a treadmill's reading, a slip). Save keeps it; Discard, quieter below, drops it.
struct CardioSummaryView: View {
    @Environment(AppModel.self) private var model
    let workout: Workout
    @FocusState private var focus: Field?
    @State private var timeText = ""
    @State private var distanceText = ""
    /// What's saved, shown as each field's placeholder: a field's text is only what's being typed, so a tap never leaves
    /// an old value for the typing to join.
    @State private var current: Workout?
    @State private var savedSeconds = 0
    @State private var savedMeters: Double?
    @State private var confirmDiscard = false
    @State private var saving = false

    private enum Field { case time, distance }

    var body: some View {
        let set = workout.exercises.first?.sets.first
        let seconds = set?.durationSeconds ?? Int(((workout.endedAt ?? workout.startedAt) - workout.startedAt) / 1000)
        let editable = set != nil
        NavigationStack {
            List {
                Section {
                    LabeledContent("Time") {
                        if editable { field(.time, text: $timeText, placeholder: Units.clock(seconds: savedSeconds)) } else { Text(DisplayFormat.duration(seconds: seconds)) }
                    }
                    if editable || (set?.distanceMeters ?? 0) > 0 {
                        LabeledContent("Distance (\(model.unit == .lb ? "mi" : "km"))") {
                            if editable { field(.distance, text: $distanceText, placeholder: savedMeters.map { Units.distanceText(meters: $0, unit: model.unit) } ?? "0") } else { Text(Units.distanceText(meters: set?.distanceMeters, unit: model.unit)) }
                        }
                    }
                    if let meters = editable ? savedMeters : set?.distanceMeters, meters > 0, case let seconds = editable ? savedSeconds : seconds, seconds > 0 {
                        let perUnit = Int((Double(seconds) / (model.unit == .lb ? meters / Units.metersPerMile : meters / 1000)).rounded())
                        LabeledContent("Pace", value: "\(perUnit / 60)'\(String(format: "%02d", perUnit % 60))\" per \(model.unit == .lb ? "mile" : "km")")
                    }
                    LabeledContent("Where", value: workout.place == .indoor ? "Indoors" : "Outdoors")
                }
                .listRowBackground(ThemeColor.card.view)
                Section {
                    Button("Discard", role: .destructive) {
                        focus = nil
                        if savedSeconds > 0 || savedMeters != nil { confirmDiscard = true } else { model.lastCardio = nil }
                    }
                    .frame(maxWidth: .infinity)
                }
                .listRowBackground(Color.clear)
            }
            .listSurface()
            .navigationTitle(workout.title)
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Save") { saving = true; commit(); let toSave = current ?? workout; Task { await model.saveCardio(toSave) } }.bold().disabled(saving) }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focus = nil }
                }
            }
            .onAppear { load(seconds: seconds, meters: set?.distanceMeters) }
            .onChange(of: focus) { old, _ in
                if old != nil { commit() }
            }
            .confirmationDialog("Discard this session?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { model.lastCardio = nil }
                Button("Keep", role: .cancel) {}
            }
        }
        .interactiveDismissDisabled()
    }

    private func field(_ field: Field, text: Binding<String>, placeholder: String) -> some View {
        TextField("", text: text, prompt: Text(placeholder).foregroundStyle(focus == field ? ThemeColor.dim : ThemeColor.text))
            .focused($focus, equals: field)
            .multilineTextAlignment(.trailing)
            .textRole(.figureCallout)
            #if os(iOS)
            .keyboardType(field == .time ? .numbersAndPunctuation : .decimalPad)
            #endif
            .onSubmit { focus = nil }
    }

    private func load(seconds: Int, meters: Double?) {
        savedSeconds = seconds
        savedMeters = meters.flatMap { $0 > 0 ? $0 : nil }
        timeText = ""
        distanceText = ""
    }

    /// Takes in what was typed (0 clears the distance); text that isn't a time or a distance keeps what was there.
    private func commit() {
        let seconds = Units.parseRunTime(timeText) ?? savedSeconds
        let meters = Units.parseMeters(distanceText, unit: model.unit).map { $0 > 0 ? $0 : nil } ?? savedMeters
        guard let updated = AppModel.updatingCardio(current ?? workout, seconds: seconds, meters: meters) else { return }
        current = updated
        load(seconds: seconds, meters: updated.exercises.first?.sets.first?.distanceMeters)
    }
}

private extension String {
    func ifEmpty(_ other: String) -> String { isEmpty ? other : self }
}
