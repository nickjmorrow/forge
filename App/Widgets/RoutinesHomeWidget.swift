import AppIntents
import ForgeWidgetData
import ForgeWidgetUI
import SharedUI
import SwiftUI
import WidgetKit

struct RoutinesEntry: TimelineEntry {
    let date: Date
    let state: RoutinesWidgetState?
}

/// Reads what the app last wrote, with the widget's own taps laid over it. The app asks for a redraw whenever the
/// routines or today's marks change; past that the widget turns over at midnight by itself.
struct RoutinesProvider: TimelineProvider {
    private static let sample = RoutinesSnapshot(
        sessions: Dictionary(uniqueKeysWithValues: (1...7).map { ($0, RoutinesSnapshot.Session(id: "sample", title: "Upper A", detail: "6 exercises")) }),
        checks: [.init(id: "a", title: "Stretch", icon: "figure.flexibility"), .init(id: "b", title: "Mobility", icon: "figure.cooldown"),
                 .init(id: "c", title: "Walk", icon: "figure.walk")],
        day: "", done: [])

    func placeholder(in _: Context) -> RoutinesEntry { entry(at: Date(), snapshot: Self.sample, pending: []) }

    func getSnapshot(in context: Context, completion: @escaping (RoutinesEntry) -> Void) {
        let store = RoutinesWidgetStore.shared
        let snapshot = store?.snapshot() ?? (context.isPreview ? Self.sample : nil)
        completion(entry(at: Date(), snapshot: snapshot, pending: store?.pending() ?? []))
    }

    func getTimeline(in _: Context, completion: @escaping (Timeline<RoutinesEntry>) -> Void) {
        let store = RoutinesWidgetStore.shared
        let snapshot = store?.snapshot(), pending = store?.pending() ?? []
        let entries = RoutinesWidget.entryDates(from: Date()).map { entry(at: $0, snapshot: snapshot, pending: pending) }
        completion(Timeline(entries: entries, policy: .after(entries.last?.date ?? Date().addingTimeInterval(3600))))
    }

    private func entry(at date: Date, snapshot: RoutinesSnapshot?, pending: [PendingMark]) -> RoutinesEntry {
        RoutinesEntry(date: date, state: RoutinesWidget.state(snapshot, pending: pending, at: date))
    }
}

struct RoutinesHomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: RoutinesWidget.kind, provider: RoutinesProvider()) { entry in
            RoutinesFamilyView(entry: entry)
        }
        .configurationDisplayName("Routines")
        .description("Today's workout to start, and your routines to check off.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

private struct RoutinesFamilyView: View {
    @Environment(\.widgetFamily) private var family
    let entry: RoutinesEntry

    var body: some View {
        RoutinesWidgetView(state: entry.state, size: family == .systemMedium ? .medium : .small, icon: Image("Plate"))
    }
}

/// Brings the check-off intent, defined in the ForgeWidgetUI package, into this extension's App Intents metadata.
struct ForgeWidgetsIntents: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] { [ForgeWidgetUIIntents.self] }
}
