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
/// part always says optional, and nothing here marks a step as skipped.
struct PrepSectionView: View {
    let phase: BlockPhase
    let prep: RoutinePrep?
    /// During a workout a step that names a guide shows the guide itself (each move with its drawing) and one check for it.
    var embedsGuides = false
    @Environment(AppModel.self) private var model
    @State private var openGuide: GuideTarget?

    private struct GuideTarget: Identifiable { let id: String }

    var body: some View {
        // Kept small: a label line, then one short line per step and the caveat, so it reads at a glance and the lifting
        // stays the main thing on screen.
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.xs) {
                Label(phase.title, systemImage: phase.symbol)
                    .textRole(.secondary)
                    .foregroundStyle(ThemeColor.dim)
                    .accessibilityAddTraits(.isHeader)
                if phase == .after { Text("· optional").textRole(.secondary).foregroundStyle(ThemeColor.dim) }
                Spacer(minLength: 0)
            }
            if let prep {
                ForEach(Array(prep.steps.enumerated()), id: \.offset) { _, step in stepRow(step) }
                if let note = prep.note {
                    Text(note).textRole(.footnote).foregroundStyle(ThemeColor.dim)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Space.m).padding(.vertical, Space.s)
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
        if embedsGuides, let guideID = step.guideID, let guide = model.guides.first(where: { $0.id == guideID }) {
            GuideBlock(guide: guide) { openGuide = GuideTarget(id: guideID) }
        } else if let guideID = step.guideID, model.guides.contains(where: { $0.id == guideID }) {
            Button { openGuide = GuideTarget(id: guideID) } label: {
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                    Text(step.text).textRole(.callout).foregroundStyle(ThemeColor.accent).multilineTextAlignment(.leading)
                    Image(systemName: "chevron.right").textRole(.caption).foregroundStyle(ThemeColor.accent).accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityHint("Opens the routine")
        } else {
            Text(step.text).textRole(.callout).foregroundStyle(ThemeColor.text)
        }
    }
}

/// A short guide inside a workout's before part: its moves at a glance, each with its looping drawing, and one check that
/// marks the whole guide done today (the same mark as on the Routines screen). The title opens the guide for the cues.
struct GuideBlock: View {
    let guide: Guide
    let open: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        let done = model.isGuideDone(guide.id)
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                Button(action: open) {
                    HStack(spacing: Space.xs) {
                        Text(guide.title).textRole(.headline).foregroundStyle(ThemeColor.text)
                        Image(systemName: "chevron.right").textRole(.caption).foregroundStyle(ThemeColor.dim).accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .accessibilityHint("Opens the routine with how to do each move")
                Spacer(minLength: 0)
                Button { model.toggleGuideDone(guide.id) } label: {
                    CheckCircle(isDone: done).frame(width: Target.minimum, height: Target.minimum).contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(done ? "\(guide.title) done" : "Mark \(guide.title) done")
                #if os(iOS)
                    .sensoryFeedback(.success, trigger: done) { _, now in now }
                #endif
            }
            ForEach(Array(guide.sections.flatMap(\.steps).enumerated()), id: \.offset) { _, step in
                HStack(spacing: Space.s) {
                    if let figure = step.figure {
                        FigureView(figure: figure).frame(width: Target.minimum, height: Target.minimum)
                    }
                    Text(step.name).textRole(.callout).foregroundStyle(done ? ThemeColor.dim : ThemeColor.text)
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.top, Space.xs)
    }
}

extension Routine {
    func prep(_ phase: BlockPhase) -> RoutinePrep? { phase == .before ? before : after }

    /// True when the part has steps to show or exercises in it.
    func hasSection(_ phase: BlockPhase) -> Bool { prep(phase) != nil || exercises.contains { $0.phase == phase } }
}
