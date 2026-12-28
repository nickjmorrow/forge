import ForgeCore
import SharedUI
import SwiftUI

/// A guide laid out to read: its note, then each section with its steps and their cues.
struct GuideContent: View {
    let guide: Guide
    /// A long press on a step starts reordering; nil where the guide can't be edited or has one step.
    var onReorder: (() -> Void)?
    /// Steps without a figure keep its space when others have one, so the names line up.
    private var hasFigures: Bool { guide.sections.contains { $0.steps.contains { $0.figure != nil } } }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            if let notes = guide.notes {
                Text(GuideEdits.linked(notes)).textRole(.secondary).foregroundStyle(ThemeColor.dim)
            }
            if guide.sections.isEmpty {
                Text("No steps yet.").textRole(.secondary).foregroundStyle(ThemeColor.dim)
            }
            ForEach(Array(guide.sections.enumerated()), id: \.offset) { _, section in
                VStack(alignment: .leading, spacing: Space.s) {
                    if !section.title.isEmpty {
                        SectionLabel(section.title)
                            .padding(.horizontal, Space.xs)
                            .accessibilityAddTraits(.isHeader)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        if section.steps.isEmpty {
                            Text("No steps yet.").textRole(.secondary).foregroundStyle(ThemeColor.dim).padding(Space.l).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        ForEach(Array(section.steps.enumerated()), id: \.offset) { i, step in
                            if i > 0 { Rectangle().fill(ThemeColor.line.opacity(0.5)).frame(height: 1).padding(.leading, Space.l) }
                            HStack(alignment: .center, spacing: Space.m) {
                                if hasFigures { StepFigure(figure: step.figure) }
                                VStack(alignment: .leading, spacing: Space.xs) {
                                    Text(step.name).textRole(.body).foregroundStyle(ThemeColor.text)
                                    if let cue = step.cue {
                                        Text(GuideEdits.linked(cue)).textRole(.secondary).foregroundStyle(ThemeColor.dim)
                                    }
                                }
                                .accessibilityElement(children: .combine)
                                if step.goals != nil {
                                    Spacer(minLength: 0)
                                    GoalTags(ids: step.goals)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, Space.l).padding(.vertical, Space.m)
                            .reorders(onReorder)
                        }
                    }
                    .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(ThemeColor.card))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .selectableText(onReorder == nil)     // a hold on a step can't both select its text and move it
    }
}

extension View {
    @ViewBuilder fileprivate func selectableText(_ isOn: Bool) -> some View {
        if isOn { textSelection(.enabled) } else { textSelection(.disabled) }
    }

    /// Press and hold to start reordering (and the same as a VoiceOver action); nothing when `action` is nil.
    @ViewBuilder func reorders(_ action: (() -> Void)?) -> some View {
        if let action {
            longPressDims(perform: action).accessibilityAction(named: "Reorder", action)
        } else {
            self
        }
    }
}

/// The drawing beside a step. Tapping it shows it large.
private struct StepFigure: View {
    let figure: Figure?
    @State private var isEnlarged = false
    static let side: CGFloat = 64

    var body: some View {
        if let figure {
            Button { isEnlarged = true } label: { FigureView(figure: figure).frame(width: Self.side, height: Self.side) }
                .buttonStyle(.pressable)
                .accessibilityLabel("Show the movement larger")
                .popover(isPresented: $isEnlarged) {
                    FigureView(figure: figure).frame(width: 260, height: 260).padding(Space.m)
                        .background(ThemeColor.bar)
                        .sharedTheme(.forge)
                        .presentationCompactAdaptation(.popover)
                }
        } else {
            Color.clear.frame(width: Self.side, height: 1)
        }
    }
}

/// One line in a list of guides: its name and how long it is, with nothing under the name.
struct GuideRow: View {
    @Environment(AppModel.self) private var model
    let guide: Guide

    var body: some View {
        HStack(spacing: Space.m) {
            IconTile(systemImage: guide.shownIcon).accessibilityHidden(true)
            Text(model.entryName(guide)).textRole(.headline).foregroundStyle(ThemeColor.text)
            Spacer(minLength: 8)
            Text(GuideEdits.stepsLabel(guide.stepCount)).textRole(.secondary).foregroundStyle(ThemeColor.dim)
        }
    }
}

/// A new, empty guide to start editing from.
extension Guide {
    static func blank(position: Int) -> Guide { Guide(title: "", position: position, sections: [GuideSection()]) }
}

/// One guide on the phone: read-only until Edit, then the editor with Save and Cancel. Opened with `startsEditing`
/// (or with no guide, to make a new one) it is only an editor, and Save and Cancel close it.
struct GuideView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private let id: String?
    private let allowsEditing: Bool
    private let editorOnly: Bool
    @State private var draft: Guide?
    /// What the draft started as, to tell whether there is anything to lose.
    @State private var baseline: Guide?
    @State private var confirmDiscard = false
    @State private var conflict: GuideEdits.SaveAction?
    /// Editing was opened with Reorder, so the editor starts on its list to drag.
    @State private var opensReordering = false

    /// A guide to read, found by id each time so it follows changes made elsewhere and outlives its row in a list.
    init(id: String, allowsEditing: Bool) {
        self.id = id
        self.allowsEditing = allowsEditing
        editorOnly = false
    }

    /// `startsReordering` opens the editor on its list to drag: a hold on a move elsewhere leads here, and Save confirms.
    init(guide: Guide?, allowsEditing: Bool = true, startsEditing: Bool = false, startsReordering: Bool = false) {
        _opensReordering = State(initialValue: startsReordering)
        id = guide?.id
        self.allowsEditing = allowsEditing
        editorOnly = guide == nil || startsEditing
        let start = editorOnly ? (guide ?? .blank(position: 0)) : nil
        _draft = State(initialValue: start)
        _baseline = State(initialValue: start)
    }

    private var current: Guide? { id.flatMap { id in model.guides.first { $0.id == id } } }
    private var hasChanges: Bool { draft.map { d in baseline.map { GuideEdits.changed(d, from: $0) } ?? true } ?? false }

    var body: some View {
        Group {
            if draft != nil {
                GuideEditor(draft: Binding(get: { draft ?? .blank(position: 0) }, set: { draft = $0 }), startsReordering: opensReordering)
            } else if let guide = current {
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.l) {
                        HStack(spacing: Space.m) {
                            IconTile(systemImage: guide.shownIcon).accessibilityHidden(true)
                            Text(GuideEdits.stepsLabel(guide.stepCount))
                                .textRole(.secondary).foregroundStyle(ThemeColor.dim)
                        }
                        GuideContent(guide: guide, onReorder: allowsEditing && guide.stepCount > 1 ? { opensReordering = true; draft = guide; baseline = guide } : nil)
                    }
                    .padding(Space.l)
                }
                .screenSurface()
            } else {
                EmptyState("This routine was deleted", systemImage: "trash").screenSurface()
            }
        }
        .navigationTitle(draft != nil ? (id == nil ? "New Routine" : "Edit Routine") : (current?.title ?? ""))
        .inlineTitle()
        .navigationBarBackButtonHidden(draft != nil)
        .interactiveDismissDisabled(hasChanges)
        .toolbar {
            if let draft {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { if hasChanges { confirmDiscard = true } else { stopEditing() } } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save(draft, force: false) }.disabled(!GuideEdits.canSave(draft)) }
            } else if let guide = current {
                ToolbarItem(placement: .primaryAction) { GuideDoneToolbarButton(guide: guide) }
                if allowsEditing {
                    if guide.stepCount > 1 {
                        ToolbarItem(placement: .primaryAction) {
                            Button("Reorder", systemImage: "arrow.up.arrow.down") { opensReordering = true; draft = guide; baseline = guide }
                        }
                    }
                    ToolbarItem(placement: .primaryAction) { Button("Edit") { opensReordering = false; draft = guide; baseline = guide } }
                }
            }
        }
        .confirmationDialog("Discard your changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard Changes", role: .destructive) { stopEditing() }
            Button("Keep Editing", role: .cancel) {}
        }
        .guideSaveConflict($conflict, saveAnyway: { if let draft { save(draft, force: true) } }, discard: stopEditing)
    }

    private func save(_ draft: Guide, force: Bool) {
        let action = force ? .save : GuideEdits.saveAction(draft: draft, baseline: id == nil ? nil : baseline, current: current)
        switch action {
        case .close: stopEditing()
        case .save:
            let saving = GuideEdits.toSave(draft, current: current, newPosition: model.guides.count)
            Task { if await model.saveGuide(saving) { stopEditing() } }
        case .changedElsewhere, .deletedElsewhere: conflict = action
        }
    }

    private func stopEditing() {
        if editorOnly { dismiss() } else { draft = nil; baseline = nil }
    }
}

/// Where a row in a list of guides leads. Declared once per navigation stack with `guideDestinations()`.
struct GuideRoute: Hashable {
    let id: String
    let editable: Bool
}

/// A bodyweight list's day of sets, opened from the Routines list.
struct DailySetsRoute: Hashable {
    let id: String
}

extension View {
    func guideDestinations() -> some View {
        navigationDestination(for: GuideRoute.self) { GuideView(id: $0.id, allowsEditing: $0.editable) }
            .navigationDestination(for: DailySetsRoute.self) { DailySetsView(routineID: $0.id) }
    }
}

struct GuidesHomeSection: View {
    /// Puts the lists into their drag-to-reorder mode, from a row's menu.
    var onReorder: (() -> Void)?
    @Environment(AppModel.self) private var model
    @State private var editing: EditTarget?
    @State private var deleting: Guide?

    private struct EditTarget: Identifiable { let guide: Guide?; var id: String { guide?.id ?? "new" } }

    var body: some View {
        Section("Routines") {
            // Bodyweight first: sets logged through the day, with no session to start. A value link, like the guides', so the
            // row doesn't grey out while Edit is on.
            let bodyweight = model.routines(.bodyweight)
            ForEach(bodyweight) { r in
                NavigationLink(value: DailySetsRoute(id: r.id)) { DailySetsRow(routine: r) }
                    .contextMenu { if let onReorder { Button("Reorder", systemImage: "arrow.up.arrow.down", action: onReorder) } }
            }
            .onMove { source, destination in Task { await model.moveRoutines(in: bodyweight.map(\.id), from: source, to: destination) } }
            let guides = model.listedGuides
            ForEach(guides) { guide in
                HStack(spacing: Space.s) {
                    NavigationLink(value: GuideRoute(id: guide.id, editable: true)) { GuideRow(guide: guide) }
                    GuideDoneButton(guide: guide)
                }
                    .contextMenu {
                        if let onReorder { Button("Reorder", systemImage: "arrow.up.arrow.down", action: onReorder) }
                        Button("Edit", systemImage: "pencil") { editing = EditTarget(guide: guide) }
                        Button("Duplicate", systemImage: "plus.square.on.square") { Task { await model.duplicateGuide(id: guide.id) } }
                        Button("Delete", systemImage: "trash", role: .destructive) { deleting = guide }
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) { deleting = guide }.tint(ThemeColor.danger)
                        Button("Edit") { editing = EditTarget(guide: guide) }.tint(ThemeColor.info)
                    }
            }
            .onMove { source, destination in Task { await model.moveGuides(in: guides.map(\.id), from: source, to: destination) } }
            Button { editing = EditTarget(guide: nil) } label: { Label("New Routine", systemImage: "plus") }
                .sheet(item: $editing) { target in
                    NavigationStack { GuideView(guide: target.guide, startsEditing: true) }.sharedTheme(.forge)
                }
                .confirmationDialog("Delete \(deleting?.title ?? "routine")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                    titleVisibility: .visible) {
                    Button("Delete Routine", role: .destructive) { if let g = deleting { Task { await model.deleteGuide(id: g.id) } } }
                    Button("Cancel", role: .cancel) {}
                }
        }
        .listRowBackground(ThemeColor.card.view)
    }
}

/// One tap marks a guide done today, another takes the mark away: the to-do circle, at a full tap target.
struct GuideDoneButton: View {
    @Environment(AppModel.self) private var model
    let guide: Guide

    var body: some View {
        let done = model.isGuideDone(guide.id)
        Button { Task { await model.toggleGuideDone(guide.id) } } label: {
            CheckCircle(isDone: done)
                .frame(minWidth: Target.minimum, minHeight: Target.minimum)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(done ? "\(guide.title), done today" : "Mark \(guide.title) done today")
        .accessibilityHint(done ? "Takes the mark away" : "")
        .sensoryFeedback(.success, trigger: done) { _, now in now }
    }
}

/// The toolbar form of `GuideDoneButton`, with words: "Mark Done", or "Done Today" with a tick once marked.
struct GuideDoneToolbarButton: View {
    @Environment(AppModel.self) private var model
    let guide: Guide

    var body: some View {
        let done = model.isGuideDone(guide.id)
        Button(done ? "Done Today" : "Mark Done", systemImage: done ? "checkmark.circle.fill" : "circle") { Task { await model.toggleGuideDone(guide.id) } }
            .labelStyle(.titleAndIcon)
            .help(done ? "Take away today's done mark" : "Mark this routine done today")
            .accessibilityHint(done ? "Takes the mark away" : "")
            .sensoryFeedback(.success, trigger: done) { _, now in now }
    }
}
