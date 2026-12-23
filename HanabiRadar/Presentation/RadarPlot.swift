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

/// A session at a glance for lists: its bursts from above, the user in the middle, north up.
struct RadarThumbnail: View {
    let bursts: [BurstSummary]
    let metric: Bool

    var body: some View {
        Canvas { context, size in
            let radius = Double(min(size.width, size.height)) / 2 - 1
            guard radius > 0 else { return }
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            for ring in 1...RadarScale.ringCount {
                let ringRadius = radius * Double(ring) / Double(RadarScale.ringCount)
                let circle = Path(ellipseIn: circle(center, ringRadius))
                context.fill(circle, with: .color(Theme.sky.opacity(0.07)))
                context.stroke(circle, with: .color(Theme.sky.opacity(0.4)), lineWidth: 1)
            }
            let farthest = bursts.map(\.horizontalMeters).max() ?? 0
            let outer = RadarScale.ringSpacing(farthestMeters: farthest, metric: metric) * Double(RadarScale.ringCount)
            for burst in bursts {
                let offset = RadarScale.offset(
                    azimuthDegrees: burst.azimuthDegrees, distanceMeters: burst.horizontalMeters, outerMeters: outer
                )
                let point = CGPoint(x: Double(center.x) + offset.x * radius, y: Double(center.y) + offset.y * radius)
                context.fill(Path(ellipseIn: circle(point, 2.5)), with: .color(Theme.ember))
            }
            context.fill(Path(ellipseIn: circle(center, 2)), with: .color(Theme.sky))
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func circle(_ center: CGPoint, _ radius: Double) -> CGRect {
        CGRect(x: Double(center.x) - radius, y: Double(center.y) - radius, width: radius * 2, height: radius * 2)
    }
}

#Preview {
    ZStack {
        NightBackground()
        RadarThumbnail(bursts: DemoEstimate.session.bursts.map(\.summary), metric: true).frame(width: 48)
    }
}
