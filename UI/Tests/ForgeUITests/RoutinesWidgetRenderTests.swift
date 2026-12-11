import AppKit
import ForgeWidgetData
import ForgeWidgetUI
import SharedUI
import SwiftUI
import Testing

/// Draws the Routines widget with invented routines, in each state and both sizes, and (with $FORGE_SNAPSHOT_DIR set)
/// writes the pictures: the plate as it is on the home screen, and the tinted layout with the ground taken away.
@MainActor @Suite struct RoutinesWidgetRenderTests {
    private static let checks = [RoutinesSnapshot.Check(id: "stretch", title: "Stretch", icon: "figure.flexibility"),
                                 .init(id: "mobility", title: "Mobility", icon: "figure.cooldown"),
                                 .init(id: "walk", title: "Evening walk", icon: "figure.walk"),
                                 .init(id: "breath", title: "Breathwork", icon: "wind")]
    private static let upper = RoutinesSnapshot.Session(id: "upper", title: "Upper A", detail: "6 exercises")

    private static func state(session: RoutinesSnapshot.Session?, sessionDone: Bool = false, done: Set<String>) -> RoutinesWidgetState {
        RoutinesWidgetState(session: session, sessionDone: sessionDone, rows: checks.map { .init(check: $0, done: done.contains($0.id)) },
                            day: "2030-01-07")
    }

    /// The states the widget can be in: a session to start, the session done, an open day, and no data yet.
    private static let cases: [(name: String, state: RoutinesWidgetState?)] = [
        ("session", state(session: upper, done: ["stretch"])),
        ("done", state(session: upper, sessionDone: true, done: ["stretch", "mobility"])),
        ("open-day", state(session: nil, done: [])),
        ("no-data", nil),
    ]

    private var plate: Image {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../App/Widgets/Assets.xcassets/Plate.imageset/plate@3x.png")
        return NSImage(contentsOf: file).map { Image(nsImage: $0) } ?? Image(systemName: "flame")
    }

    @Test func everyStateDrawsAtBothSizes() throws {
        SharedTheme.appDefault = .forge
        var columns: [AnyView] = []
        for size in [WidgetPlateSize.small, .medium] {
            for c in Self.cases {
                let view = WidgetPreview(size, element: RoutinesWidgetView.element) { RoutinesWidgetView(state: c.state, size: size, icon: plate) }
                #expect(try image(view, size.size).width > 0, "\(c.name) \(size)")
                columns.append(AnyView(view))
            }
        }
        guard let dir = ProcessInfo.processInfo.environment["FORGE_SNAPSHOT_DIR"] else { return }
        let sheet = VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) { ForEach(0..<4, id: \.self) { columns[$0] } }
            HStack(spacing: 16) { ForEach(4..<6, id: \.self) { columns[$0] } }
            HStack(spacing: 16) { ForEach(6..<8, id: \.self) { columns[$0] } }
        }
        .padding(16).background(SharedTheme.midnightSun.color(.background))
        try write(sheet, CGSize(width: 4 * 158 + 5 * 16, height: 3 * 158 + 4 * 16), to: "\(dir)/routines-widget-dark.png")
        // The tinted home screen: only the rendering mode is set here; the real tint is drawn by the home screen.
        let tinted = HStack(spacing: 16) {
            ForEach(Array(Self.cases.prefix(3).enumerated()), id: \.offset) { _, c in
                RoutinesWidgetView(state: c.state, size: .small, icon: plate)
                    .frame(width: 158, height: 158)
                    .background(RGB(0x3A4A5C).color.opacity(0.55), in: .rect(cornerRadius: Radius.widget, style: .continuous))
                    .environment(\.widgetRenderingMode, .accented)
            }
            RoutinesWidgetView(state: Self.cases[0].state, size: .medium, icon: plate)
                .frame(width: 338, height: 158)
                .background(RGB(0x3A4A5C).color.opacity(0.55), in: .rect(cornerRadius: Radius.widget, style: .continuous))
                .environment(\.widgetRenderingMode, .accented)
        }
        .padding(16).background(RGB(0x5B7088).color)
        try write(tinted, CGSize(width: 3 * 158 + 338 + 5 * 16, height: 158 + 32), to: "\(dir)/routines-widget-tinted.png")
    }

    @Test func aTapStartsTodaysSessionUntilItIsDone() {
        #expect(RoutinesWidgetView.url(for: Self.cases[0].state).absoluteString == "forge://start/upper")
        #expect(RoutinesWidgetView.url(for: Self.cases[1].state).absoluteString == "forge://today")
        #expect(RoutinesWidgetView.url(for: Self.cases[2].state).absoluteString == "forge://today")
        #expect(RoutinesWidgetView.url(for: nil).absoluteString == "forge://today")
    }

    private func image(_ view: some View, _ size: CGSize) throws -> CGImage {
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        renderer.scale = 3
        return try #require(renderer.cgImage)
    }

    private func write(_ view: some View, _ size: CGSize, to path: String) throws {
        let rep = NSBitmapImageRep(cgImage: try image(view, size))
        try #require(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: path))
    }
}
