import ForgeCore
import MapKit
import SharedUI
import SwiftUI

/// An outdoor run's route on a map and the time for each mile (or kilometer). Pauses split the line, so the way walked
/// while paused isn't drawn as run.
struct RunRouteSection: View {
    let route: [TrackPoint]
    let unit: WeightUnit

    private var segments: [[CLLocationCoordinate2D]] {
        var out: [[CLLocationCoordinate2D]] = []
        for p in route {
            let c = CLLocationCoordinate2D(latitude: p.latitude, longitude: p.longitude)
            if p.resumed == true || out.isEmpty { out.append([c]) } else { out[out.count - 1].append(c) }
        }
        return out.filter { $0.count > 1 }
    }

    private var unitMeters: Double { unit == .lb ? Units.metersPerMile : 1000 }
    private var unitName: String { unit == .lb ? "Mile" : "Km" }

    var body: some View {
        Section("Route") {
            Map(interactionModes: [.zoom, .pan]) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, line in
                    MapPolyline(coordinates: line).stroke(ThemeColor.accent, lineWidth: 4)
                }
            }
            .frame(height: 240)
            .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .listRowInsets(EdgeInsets())
            .accessibilityLabel("Map of the run's route")
        }
        let splits = Splits.of(route, unitMeters: unitMeters)
        if !splits.isEmpty {
            Section("Splits") {
                ForEach(Array(splits.enumerated()), id: \.offset) { i, split in
                    let whole = split.meters >= unitMeters - 0.5
                    LabeledContent(whole ? "\(unitName) \(i + 1)" : "Last \(Units.distanceText(meters: split.meters, unit: unit)) \(unitName.lowercased())",
                                   value: Self.pace(seconds: split.seconds, meters: split.meters, unitMeters: unitMeters))
                }
            }.listRowBackground(ThemeColor.card.view)
        }
    }

    /// Minutes and seconds per unit, like 8'32".
    static func pace(seconds: Double, meters: Double, unitMeters: Double) -> String {
        guard meters > 0 else { return "–" }
        let perUnit = Int((seconds / meters * unitMeters).rounded())
        return "\(perUnit / 60)'\(String(format: "%02d", perUnit % 60))\""
    }
}
