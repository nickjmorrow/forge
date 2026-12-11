import AppIntents
import ForgeWidgetData
import Foundation

/// A check-off tapped in the Routines widget. The widget can't reach the database, so the mark waits in the app group
/// (and shows in the widget at once) until the app next opens and saves it for the day it was tapped.
public struct MarkRoutineIntent: AppIntent {
    public static let title: LocalizedStringResource = "Mark a routine done"
    public static let isDiscoverable = false

    @Parameter(title: "Routine") public var id: String
    @Parameter(title: "Day") public var day: String
    @Parameter(title: "Done") public var done: Bool

    public init() {}

    public init(id: String, day: String, done: Bool) {
        self.id = id
        self.day = day
        self.done = done
    }

    public func perform() async throws -> some IntentResult {
        // Without the app group (not set up on this device) there's nowhere to keep it; the widget then shows no change.
        guard let store = RoutinesWidgetStore.shared else { return .result() }
        try store.setPending(RoutinesWidget.adding(PendingMark(id: id, day: day, done: done), to: store.pending()))
        return .result()   // WidgetKit redraws the widget after an interactive intent
    }
}

/// Lets the widget extension's App Intents metadata include the intents defined in this package.
public struct ForgeWidgetUIIntents: AppIntentsPackage {}
