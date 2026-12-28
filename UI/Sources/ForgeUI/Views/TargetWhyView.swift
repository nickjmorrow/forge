import ForgeCore
import SharedUI
import SwiftUI

/// Why an exercise's numbers today are what they are: the decision in a sentence, last time's sets against what each
/// needs before the weight goes up, and the rules in the order they are tried with the one that decided marked.
struct TargetWhyView: View {
    let name: String
    let guidance: Guidance
    let range: ClosedRange<Int>?
    /// Asks for more weight today whatever the rules said, or takes that back; nil where it can't be asked.
    var onStepUp: (() -> Void)?
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(name).textRole(.footnote).foregroundStyle(ThemeColor.dim)
                        Text(guidance.note).textRole(.headline).foregroundStyle(ThemeColor.text).fixedSize(horizontal: false, vertical: true)
                    }
                    if guidance.lastTime != nil || guidance.suggested != nil {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            if let last = guidance.lastTime { line("Last time", last) }
                            if let today = guidance.suggested { line("Today", guidance.change.map { "\(today)  (\($0))" } ?? today) }
                        }
                        .cardSurface()
                    }
                    if let onStepUp {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            if guidance.isChosen {
                                Button(action: onStepUp) { Label("Back to Suggested", systemImage: "arrow.uturn.backward") }.buttonStyle(.secondary)
                            } else {
                                Button(action: onStepUp) { Label("Step Up Today", systemImage: "arrow.up.circle.fill") }.buttonStyle(.primary)
                            }
                            if !guidance.isChosen {
                                Text("One step more weight on every open set, whatever the rules say.").textRole(.footnote).foregroundStyle(ThemeColor.dim)
                            }
                        }
                    }
                    if let top = guidance.repsToStep, !guidance.setChecks.isEmpty {
                        VStack(alignment: .leading, spacing: Space.s) {
                            SectionLabel("Weight goes up when every set reaches \(top) reps")
                            VStack(alignment: .leading, spacing: Space.xs) {
                                ForEach(Array(guidance.setChecks.enumerated()), id: \.offset) { index, check in
                                    HStack(spacing: Space.s) {
                                        Image(systemName: check.repsShort == 0 ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(check.repsShort == 0 ? ThemeColor.done : ThemeColor.faint)
                                            .accessibilityHidden(true)
                                        Text("Set \(index + 1)").textRole(.secondary).foregroundStyle(ThemeColor.dim)
                                        Text(check.text).textRole(.figureSecondary).foregroundStyle(ThemeColor.text)
                                        Spacer(minLength: Space.s)
                                        Text(check.repsShort == 0 ? "there" : "\(check.repsShort) to go").textRole(.footnote)
                                            .foregroundStyle(check.repsShort == 0 ? ThemeColor.done : ThemeColor.dim)
                                    }
                                    .accessibilityElement(children: .combine)
                                }
                            }
                            .cardSurface()
                        }
                    }
                    VStack(alignment: .leading, spacing: Space.s) {
                        SectionLabel("The rules, in order")
                        VStack(alignment: .leading, spacing: Space.s) {
                            rule(decides: range == nil, "No rep range on the exercise: no target. Set one from the exercise's menu.")
                            ForEach(Overload.Rule.allCases, id: \.self) { rule(decides: guidance.rule == $0, Guidance.ruleText($0)) }
                        }
                        .cardSurface()
                        Text("Warm-up sets are left out. Each set is compared with the same set last time.")
                            .textRole(.footnote).foregroundStyle(ThemeColor.dim)
                    }
                }
                .padding(Space.l)
            }
            .screenSurface()
            .navigationTitle(guidance.suggested == nil ? "Why No Target" : "Why This Target")
            .inlineTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", action: onClose) } }
        }
    }

    private func line(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Text(title).textRole(.secondary).foregroundStyle(ThemeColor.dim)
            Spacer(minLength: Space.s)
            Text(value).textRole(.figureSecondary).foregroundStyle(ThemeColor.text).multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }

    /// One rule; the one that decided today is marked and reads brighter.
    private func rule(decides: Bool, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: decides ? "arrow.right.circle.fill" : "circle.fill")
                .imageScale(.small)
                .foregroundStyle(decides ? ThemeColor.accent : ThemeColor.faint)
                .accessibilityHidden(true)
            Text(text).textRole(.secondary).foregroundStyle(decides ? ThemeColor.text : ThemeColor.dim).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(decides ? "Decided today: \(text)" : text)
    }
}
