import ActivityKit
import ForgeWidgetData
import SharedUI
import SwiftUI
import WidgetKit

@main
struct ForgeWidgets: WidgetBundle {
    init() {
        SharedLook.current = SharedLook(appGroup: RoutinesWidget.appGroup)   // the look chosen in the app's Settings
        SharedTheme.appDefault = .forge
    }

    var body: some Widget {
        RoutinesHomeWidget()
        RestLiveActivityWidget()
    }
}

/// The app icon's plate: vermilion flame on the oxblood fire tile, cream figures, from the Forge theme's plate extras.
private let accent = SharedTheme.forge.color(extra: "ember")
private let ink = SharedTheme.forge.color(extra: "plateInk")
private let bone = SharedTheme.forge.color(extra: "bone")
private let brass = SharedTheme.forge.color(extra: "brass")

struct RestLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RestActivityAttributes.self) { context in
            HStack(spacing: 14) {
                Image(systemName: "flame.fill").font(.title).foregroundStyle(accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Rest").font(.subheadline).foregroundStyle(brass)
                    Text(timerInterval: Date.now...max(Date.now, context.state.endsAt), countsDown: true)
                        .font(.drawing(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(bone)
                }
                Spacer()
                ProgressView(timerInterval: Date.now...max(Date.now, context.state.endsAt), countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                    .progressViewStyle(.circular).tint(accent).frame(width: 44, height: 44)
            }
            .padding(16)
            .activityBackgroundTint(ink.opacity(0.96))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Image(systemName: "flame.fill").foregroundStyle(accent) }
                DynamicIslandExpandedRegion(.center) {
                    Text(timerInterval: Date.now...max(Date.now, context.state.endsAt), countsDown: true)
                        .font(.drawing(size: 30, weight: .bold, design: .rounded).monospacedDigit())
                }
                DynamicIslandExpandedRegion(.bottom) { Text("Rest — back to the bar when it hits zero").font(.caption).foregroundStyle(.secondary) }
            } compactLeading: {
                Image(systemName: "flame.fill").foregroundStyle(accent)
            } compactTrailing: {
                Text(timerInterval: Date.now...max(Date.now, context.state.endsAt), countsDown: true).monospacedDigit().frame(width: 44)
            } minimal: {
                Image(systemName: "timer").foregroundStyle(accent)
            }
        }
    }
}
