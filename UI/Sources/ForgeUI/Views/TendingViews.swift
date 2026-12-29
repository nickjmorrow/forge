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
            case .working:
                HStack(spacing: Space.s) {
                    ProgressView().controlSize(.small)
                    Text(status.text).foregroundStyle(ThemeColor.dim)
                }
            case .done:
                Label(status.text, systemImage: "checkmark").foregroundStyle(ThemeColor.text)
            case .failed:
                Label(status.text, systemImage: "exclamationmark.triangle").foregroundStyle(ThemeColor.danger)
            case .stillRunning, .unanswered, .waiting:
                Label(status.text, systemImage: "clock").foregroundStyle(ThemeColor.dim)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A workout's tend in one small line under its row in History.
struct TendRowLine: View {
    let status: TendStatus

    var body: some View {
        let failed = if case .failed = status { true } else { false }
        Label("Playlist: " + status.text.replacingOccurrences(of: "\n", with: " · "), systemImage: "music.note.list")
            .textRole(.caption)
            .foregroundStyle(failed ? ThemeColor.danger : ThemeColor.dim)
            .accessibilityElement(children: .combine)
    }
}
