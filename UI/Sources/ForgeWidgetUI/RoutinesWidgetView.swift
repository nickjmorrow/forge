import ForgeWidgetData
import SharedUI
import SwiftUI

/// The Routines home-screen widget: today's session to start, then the routines to check off with one tap. It speaks
/// only of today, and of what's done, never of what isn't: no counts, no streaks, no other days.
public struct RoutinesWidgetView: View {
    let state: RoutinesWidgetState?
    let size: WidgetPlateSize
    let icon: Image

    /// The element the widget is drawn in (Layout's choice for Forge's widget; it can differ from the icon's).
    public static let element = PlateElement.fire
    /// The most check-offs each size shows; any more are one tap away in the app.
    static func shownChecks(_ size: WidgetPlateSize) -> Int { size == .small ? 4 : 3 }

    public init(state: RoutinesWidgetState?, size: WidgetPlateSize, icon: Image) {
        self.state = state
        self.size = size
        self.icon = icon
    }

    public var body: some View {
        WidgetFrame("Routines", element: Self.element, icon: icon, size: size) {
            if let state {
                if size == .small {
                    VStack(alignment: .leading, spacing: 8) {
                        session(state, titleSize: 17)
                        HStack(spacing: 6) { ForEach(rows(state), id: \.check.id) { row in iconCheck(row, day: state.day) } }
                    }
                } else {
                    HStack(alignment: .top, spacing: 14) {
                        session(state, titleSize: 20).frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: 7) {
                            ForEach(rows(state), id: \.check.id) { row in namedCheck(row, day: state.day) }
                        }
                        .frame(width: 128, alignment: .leading)
                    }
                }
            } else {
                Text("Open Forge to fill this in").font(.drawing(size: 12, design: .serif).italic()).foregroundStyle(PlateInk.muted)
            }
        }
        .widgetURL(Self.url(for: state))
    }

    /// A tap outside the check-offs starts today's session, as its row in the app does; with none, or once it's done,
    /// it opens the app.
    public static func url(for state: RoutinesWidgetState?) -> URL {
        guard let session = state?.session, state?.sessionDone == false else { return URL(string: "forge://today")! }
        return URL(string: "forge://start/\(session.id)")!
    }

    private func rows(_ state: RoutinesWidgetState) -> [RoutinesWidgetState.Row] { Array(state.rows.prefix(Self.shownChecks(size))) }

    private func session(_ state: RoutinesWidgetState, titleSize: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(state.session?.title ?? "Open day")
                .font(.drawing(size: titleSize, weight: .semibold, design: .serif)).foregroundStyle(PlateInk.bone)
                .lineLimit(1).minimumScaleFactor(0.75)
            if state.sessionDone {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark").font(.drawing(size: 9, weight: .semibold))
                    Text("Done today").font(.drawing(size: 11, design: .serif).italic())
                }
                .foregroundStyle(PlateInk.brass)
            } else {
                Text(state.session?.detail ?? "Any routine counts").font(.drawing(size: 11, design: .serif).italic())
                    .foregroundStyle(PlateInk.muted).lineLimit(1)
            }
        }
    }

    /// The small size's check-off: the routine's icon in a circle that fills once it's done today.
    private func iconCheck(_ row: RoutinesWidgetState.Row, day: String) -> some View {
        Button(intent: MarkRoutineIntent(id: row.check.id, day: day, done: !row.done)) {
            CheckMark(done: row.done, side: 28) {
                Image(systemName: row.check.icon).font(.drawing(size: 12, weight: .medium))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(row.done ? "\(row.check.title), done today" : row.check.title)
    }

    /// The medium size's check-off: a circle and the routine's name.
    private func namedCheck(_ row: RoutinesWidgetState.Row, day: String) -> some View {
        Button(intent: MarkRoutineIntent(id: row.check.id, day: day, done: !row.done)) {
            HStack(spacing: 7) {
                CheckMark(done: row.done, side: 17) { if row.done { Image(systemName: "checkmark").font(.drawing(size: 8, weight: .bold)) } }
                Text(row.check.title).font(.drawing(size: 12.5, design: .serif)).foregroundStyle(PlateInk.bone).lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(row.done ? "\(row.check.title), done today" : row.check.title)
    }
}

/// A brass ring; done, it fills with the element's colour, which the tinted home screen redraws in its tint.
private struct CheckMark<Inside: View>: View {
    let done: Bool
    let side: CGFloat
    @ViewBuilder let inside: Inside

    var body: some View {
        ZStack {
            Circle().fill(done ? RoutinesWidgetView.element.ink.color : .clear).widgetAccentable()
            Circle().strokeBorder(done ? .clear : PlateInk.brass.opacity(0.8), lineWidth: 1)
            inside.foregroundStyle(done ? PlateInk.bone : PlateInk.brass)
        }
        .frame(width: side, height: side)
    }
}
