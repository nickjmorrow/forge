import ForgeCore
import SharedUI
import SwiftUI

/// "Also today", at the foot of a workout in progress: the day's other routines (mobility, a stretch, cardio), each
/// ticked done with one tap without leaving the workout. A tick saves that it was done and when; nothing is started or
/// timed. A bodyweight list is a row that opens it, since it is done by logging sets. Like the before and after parts
/// it is an invitation: nothing here marks a routine as skipped.
struct AlsoTodayView: View {
    /// At the foot of the workout it is a tinted card under its own heading; in the sheet the top bar's count opens,
    /// the sheet gives the heading and the rows sit bare between hairlines.
    enum Style { case card, sheet }

    @Environment(AppModel.self) private var model
    var style: Style = .card

    var body: some View {
        let items = model.alsoToday()
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: style == .card ? Space.xs : 0) {
                if style == .card {
                    Label("Also today", systemImage: "checklist")
                        .textRole(.secondary)
                        .foregroundStyle(ThemeColor.dim)
                        .accessibilityAddTraits(.isHeader)
                }
                ForEach(items) { item in
                    if style == .sheet { Rectangle().fill(ThemeColor.line).frame(height: 1) }
                    Group {
                        switch item.source {
                        case let .guide(guide): GuideBlock(guide: guide)
                        case let .routine(routine):
                            if item.kind == .bodyweight { BodyweightOpen(routine: routine, label: item.label, isDone: item.isDone) } else { CardioCheck(routine: routine) }
                        }
                    }
                    .padding(.vertical, style == .sheet ? Space.xs : 0)
                }
                if style == .sheet { Rectangle().fill(ThemeColor.line).frame(height: 1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, style == .card ? Space.m : 0).padding(.vertical, style == .card ? Space.s : 0)
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(style == .card ? AnyShapeStyle(ThemeColor.accent.soft()) : AnyShapeStyle(Color.clear)))
        }
    }
}

/// A bodyweight list due today: the row opens the list over the workout to log sets; its circle only shows whether
/// every exercise has a set today.
private struct BodyweightOpen: View {
    let routine: Routine
    let label: String
    let isDone: Bool
    @State private var isOpen = false

    var body: some View {
        Button { isOpen = true } label: {
            HStack(spacing: Space.xs) {
                CheckCircle(isDone: isDone).frame(width: Target.minimum, height: Target.minimum)
                Text(label).textRole(.headline)
                    .foregroundStyle(isDone ? ThemeColor.dim : ThemeColor.text)
                    .strikethrough(isDone)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").textRole(.caption).foregroundStyle(ThemeColor.dim)
            }
            .frame(minHeight: Target.minimum)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .padding(.vertical, Space.xs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isDone ? "\(label), done today" : label)
        .accessibilityHint("Opens the list to log sets")
        .accessibilityAddTraits(.isButton)
        .sheet(isPresented: $isOpen) {
            NavigationStack {
                DailySetsView(routineID: routine.id)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { isOpen = false } } }
            }
            .sharedTheme(.forge)
        }
    }
}

/// A cardio routine as a check-off, drawn like a folded `GuideBlock`: the whole row ticks it done today, or takes the
/// tick away. Done by a session finished today, it reads as done and a tap changes nothing.
private struct CardioCheck: View {
    let routine: Routine
    @Environment(AppModel.self) private var model
    @State private var typingRun = false

    var body: some View {
        let done = model.isCardioDone(routine)
        HStack(spacing: Space.xs) {
            Button { Task { await model.toggleCardioDone(routine) } } label: {
                HStack(spacing: Space.xs) {
                    CheckCircle(isDone: done).frame(width: Target.minimum, height: Target.minimum)
                    Text(model.entryName(routine)).textRole(.headline)
                        .foregroundStyle(done ? ThemeColor.dim : ThemeColor.text)
                        .strikethrough(done)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: Target.minimum)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(done ? "\(model.entryName(routine)), done today" : "Mark \(model.entryName(routine)) done today")
            .accessibilityHint(model.isGuideDone(routine.id) ? "Takes the mark away" : "")
            .accessibilityAddTraits(.isButton)
            #if os(iOS)
                .sensoryFeedback(.success, trigger: done) { _, now in now }
            #endif
            // An indoor run can be typed in with its distance and time while the workout carries on.
            if routine.place == .indoor {
                Button { typingRun = true } label: {
                    // A small quiet pill, with the full tap height around it.
                    Label("Edit", systemImage: "pencil").textRole(.caption).fontWeight(.medium).foregroundStyle(ThemeColor.dim)
                        .padding(.horizontal, Space.s).padding(.vertical, Space.xs)
                        .background(RoundedRectangle(cornerRadius: Radius.small, style: .continuous).fill(ThemeColor.field))
                        .overlay(RoundedRectangle(cornerRadius: Radius.small, style: .continuous).strokeBorder(ThemeColor.line, lineWidth: 1))
                        .frame(minHeight: Target.minimum).contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("Type in \(model.entryName(routine))")
                .accessibilityHint("Distance and time, in sections")
                .sheet(isPresented: $typingRun) { RunEntryView(routine: routine) }
            }
        }
        .padding(.vertical, Space.xs)
    }
}

/// The way to the day's other routines from anywhere in an open workout: a pill in its top bar with how many are done
/// ("2/5"), opening the same list as a sheet. The workout's clock runs on behind it and the screen is where it was.
struct AlsoTodayPill: View {
    @Environment(AppModel.self) private var model
    @State private var isOpen = false

    /// What the pill reads: how many of the day's other routines are done, of how many.
    static func count(_ items: [AppModel.TodayItem]) -> String { "\(items.filter(\.isDone).count)/\(items.count)" }

    var body: some View {
        let items = model.alsoToday()
        if !items.isEmpty {
            let done = items.filter(\.isDone).count
            Button { isOpen = true } label: {
                // Built by hand: a toolbar draws a Label as its icon alone, and the count is the point.
                HStack(spacing: Space.xs) {
                    Circle().fill(done == items.count ? ThemeColor.done : ThemeColor.accent).frame(width: Space.s, height: Space.s)
                    Text(Self.count(items)).textRole(.figureSecondary).fontWeight(.semibold).foregroundStyle(ThemeColor.text)
                }
            }
            .accessibilityLabel("Also today")
            .accessibilityValue("\(done) of \(items.count) done")
            .accessibilityHint("Opens the day's other routines to tick off")
            .sheet(isPresented: $isOpen) {
                // The sheet's own head, as designed: the title with the count beside it, Done at the trailing edge, and
                // a line under them that fills as the day's routines are ticked.
                VStack(alignment: .leading, spacing: Space.m) {
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                        Text("Today").textRole(.title).foregroundStyle(ThemeColor.text).accessibilityAddTraits(.isHeader)
                        Text(Self.count(items)).textRole(.figureSecondary).foregroundStyle(ThemeColor.dim).accessibilityHidden(true)
                        Spacer()
                        Button("Done") { isOpen = false }.buttonStyle(.primary(compact: true, capsule: true)).fixedSize()
                    }
                    ProgressLine(items.isEmpty ? 0 : Double(done) / Double(items.count), thickness: 3)
                    ScrollView { AlsoTodayView(style: .sheet) }
                }
                .padding(.horizontal, Space.l).padding(.top, Space.l)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .screenSurface()
                .environment(model)
                .sharedTheme(.forge)
                #if os(iOS)
                // Short of the top, so the workout's clock stays in view above it, still counting.
                .presentationDetents([.fraction(0.8), .large])
                .presentationDragIndicator(.visible)
                #endif
            }
        }
    }
}
