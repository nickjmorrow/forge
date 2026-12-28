import SharedUI
import SwiftUI

/// A small flag on a step that is there for something in particular (a sport, a goal), named in the user's own words.
/// Hovering it on the Mac, or tapping it anywhere, says what for.
struct GoalTag: View {
    let goal: String
    @State private var isShown = false

    var body: some View {
        Button { isShown = true } label: {
            Image(systemName: "flag.fill")
                .textRole(.caption)
                .foregroundStyle(ThemeColor.accent)
                .frame(minWidth: Target.minimum, minHeight: Target.minimum)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .help("For \(goal)")
        .accessibilityLabel("For \(goal)")
        .popover(isPresented: $isShown) {
            Text("For \(goal)").textRole(.callout).foregroundStyle(ThemeColor.text)
                .padding(Space.m)
                .presentationCompactAdaptation(.popover)
        }
    }
}
