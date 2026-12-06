import ForgeCore
import SharedUI
import SwiftUI

/// The items of a rest menu: the quick choices, the current time if it is not one of them, and "Custom…".
struct RestMenuItems: View {
    let seconds: Int
    let defaultSeconds: Int
    let onSelect: (Int) -> Void
    let onCustom: () -> Void

    var body: some View {
        ForEach(RestOptions.menuChoices(including: seconds), id: \.self) { choice in
            if choice == seconds, !RestOptions.isQuickChoice(seconds) { Divider() }
            item(choice)
        }
        Divider()
        Button("Custom…", systemImage: "slider.horizontal.3", action: onCustom)
    }

    private func item(_ choice: Int) -> some View {
        Button { onSelect(choice) } label: {
            if seconds == choice { Label(RestOptions.label(for: choice, defaultSeconds: defaultSeconds), systemImage: "checkmark") }
            else { Text(RestOptions.label(for: choice, defaultSeconds: defaultSeconds)) }
        }
    }
}

/// A small sheet for any rest from 0:05 to 10:00, in 5-second steps.
struct RestCustomSheet: View {
    let onSet: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var minutes: Int
    @State private var secs: Int

    init(initial: Int, onSet: @escaping (Int) -> Void) {
        self.onSet = onSet
        _minutes = State(initialValue: initial / 60)
        _secs = State(initialValue: initial % 60)
    }

    private var total: Int { RestOptions.clampedCustom(minutes * 60 + secs) }

    var body: some View {
        NavigationStack {
            VStack(spacing: Space.l) {
                Text(Units.clock(seconds: total)).textRole(.figureLarge).foregroundStyle(ThemeColor.accent)
                    .accessibilityLabel("Rest \(Units.clock(seconds: total))")
                HStack(spacing: Space.l) {
                    wheel("Minutes", value: $minutes, values: Array(0...10), unit: "min")
                    wheel("Seconds", value: $secs, values: Array(stride(from: 0, through: 55, by: RestOptions.customStep)), unit: "sec")
                }
                Button("Set Rest") { onSet(total); dismiss() }.buttonStyle(.primary)
            }
            .padding(Space.l)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(ThemeColor.background)
            .navigationTitle("Custom Rest")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onChange(of: minutes) { snap() }
            .onChange(of: secs) { snap() }
        }
        #if os(iOS)
        .presentationDetents([.medium])
        #else
        .frame(width: 320, height: 300)
        #endif
        .sharedTheme(.forge)   // a sheet root
    }

    /// Keeps the wheels inside 0:05 to 10:00.
    private func snap() {
        let fixed = RestOptions.clampedCustom(minutes * 60 + secs)
        if fixed / 60 != minutes { minutes = fixed / 60 }
        if fixed % 60 != secs { secs = fixed % 60 }
    }

    private func wheel(_ title: String, value: Binding<Int>, values: [Int], unit: String) -> some View {
        Picker(title, selection: value) {
            ForEach(values, id: \.self) { Text("\($0) \(unit)").tag($0) }
        }
        #if os(iOS)
        .pickerStyle(.wheel)
        #endif
        .frame(maxWidth: .infinity)
    }
}
