import ForgeCore
import SharedUI
import SwiftUI

/// "Also today", at the foot of a workout in progress: the day's other routines (mobility, a stretch, cardio), each
/// ticked done with one tap without leaving the workout. A tick saves that it was done and when; nothing is started or
/// timed. Like the before and after parts it is an invitation: nothing here marks a routine as skipped.
struct AlsoTodayView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let guides = model.listedGuides, cardio = model.routines(.cardio)
        if !guides.isEmpty || !cardio.isEmpty {
            VStack(alignment: .leading, spacing: Space.xs) {
                Label("Also today", systemImage: "checklist")
                    .textRole(.secondary)
                    .foregroundStyle(ThemeColor.dim)
                    .accessibilityAddTraits(.isHeader)
                ForEach(guides) { GuideBlock(guide: $0) }
                ForEach(cardio) { CardioCheck(routine: $0) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Space.m).padding(.vertical, Space.s)
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(ThemeColor.accent.soft()))
        }
    }
}

/// A cardio routine as a check-off, drawn like a folded `GuideBlock`: the whole row ticks it done today, or takes the
/// tick away. Done by a session finished today, it reads as done and a tap changes nothing.
private struct CardioCheck: View {
    let routine: Routine
    @Environment(AppModel.self) private var model

    var body: some View {
        let done = model.isCardioDone(routine)
        Button { Task { await model.toggleCardioDone(routine) } } label: {
            HStack(spacing: Space.xs) {
                CheckCircle(isDone: done).frame(width: Target.minimum, height: Target.minimum)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(routine.title).textRole(.headline)
                        .foregroundStyle(done ? ThemeColor.dim : ThemeColor.text)
                        .strikethrough(done)
                        .multilineTextAlignment(.leading)
                    Text("Cardio").textRole(.footnote).foregroundStyle(ThemeColor.dim)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: Target.minimum)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .padding(.vertical, Space.xs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(done ? "\(routine.title), done today" : "Mark \(routine.title) done today")
        .accessibilityHint(model.isGuideDone(routine.id) ? "Takes the mark away" : "")
        .accessibilityAddTraits(.isButton)
        #if os(iOS)
            .sensoryFeedback(.success, trigger: done) { _, now in now }
        #endif
    }
}
