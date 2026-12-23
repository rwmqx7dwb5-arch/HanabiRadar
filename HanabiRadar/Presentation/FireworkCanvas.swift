import SwiftUI

/// Decorative fireworks for the home and guide screens. Drawn in one `Canvas` (no assets), and
/// a still frame when Reduce Motion is on or a UI test is running.
struct FireworkCanvas: View {
    /// One frozen frame, for pictures that are shared rather than watched.
    var isStill = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Burst {
        var x: Double
        var y: Double
        var radius: Double
        var rays: Int
        var period: Double
        var offset: Double
        var color: Color
    }

    /// Positions are fractions of the view size; the radius is a fraction of its height.
    private static let bursts = [
        Burst(x: 0.50, y: 0.42, radius: 0.40, rays: 30, period: 4.6, offset: 0.55, color: Theme.ember),
        Burst(x: 0.20, y: 0.62, radius: 0.24, rays: 22, period: 5.4, offset: 0.30, color: Theme.rose),
        Burst(x: 0.81, y: 0.58, radius: 0.27, rays: 24, period: 6.1, offset: 0.40, color: Theme.sky),
    ]

    var body: some View {
        Group {
            if isStill || reduceMotion || AppLaunch.isUITest {
                canvas(time: 0)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    canvas(time: timeline.date.timeIntervalSinceReferenceDate)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func canvas(time: Double) -> some View {
        Canvas { context, size in
            for burst in Self.bursts {
                let cycle = time / burst.period + burst.offset
                draw(burst, progress: cycle - cycle.rounded(.down), in: &context, size: size)
            }
        }
    }

    private func draw(_ burst: Burst, progress: Double, in context: inout GraphicsContext, size: CGSize) {
        // Plain Double math, converted once per point.
        let centerX = burst.x * Double(size.width)
        let centerY = burst.y * Double(size.height)
        let reach = burst.radius * Double(size.height)
        let spread = 1 - pow(1 - progress, 3)              // fast at first, then drifting
        let fall = reach * 0.22 * progress * progress      // gravity
        let alpha = 1 - progress * progress

        for ray in 0..<burst.rays {
            let angle = Double(ray) / Double(burst.rays) * 2 * Double.pi
            let length = reach * (ray.isMultiple(of: 2) ? 1.0 : 0.66)
            let head = length * spread
            let tail = head * (0.45 + 0.45 * progress)
            var path = Path()
            let tailY = centerY + sin(angle) * tail + fall * 0.6
            let headY = centerY + sin(angle) * head + fall
            path.move(to: CGPoint(x: centerX + cos(angle) * tail, y: tailY))
            path.addLine(to: CGPoint(x: centerX + cos(angle) * head, y: headY))
            context.stroke(
                path, with: .color(burst.color.opacity(alpha)),
                style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
            )
        }
    }
}

/// Range rings lying on the ground beneath the fireworks: the "radar" of the name.
struct GroundRings: View {
    var body: some View {
        Canvas { context, size in
            let width = Double(size.width)
            let centerY = Double(size.height) * 0.5
            for ring in 1...4 {
                let halfWidth = width * 0.14 * Double(ring)
                let halfHeight = halfWidth * 0.24
                let frame = CGRect(
                    x: width / 2 - halfWidth, y: centerY - halfHeight, width: halfWidth * 2, height: halfHeight * 2
                )
                context.stroke(
                    Path(ellipseIn: frame), with: .color(Theme.sky.opacity(0.62 - Double(ring) * 0.12)), lineWidth: 1.5
                )
            }
            let dot = CGRect(x: width / 2 - 4, y: centerY - 2.5, width: 8, height: 5)
            context.fill(Path(ellipseIn: dot), with: .color(Theme.sky))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#Preview {
    ZStack {
        NightBackground()
        FireworkCanvas().frame(height: 280)
    }
}
