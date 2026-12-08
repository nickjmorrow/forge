import ForgeCore
import SharedUI
import SwiftUI

extension BlockPhase {
    /// "Before you work out" / "After you work out".
    var title: String {
        switch self {
        case .before: "Before you work out"
        case .after: "After you work out"
        }
    }

    var symbol: String {
        switch self {
        case .before: "figure.arms.open"
        case .after: "figure.cooldown"
        }
    }
}

/// The head of a routine's "Before you work out" or "After you work out" section: its short steps, each one line (a step
/// that names a guide opens it), and a caveat line. The exercises of that part follow it. Worded as an invitation: the after
/// part always says Optional, and nothing here marks a step as skipped.
struct PrepSectionView: View {
    let phase: BlockPhase
    let prep: RoutinePrep?
    @Environment(AppModel.self) private var model
    @State private var openGuide: GuideTarget?

    private struct GuideTarget: Identifiable { let id: String }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                Label(phase.title, systemImage: phase.symbol)
                    .textRole(.headline)
                    .foregroundStyle(ThemeColor.text)
                    .accessibilityAddTraits(.isHeader)
                if phase == .after { Chip("Optional").outlined() }
                Spacer(minLength: 0)
            }
            if let prep {
                VStack(alignment: .leading, spacing: Space.xs) {
                    ForEach(Array(prep.steps.enumerated()), id: \.offset) { _, step in stepRow(step) }
                }
                if let note = prep.note {
                    Text(note).textRole(.footnote).foregroundStyle(ThemeColor.dim)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.l)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(ThemeColor.accent.soft()))
        .sheet(item: $openGuide) { target in
            NavigationStack {
                GuideView(id: target.id, allowsEditing: false)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close") { openGuide = nil } } }
            }
            .sharedTheme(.forge)
        }
    }

    @ViewBuilder private func stepRow(_ step: PrepStep) -> some View {
        if let guideID = step.guideID, model.guides.contains(where: { $0.id == guideID }) {
            Button { openGuide = GuideTarget(id: guideID) } label: {
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    bullet
                    Text(step.text).textRole(.body).foregroundStyle(ThemeColor.accent).multilineTextAlignment(.leading)
                    Image(systemName: "chevron.right").textRole(.caption).foregroundStyle(ThemeColor.accent).accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityHint("Opens the routine")
        } else {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                bullet
                Text(step.text).textRole(.body).foregroundStyle(ThemeColor.text)
            }
        }
    }

    private var bullet: some View {
        // A small dot sitting on the first line's x-height (a shape has no baseline of its own).
        Circle().fill(ThemeColor.dim).frame(width: 5, height: 5)
            .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 }
            .accessibilityHidden(true)
    }
}

extension Routine {
    func prep(_ phase: BlockPhase) -> RoutinePrep? { phase == .before ? before : after }

    /// True when the part has steps to show or exercises in it.
    func hasSection(_ phase: BlockPhase) -> Bool { prep(phase) != nil || exercises.contains { $0.phase == phase } }
}
