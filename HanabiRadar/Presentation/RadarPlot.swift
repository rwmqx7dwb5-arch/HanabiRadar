import SwiftUI

/// The radar's scale and geometry. Pure, so it is unit-tested apart from the drawing.
enum RadarScale {
    static let ringCount = 3

    /// Distance between rings in meters: a round number of the user's unit, such that
    /// `ringCount` rings hold the farthest burst.
    static func ringSpacing(farthestMeters: Double, metric: Bool) -> Double {
        let mile = 1609.344
        let steps: [Double] = metric
            ? [50, 100, 200, 300, 500, 1000, 2000, 3000, 5000]
            : [200 * 0.3048, 500 * 0.3048, 1000 * 0.3048, 0.25 * mile, 0.5 * mile, mile, 2 * mile, 3 * mile]
        let needed = max(farthestMeters, 0) / Double(ringCount)
        return steps.first { $0 >= needed } ?? needed
    }

    /// Offset from the center as a fraction of the outer ring's radius, north up:
    /// `x` to the right (east), `y` down (south).
    static func offset(azimuthDegrees: Double, distanceMeters: Double, outerMeters: Double) -> (x: Double, y: Double) {
        guard outerMeters > 0 else { return (0, 0) }
        let fraction = min(max(distanceMeters, 0) / outerMeters, 1)
        let angle = azimuthDegrees * .pi / 180
        return (sin(angle) * fraction, -cos(angle) * fraction)
    }
}

/// The bursts of a session seen from above, with the user in the middle and north up.
struct RadarPlot: View {
    let bursts: [BurstSummary]
    var selectedID: Int?
    let metric: Bool
    /// Off for thumbnails, where text would be unreadable.
    var showsLabels = true

    private var spacing: Double {
        RadarScale.ringSpacing(farthestMeters: bursts.map(\.horizontalMeters).max() ?? 0, metric: metric)
    }

    var body: some View {
        Canvas { context, size in
            let inset: Double = showsLabels ? 20 : 3
            let radius = Double(min(size.width, size.height)) / 2 - inset
            guard radius > 0 else { return }
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            drawDial(in: &context, center: center, radius: radius)
            drawBursts(in: &context, center: center, radius: radius)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func drawDial(in context: inout GraphicsContext, center: CGPoint, radius: Double) {
        let disc = Path(ellipseIn: circle(center, radius))
        context.fill(disc, with: .radialGradient(
            Gradient(colors: [Theme.sky.opacity(0.22), Theme.sky.opacity(0.03)]),
            center: center, startRadius: 0, endRadius: radius
        ))
        for ring in 1...RadarScale.ringCount {
            let ringRadius = radius * Double(ring) / Double(RadarScale.ringCount)
            context.stroke(
                Path(ellipseIn: circle(center, ringRadius)),
                with: .color(Theme.sky.opacity(ring == RadarScale.ringCount ? 0.55 : 0.28)), lineWidth: 1
            )
        }
        var cross = Path()
        cross.move(to: CGPoint(x: center.x - radius, y: center.y))
        cross.addLine(to: CGPoint(x: center.x + radius, y: center.y))
        cross.move(to: CGPoint(x: center.x, y: center.y - radius))
        cross.addLine(to: CGPoint(x: center.x, y: center.y + radius))
        context.stroke(cross, with: .color(Theme.sky.opacity(0.16)), lineWidth: 1)
        guard showsLabels else { return }

        for (index, name) in Formatting.cardinalNames().enumerated() {
            let angle = Double(index) * .pi / 2
            context.draw(
                Text(verbatim: name).font(.caption.bold()).foregroundStyle(.white.opacity(0.85)),
                at: shifted(center, by: radius + 11, toward: angle - .pi / 2)
            )
        }
        // Along the southwest diagonal, clear of the axes and the compass letters.
        for ring in 1...RadarScale.ringCount {
            let ringRadius = radius * Double(ring) / Double(RadarScale.ringCount)
            context.draw(
                Text(verbatim: Formatting.shortDistance(meters: spacing * Double(ring), metric: metric))
                    .font(.caption2).foregroundStyle(.white.opacity(0.7)),
                at: shifted(center, by: ringRadius, toward: .pi * 0.75)
            )
        }
    }

    private func drawBursts(in context: inout GraphicsContext, center: CGPoint, radius: Double) {
        let outer = spacing * Double(RadarScale.ringCount)
        // The selected burst last, so nothing covers it.
        for burst in bursts.sorted(by: { ($0.id == selectedID ? 1 : 0) < ($1.id == selectedID ? 1 : 0) }) {
            let offset = RadarScale.offset(
                azimuthDegrees: burst.azimuthDegrees, distanceMeters: burst.horizontalMeters, outerMeters: outer
            )
            let point = CGPoint(x: Double(center.x) + offset.x * radius, y: Double(center.y) + offset.y * radius)
            let isSelected = burst.id == selectedID
            if isSelected {
                var line = Path()
                line.move(to: center)
                line.addLine(to: point)
                context.stroke(line, with: .color(Theme.ember), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                var rays = Path()
                for ray in 0..<10 {
                    let angle = Double(ray) / 10 * 2 * .pi
                    rays.move(to: shifted(point, by: 8, toward: angle))
                    rays.addLine(to: shifted(point, by: 14, toward: angle))
                }
                context.stroke(rays, with: .color(Theme.ember), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }
            let dot: Double = showsLabels ? (isSelected ? 5 : 4) : 2.5
            context.fill(
                Path(ellipseIn: circle(point, dot)),
                with: .color(isSelected || !showsLabels ? Theme.ember : Theme.rose.opacity(0.85))
            )
        }
        context.fill(Path(ellipseIn: circle(center, showsLabels ? 5 : 2)), with: .color(Theme.sky))
    }

    /// `angle` runs clockwise from the right, as screen coordinates do.
    private func shifted(_ point: CGPoint, by distance: Double, toward angle: Double) -> CGPoint {
        CGPoint(x: Double(point.x) + cos(angle) * distance, y: Double(point.y) + sin(angle) * distance)
    }

    private func circle(_ center: CGPoint, _ radius: Double) -> CGRect {
        CGRect(x: Double(center.x) - radius, y: Double(center.y) - radius, width: radius * 2, height: radius * 2)
    }
}

#Preview {
    ZStack {
        NightBackground()
        RadarPlot(bursts: DemoEstimate.session.bursts.map(\.summary), selectedID: 2, metric: true).padding()
    }
}
