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
    /// Entries already shown elsewhere on the screen (mobility at the start of the workout), left off the card.
    var excluding: Set<String> = []

    var body: some View {
        let items = model.alsoToday().filter { !excluding.contains($0.id) }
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
                            if item.kind == .bodyweight { BodyweightOpen(routine: routine, label: item.label, isDone: item.isDone) } else { CardioCheck(routine: routine, label: item.label) }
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

/// One line of the day's list as every kind draws it: the circle, the entry's icon, its name over a line of what it
/// holds and about how long it takes.
struct TodayRowLabel: View {
    let icon: String
    let title: String
    let summary: String
    let isDone: Bool

    var body: some View {
        HStack(spacing: Space.s) {
            IconTile(systemImage: icon).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title).textRole(.headline)
                    .foregroundStyle(isDone ? ThemeColor.dim : ThemeColor.text)
                    .strikethrough(isDone)
                    .multilineTextAlignment(.leading)
                Text(summary).textRole(.footnote).foregroundStyle(ThemeColor.dim)
            }
            Spacer(minLength: 0)
        }
    }
}

/// A bodyweight list due today: the row opens the list over the workout to log sets; its circle only shows whether
/// every exercise has its sets today.
private struct BodyweightOpen: View {
    let routine: Routine
    let label: String
    let isDone: Bool
    @State private var isOpen = false

    var body: some View {
        Button { isOpen = true } label: {
            HStack(spacing: Space.xs) {
                CheckCircle(isDone: isDone).frame(width: Target.minimum, height: Target.minimum)
                TodayRowLabel(icon: routine.shownIcon, title: label, summary: routine.dailySummary, isDone: isDone)
                Image(systemName: "chevron.right").textRole(.caption).foregroundStyle(ThemeColor.dim)
            }
            .frame(minHeight: Target.minimum)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .padding(.vertical, Space.xs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isDone ? "\(label), done today" : label)
        .accessibilityValue(routine.dailySummary)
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

/// A cardio entry: the circle ticks it done today (or takes the tick away), and the row opens it, to type in an indoor
/// session or start an outdoor one. Done by a session finished today, it reads as done and the circle changes nothing.
private struct CardioCheck: View {
    let routine: Routine
    /// "Cardio" while which one is still open, else the one's own name.
    let label: String
    @Environment(AppModel.self) private var model
    @State private var isOpen = false

    var body: some View {
        let done = model.isCardioDone(routine), name = label
        let doneIDs = model.today().doneIDs
        HStack(spacing: Space.xs) {
            CardioDoneCircle(routine: routine, name: name, done: done)
            #if os(iOS)
                .sensoryFeedback(.success, trigger: done) { _, now in now }
            #endif
            Button { isOpen = true } label: {
                HStack(spacing: Space.xs) {
                    TodayRowLabel(icon: model.isCardioChoice(routine, doneIDs: doneIDs) ? "figure.run" : routine.shownIcon, title: name,
                                  summary: model.cardioSummary(routine, doneIDs: doneIDs), isDone: done)
                    Image(systemName: "chevron.right").textRole(.caption).foregroundStyle(ThemeColor.dim)
                }
                .frame(minHeight: Target.minimum)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityValue("About \(Routine.cardioMinutes) minutes")
            .accessibilityHint("Opens it to log indoors or start outdoors")
            .accessibilityAddTraits(.isButton)
            .sheet(isPresented: $isOpen) { RunEntryView(routine: routine).environment(model) }
        }
        .padding(.vertical, Space.xs)
    }
}

/// A cardio entry's circle: one tap ticks it done today or takes the tick away. While the day's cardio is still a
/// choice (running, cycling, …) the tap asks which one was done.
struct CardioDoneCircle: View {
    let routine: Routine
    let name: String
    let done: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        let circle = CheckCircle(isDone: done).frame(width: Target.minimum, height: Target.minimum).contentShape(Rectangle())
        if !done, model.isCardioChoice(routine, doneIDs: model.today().doneIDs) {
            Menu {
                ForEach(model.cardioChoices(routine)) { choice in
                    Button(model.cardioTitle(choice), systemImage: choice.shownIcon) { Task { await model.toggleCardioDone(choice) } }
                }
            } label: { circle }
            .accessibilityLabel("Mark \(name) done today")
            .accessibilityHint("Asks which cardio was done")
        } else {
            Button { Task { await model.toggleCardioDone(routine) } } label: { circle }
                .buttonStyle(.pressable)
                .accessibilityLabel(done ? "\(name), done today" : "Mark \(name) done today")
                .accessibilityHint(done ? "Takes the mark away" : "")
        }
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
