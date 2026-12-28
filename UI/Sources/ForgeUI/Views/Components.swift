import ForgeCore
import SharedUI
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

extension View {
    func numericKeyboard() -> some View {
        #if os(iOS)
        return keyboardType(.decimalPad)
        #else
        return self
        #endif
    }

    func inlineTitle() -> some View {
        #if os(iOS)
        return navigationBarTitleDisplayMode(.inline)
        #else
        return self
        #endif
    }
}

/// A number field that keeps what is being typed (so "62." survives) and reports each edit.
/// SharedUI's field surface, with an accent outline while it has focus.
struct ValueField: View {
    let placeholder: String
    /// What the model currently holds for this field; the field follows it unless it is being typed in.
    let initial: String
    /// Compact fields sit inside a set chip on the Mac routine editor: no box of their own, a raised fill while typing.
    let compact: Bool
    let alignment: TextAlignment
    /// A small note inside the box at its trailing edge (what the set was last time); the number then sits at the leading edge.
    let mark: FieldMark?
    let onChange: (String) -> Void
    @State private var text: String
    @FocusState private var focused: Bool

    init(placeholder: String = "", initial: String, alignment: TextAlignment = .center, compact: Bool = false, mark: FieldMark? = nil,
         onChange: @escaping (String) -> Void) {
        self.mark = mark
        self.placeholder = placeholder
        self.initial = initial
        self.alignment = alignment
        self.compact = compact
        self.onChange = onChange
        _text = State(initialValue: initial)
    }

    var body: some View {
        let field = TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(ThemeColor.dim))
            .focused($focused)
            .multilineTextAlignment(alignment)
            // At the largest text sizes a three-digit weight shrinks to fit rather than turning into "1…".
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .numericKeyboard()
            .textFieldStyle(.plain)
            .onChange(of: text) { _, new in onChange(new) }
            .onChange(of: initial) { _, new in if !focused, new != text { text = new } }
            .onChange(of: focused) { _, isFocused in if isFocused { selectAllText() } }
        if compact {
            field
                .textRole(.figureCallout)
                .frame(height: 22)
                .padding(.horizontal, Space.xs)
                .background(RoundedRectangle(cornerRadius: Radius.small, style: .continuous).fill(ThemeColor.raised.opacity(focused ? 1 : 0)))
        } else if alignment == .leading {
            HStack(spacing: Space.xs) {
                field.textRole(.figure)
                if let mark { FieldMarkView(mark: mark) }
            }
            .fieldSurface(isFocused: focused)
        } else {
            field
                .textRole(.figure)
                .fieldSurface(isFocused: focused)
        }
    }

    /// Tapping a number selects it, so typing replaces it. Deferred a turn because the tap places the cursor after focus lands.
    private func selectAllText() {
        #if os(iOS)
        DispatchQueue.main.async { UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil) }
        #endif
    }
}

/// The note inside a set input: last time's number, with an arrow when today's is a step up from it, a seal when the
/// target was met, or plain text (a ramp set's share).
struct FieldMark: Equatable {
    enum Kind { case plain, stepUp, met }

    var text: String
    var kind: Kind = .plain
}

struct FieldMarkView: View {
    let mark: FieldMark

    var body: some View {
        HStack(spacing: Space.xxs) {
            switch mark.kind {
            case .plain: EmptyView()
            case .stepUp: Image(systemName: "arrow.up").fontWeight(.bold).imageScale(.small).foregroundStyle(ThemeColor.accent)
            case .met: Image(systemName: "checkmark.seal.fill").imageScale(.small).foregroundStyle(ThemeColor.done)
            }
            Text(mark.text)
        }
        .textRole(.figureSmall)
        .foregroundStyle(ThemeColor.dim)
        .lineLimit(1)
        .fixedSize()
        .accessibilityHidden(true)   // the field's own label says it
    }
}

/// A quiet full-width "add one more" button: a dashed outline, as the workout designs draw Add Set and Add Section.
struct DashedAddButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        configuration.label
            .textRole(.secondary)
            .fontWeight(.medium)
            .foregroundStyle(ThemeColor.dim)
            .frame(maxWidth: .infinity, minHeight: Target.minimum)
            .background(shape.fill(ThemeColor.field.opacity(configuration.isPressed ? 1 : 0.5)))
            .overlay(shape.strokeBorder(ThemeColor.line, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            .contentShape(shape)
    }
}

enum Format {
    static func date(_ ms: Int64) -> Date { Date(timeIntervalSince1970: Double(ms) / 1000) }

    static func volume(kg: Double, unit: WeightUnit) -> String {
        let value = unit == .lb ? Units.pounds(fromKg: kg) : kg
        return value.formatted(.number.precision(.fractionLength(0))) + " " + unit.rawValue
    }
}

enum Muscles {
    static let all = ["chest", "shoulders", "triceps", "biceps", "forearms", "lats", "upper_back", "lower_back", "traps", "abdominals",
                      "quadriceps", "hamstrings", "glutes", "calves", "adductors", "abductors", "cardio", "full_body", "other"]

    static func title(_ raw: String) -> String { raw.replacingOccurrences(of: "_", with: " ").capitalized }
}

extension FinishSummary: Identifiable { public var id: String { workoutID } }

/// A summary stated in a sentence-sized line (no tiles): "1h 5m · 12,340 lb · 18 sets".
struct StatLine: View {
    let parts: [String]
    var body: some View {
        Text(parts.joined(separator: "  ·  "))
            .textRole(.figureSecondary)
            .foregroundStyle(ThemeColor.dim)
    }
}

extension View {
    /// A long press that dims what is held while the finger is down, so the hold reads as doing something before it fires.
    func longPressDims(perform action: @escaping () -> Void) -> some View { modifier(LongPressDims(action: action)) }
}

private struct LongPressDims: ViewModifier {
    let action: () -> Void
    @State private var isPressing = false

    func body(content: Content) -> some View {
        content
            .opacity(isPressing ? 0.55 : 1)
            .animate(Motion.press, value: isPressing)
            .contentShape(Rectangle())
            .onLongPressGesture(perform: action, onPressingChanged: { isPressing = $0 })
    }
}

extension View {
    /// Swipe left to reveal Delete, or swipe all the way to delete at once. For rows outside a `List`, which has its own.
    func swipeToDelete(label: String, perform onDelete: @escaping () -> Void) -> some View { modifier(SwipeToDelete(label: label, onDelete: onDelete)) }
}

private struct SwipeToDelete: ViewModifier {
    let label: String
    let onDelete: () -> Void
    /// The finger's sideways travel; it springs back by itself if the system cancels the drag (a scroll takes over).
    @GestureState(resetTransaction: Transaction(animation: Motion.standard)) private var drag: CGFloat = 0
    @State private var isOpen = false
    private let revealWidth: CGFloat = 76
    private let fullSwipe: CGFloat = 180

    private var offset: CGFloat { min(0, (isOpen ? -revealWidth : 0) + drag) }

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .background(alignment: .trailing) {
                if offset < 0 {
                    Button(role: .destructive) { delete() } label: {
                        Image(systemName: "trash").textRole(.headline)
                            .frame(width: max(revealWidth, -offset)).frame(maxHeight: .infinity)
                            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(ThemeColor.danger))
                            .foregroundStyle(ThemeColor.background)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(label)
                }
            }
            .clipped()          // the row slides under its own edge, not over the card's padding
            // Simultaneous, so a vertical drag that starts on a row still scrolls the workout.
            .simultaneousGesture(
                DragGesture(minimumDistance: 20)
                    .updating($drag) { value, drag, _ in
                        guard abs(value.translation.width) > abs(value.translation.height) else { return }
                        drag = value.translation.width
                    }
                    .onEnded { value in
                        // The predicted end, so a quick flick counts as a full swipe.
                        let travel = abs(value.translation.width) > abs(value.translation.height) ? value.predictedEndTranslation.width : 0
                        let end = (isOpen ? -revealWidth : 0) + travel
                        if end < -fullSwipe { delete(); return }
                        withAnimation(Motion.standard) { isOpen = end < -revealWidth / 2 }
                    }
            )
            .accessibilityAction(named: label, onDelete)
    }

    private func delete() {
        withAnimation(Motion.standard) { isOpen = false }
        onDelete()
    }
}

/// An exercise's name, with a main lift set apart by hierarchy rather than an icon: a quiet "Main lift" label over it and
/// the name a size up, so the rest of the routine reads as supporting work.
struct ExerciseTitle: View {
    let name: String
    let isMainLift: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if isMainLift { Text("Main lift").textRole(.label).foregroundStyle(ThemeColor.accent) }
            Text(name).textRole(isMainLift ? .titleSmall : .headline).foregroundStyle(ThemeColor.text)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isMainLift ? "\(name), main lift" : name)
        .accessibilityAddTraits(.isHeader)
    }
}
