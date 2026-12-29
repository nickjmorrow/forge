import SharedUI
import SwiftUI

/// On the open workout: whether to tend the playlist when it ends, and a way to tend it now.
struct TendingRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            FlowLayout {
                FilterChip("Tend playlist after", systemImage: "music.note.list", isOn: model.tendAfterThisWorkout) { model.tendAfterThisWorkout.toggle() }
                    .accessibilityLabel("Tend the playlist when this workout ends")
                    .accessibilityValue(model.tendAfterThisWorkout ? "On" : "Off")
                Button { Task { await model.tendNow() } } label: {
                    Text("Tend Now").textRole(.secondary).foregroundStyle(ThemeColor.accent)
                        .frame(minWidth: Target.minimum, minHeight: Target.minimum)
                        .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .disabled(model.tendNowBusy)
            }
            if let status = model.tendNowStatus { TendStatusLine(status: status).textRole(.caption) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One tend's progress or result.
struct TendStatusLine: View {
    let status: TendStatus

    var body: some View {
        Group {
            switch status {
            case let .working(name):
                HStack(spacing: Space.s) {
                    ProgressView().controlSize(.small)
                    Text("Tending \(name ?? "your playlist")…").foregroundStyle(ThemeColor.dim)
                }
            case let .done(line):
                Label(line, systemImage: "checkmark").foregroundStyle(ThemeColor.text)
            case let .failed(message):
                Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(ThemeColor.danger)
            case .stillRunning:
                Label("Still tending. The result shows next time you open the app.", systemImage: "clock").foregroundStyle(ThemeColor.dim)
            case .unanswered:
                Label("No answer yet. It may still be running: look at the playlist before tending again.", systemImage: "clock").foregroundStyle(ThemeColor.dim)
            case .waiting:
                Label("Will tend when the server can be reached", systemImage: "clock").foregroundStyle(ThemeColor.dim)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
