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
    /// Routines offered first in the section, each a folded row with its own check (the day's mobility at the start
    /// of a workout). An invitation like the rest: left unticked, nothing is marked.
    var guides: [Guide] = []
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
            ForEach(guides) { GuideBlock(guide: $0, isExpanded: false) }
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
            GuideBlock(guide: guide, isExpanded: model.opensUnfolded(guide))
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

/// A short guide inside a workout's before part, folded to one row by default so the first lift stays on screen: the
/// check (tickable while folded), the title, how many moves and a rough time, a chevron, and a line that fills once it's
/// done. Unfolded, each move shows with its looping drawing; tapping a move shows how to do it right under it (the
/// list is already on screen, so nothing opens). Folding isn't kept between workouts. Ticking it folds it again and it
/// reads as done; leaving it unticked shows nothing.
struct GuideBlock: View {
    let guide: Guide
    @Environment(AppModel.self) private var model
    @State private var isExpanded: Bool
    /// The move whose how-to is showing.
    @State private var shownMove: Int?
    /// A hold on a move opens the routine on its list to drag; Save there confirms the new order.
    @State private var reordering = false
    @ScaledMetric(relativeTo: .body) private var tileSize: CGFloat = 32

    var body: some View {
        let done = model.isGuideDone(guide.id)
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.xs) {
                Button {
                    let ticking = !done
                    Task { await model.toggleGuideDone(guide.id) }
                    if ticking { isExpanded = false }
                } label: {
                    CheckCircle(isDone: done).frame(width: Target.minimum, height: Target.minimum).contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(done ? "\(guide.title) done" : "Mark \(guide.title) done")
                #if os(iOS)
                    .sensoryFeedback(.success, trigger: done) { _, now in now }
                #endif
                Button { isExpanded.toggle() } label: {
                    HStack(spacing: Space.s) {
                        TodayRowLabel(icon: guide.shownIcon, title: model.entryName(guide), summary: guide.summary, isDone: done)
                        Image(systemName: "chevron.down").textRole(.footnote, weight: .semibold).foregroundStyle(ThemeColor.dim)
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: Target.minimum)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(guide.title)
                .accessibilityValue("\(guide.summary)\(done ? ", done" : ""), \(isExpanded ? "expanded" : "collapsed")")
                .accessibilityHint(isExpanded ? "Hides the moves" : "Shows the moves")
            }
            if isExpanded {
                // The moves in the routine's own sections, each under its name, so a long routine reads as a few short lists.
                VStack(alignment: .leading, spacing: Space.s) {
                    ForEach(Array(Self.groups(guide).enumerated()), id: \.offset) { _, group in
                        VStack(alignment: .leading, spacing: Space.xs) {
                            if !group.title.isEmpty {
                                Text(group.title.uppercased()).textRole(.label).foregroundStyle(ThemeColor.dim)
                                    .padding(.leading, Space.xs)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            VStack(spacing: 0) {
                                ForEach(Array(group.steps.enumerated()), id: \.offset) { offset, step in
                                    if offset > 0 { Rectangle().fill(ThemeColor.line).frame(height: 1).accessibilityHidden(true) }
                                    moveRow(step, index: group.start + offset)
                                }
                            }
                            .background(ThemeColor.field, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                            .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                        }
                    }
                }
                .transition(.opacity)
            }
        }
        .padding(.vertical, Space.xs)
        .animate(value: isExpanded)
        .sheet(isPresented: $reordering) {
            NavigationStack { GuideView(guide: guide, startsEditing: true, startsReordering: true) }.environment(model).sharedTheme(.forge)
        }
    }

    /// The sections that have moves, each with where its first move falls in the whole routine.
    static func groups(_ guide: Guide) -> [(title: String, start: Int, steps: [GuideStep])] {
        var start = 0
        return guide.sections.compactMap { section in
            defer { start += section.steps.count }
            return section.steps.isEmpty ? nil : (section.title, start, section.steps)
        }
    }

    init(guide: Guide, isExpanded: Bool = false, shownMove: Int? = nil) {
        self.guide = guide
        _isExpanded = State(initialValue: isExpanded)
        _shownMove = State(initialValue: shownMove)
    }

    @ViewBuilder private func moveRow(_ step: GuideStep, index: Int) -> some View {
        let shows = shownMove == index
        let steps = guide.stepCount
        let row = HStack(spacing: Space.m) {
            Group {
                if let figure = step.figure { FigureView(figure: figure).padding(Space.xs) } else { Color.clear }
            }
            .frame(width: tileSize, height: tileSize)
            .background(ThemeColor.raised, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
            .accessibilityHidden(true)
            Text(step.name).textRole(.secondary).foregroundStyle(ThemeColor.text).multilineTextAlignment(.leading)
            Spacer(minLength: Space.s)
            GoalTags(ids: step.goals)
            if step.cue != nil {
                Image(systemName: "chevron.down").textRole(.caption, weight: .semibold).foregroundStyle(ThemeColor.dim)
                    .rotationEffect(.degrees(shows ? 180 : 0))
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, Space.m).padding(.vertical, Space.xs)
        .frame(minHeight: Target.minimum)
        .contentShape(Rectangle())
        if let cue = step.cue {
            VStack(alignment: .leading, spacing: 0) {
                // A tap and a hold on the one row: a button would take the hold for a slow tap.
                row.onTapGesture { shownMove = shows ? nil : index }
                    .reorders(steps > 1 ? { reordering = true } : nil)
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(step.name)
                    .accessibilityValue(shows ? cue : "")
                    .accessibilityHint(shows ? "Hides how to do it" : "Shows how to do it")
                if shows {
                    Text(GuideEdits.linked(cue)).textRole(.footnote).foregroundStyle(ThemeColor.dim).fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, Space.m + tileSize + Space.m).padding(.trailing, Space.m).padding(.bottom, Space.s)
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
            }
            .animate(value: shows)
        } else {
            row.reorders(steps > 1 ? { reordering = true } : nil).accessibilityElement(children: .combine)
        }
    }
}

extension Guide {
    /// Rough seconds a move takes in a short warm-up, for the folded row's estimate.
    static let secondsPerMove = 35

    /// "5 moves · ~3 min".
    var summary: String {
        let minutes = max(1, Int((Double(stepCount * Self.secondsPerMove) / 60).rounded()))
        return "\(stepCount) \(stepCount == 1 ? "move" : "moves") · ~\(minutes) min"
    }
}

extension Routine {
    func prep(_ phase: BlockPhase) -> RoutinePrep? { phase == .before ? before : after }

    /// True when the part has steps to show or exercises in it.
    func hasSection(_ phase: BlockPhase) -> Bool { prep(phase) != nil || exercises.contains { $0.phase == phase } }
}
