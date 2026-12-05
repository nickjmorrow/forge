import ForgeCore
import SharedUI
import SwiftUI

/// A step's figure, looping. With Reduce Motion on, or given a `phase`, it is a still picture.
struct FigureView: View {
    let figure: Figure
    /// A fixed moment of the loop (0 to 1) instead of the running animation.
    var phase: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let phase {
                canvas(figure.pose(at: phase))
            } else if reduceMotion {
                canvas(figure.stillPose)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                    canvas(figure.pose(at: timeline.date.timeIntervalSinceReferenceDate / figure.duration))
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(ThemeColor.field))
        .accessibilityHidden(true)      // the step's name and cue say what it is
    }

    private func canvas(_ pose: Figure.Pose) -> some View {
        Canvas { context, size in FigureDrawing.draw(figure, pose: pose, in: &context, side: min(size.width, size.height), depth: true) }
    }
}

/// How a figure's parts become strokes: one line weight, cream for the body, a faint tone for far-side limbs, vermilion for paths, a thin rule for the floor.
enum FigureDrawing {
    static let lineWidth = 5.0, headRadius = 6.5, dotRadius = 2.2, ringWidth = 1.3, floorWidth = 1.5

    /// Where the ground shadow goes, in the figure's 100-unit box: on the floor line if there is one, else just under the lowest
    /// point; as wide as the points that touch the ground. Nil for a figure with nothing near the ground.
    static func groundShadow(_ figure: Figure, pose: Figure.Pose) -> (midX: Double, y: Double, halfWidth: Double)? {
        let floorNames = Set(figure.parts.filter { $0.kind == .floor }.flatMap(\.points))
        let bodyNames = Set(figure.parts.filter { $0.kind != .floor && $0.kind != .ring && $0.tone != .accent }.flatMap(\.points)).subtracting(floorNames)
        let body = bodyNames.compactMap { pose.points[$0] }.filter { $0.count == 2 }
        guard let lowest = body.map({ $0[1] }).max() else { return nil }
        let floorY = floorNames.compactMap { pose.points[$0]?.last }.max()
        let groundY = floorY ?? lowest + 2
        guard groundY - lowest < 12 else { return nil }      // hanging or lying on a bench: no ground under it
        let touching = body.filter { $0[1] > lowest - 6 }.map { $0[0] }
        let lo = touching.min()!, hi = touching.max()!
        return ((lo + hi) / 2, groundY, (hi - lo) / 2 + 7)
    }

    /// The parts in the order they are painted: those behind the body first.
    static func order(_ figure: Figure, pose: Figure.Pose) -> [(part: Figure.Part, isBack: Bool)] {
        let back = Set(pose.back)
        let indexed = figure.parts.enumerated()
        return indexed.filter { back.contains($0.offset) }.map { ($0.element, true) } + indexed.filter { !back.contains($0.offset) }.map { ($0.element, false) }
    }

    static func tint(_ tone: Figure.Tone) -> ThemeColor {
        switch tone {
        case .main: ThemeColor.text
        case .dim: ThemeColor.faint
        case .accent: ThemeColor.accent
        }
    }

    /// Depth cues (on in the app): far-side limbs thinner, near ones edged in the background color where they cross in front of a far one,
    /// and a soft contact shadow on the ground under the lowest points.
    static let farWidth = 0.7, haloWidth = 3.0, shadowHeight = 4.0

    static func draw(_ figure: Figure, pose: Figure.Pose, in context: inout GraphicsContext, side: Double, depth: Bool = false) {
        let unit = side / 100
        func point(_ name: String) -> CGPoint? { pose.points[name].flatMap { $0.count == 2 ? CGPoint(x: $0[0] * unit, y: $0[1] * unit) : nil } }
        var parts = order(figure, pose: pose)
        if depth {
            if let shadow = groundShadow(figure, pose: pose) {
                let rect = CGRect(x: (shadow.midX - shadow.halfWidth) * unit, y: (shadow.y - shadowHeight / 2) * unit,
                                  width: 2 * shadow.halfWidth * unit, height: shadowHeight * unit)
                context.fill(Path(ellipseIn: rect), with: .style(ThemeColor.line))
            }
            // Far parts first, then every near part's edge, then the near parts: the edges hide what is behind,
            // never the near body's own joints.
            func isFar(_ item: (part: Figure.Part, isBack: Bool)) -> Bool { item.isBack || item.part.tone == .dim }
            let far = parts.filter(isFar), near = parts.filter { !isFar($0) }
            if !far.isEmpty {
                for (part, _) in near { edge(part, points: part.points.compactMap(point), unit: unit, in: &context) }
            }
            parts = far + near
        }
        for (part, isBack) in parts {
            let points = part.points.compactMap(point)
            guard points.count == part.points.count, let first = points.first else { continue }
            let isFar = isBack || part.tone == .dim
            let color = isBack ? ThemeColor.faint : tint(part.tone)
            let stroke = StrokeStyle(lineWidth: lineWidth * unit * (depth && isFar ? farWidth : 1), lineCap: .round, lineJoin: .round)
            func strokeLimb(_ path: Path) { context.stroke(path, with: .style(color), style: stroke) }
            switch part.kind {
            case .line:
                var path = Path(); path.addLines(points)
                strokeLimb(path)
            case .curve:
                let end = points[2], through = points[1]
                var path = Path(); path.move(to: first)
                // The control point that makes the curve pass through the middle point at its halfway mark.
                path.addQuadCurve(to: end, control: CGPoint(x: 2 * through.x - (first.x + end.x) / 2, y: 2 * through.y - (first.y + end.y) / 2))
                strokeLimb(path)
            case .head, .dot:
                let r = (part.kind == .head ? headRadius : dotRadius) * unit
                context.fill(Path(ellipseIn: CGRect(x: first.x - r, y: first.y - r, width: 2 * r, height: 2 * r)), with: .style(color))
            case .floor:
                var path = Path(); path.addLines(points)
                context.stroke(path, with: .style(ThemeColor.line), style: StrokeStyle(lineWidth: floorWidth * unit, lineCap: .round))
            case .ring:
                let radii = points[1]
                let path = Path(ellipseIn: CGRect(x: first.x - radii.x, y: first.y - radii.y, width: 2 * radii.x, height: 2 * radii.y))
                context.stroke(path, with: .style(color), style: StrokeStyle(lineWidth: ringWidth * unit, dash: [2.5 * unit, 3 * unit]))
            }
        }
    }

    /// A near part's outline in the background color, drawn before the near parts so it cuts a gap in any far limb it crosses.
    private static func edge(_ part: Figure.Part, points: [CGPoint], unit: Double, in context: inout GraphicsContext) {
        guard points.count == part.points.count, let first = points.first else { return }
        let style = StrokeStyle(lineWidth: (lineWidth + haloWidth) * unit, lineCap: .round, lineJoin: .round)
        switch part.kind {
        case .line:
            var path = Path(); path.addLines(points)
            context.stroke(path, with: .style(ThemeColor.field), style: style)
        case .curve:
            let end = points[2], through = points[1]
            var path = Path(); path.move(to: first)
            path.addQuadCurve(to: end, control: CGPoint(x: 2 * through.x - (first.x + end.x) / 2, y: 2 * through.y - (first.y + end.y) / 2))
            context.stroke(path, with: .style(ThemeColor.field), style: style)
        case .head:
            let r = (headRadius + haloWidth / 2) * unit
            context.fill(Path(ellipseIn: CGRect(x: first.x - r, y: first.y - r, width: 2 * r, height: 2 * r)), with: .style(ThemeColor.field))
        case .dot, .floor, .ring:
            break
        }
    }
}
