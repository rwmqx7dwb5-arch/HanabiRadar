import SwiftUI
import HanabiCapture

/// One chrysanthemum shell: rays of glowing embers that shoot out, slow down and sink. Drawn as
/// dots that grow and brighten toward the head of each ray, the way real stars burn.
struct FireworkShell {
    var center: CGPoint
    var reach: Double
    var rays: Int
    var color: Color

    private static let dotsPerRay = 12

    /// `progress` runs from 0 (ignition) to 1 (burnt out).
    func draw(progress: Double, in context: GraphicsContext) {
        guard progress > 0, progress < 1, reach > 0 else { return }
        var context = context
        context.blendMode = .plusLighter
        let spread = 1 - pow(1 - progress, 3)              // fast at first, then drifting
        let fall = reach * 0.20 * progress * progress      // gravity
        let alpha = 1 - pow(progress, 3)

        // The flash of the burst itself, gone almost at once.
        let flash = pow(1 - progress, 4) * 0.8
        context.fill(
            Path(ellipseIn: CGRect(
                x: Double(center.x) - reach, y: Double(center.y) - reach, width: reach * 2, height: reach * 2
            )),
            with: .radialGradient(
                Gradient(colors: [color.opacity(flash), color.opacity(0)]),
                center: center, startRadius: 0, endRadius: reach
            )
        )

        let tail = 0.12 + 0.45 * progress
        for dot in 0..<Self.dotsPerRay {
            let along = Double(dot) / Double(Self.dotsPerRay - 1)      // 0 at the tail, 1 at the head
            let position = tail + (1 - tail) * along
            let radius = max(reach / 95, 0.75) * (0.45 + 0.85 * along)
            var embers = Path()
            for ray in 0..<rays {
                let distance = reach * Self.length(ofRay: ray) * spread * position
                let angle = (Double(ray) + Self.jitter(ray) * 0.7) / Double(rays) * 2 * Double.pi
                let x = Double(center.x) + cos(angle) * distance
                let y = Double(center.y) + sin(angle) * distance + fall * position
                embers.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
            }
            context.fill(embers, with: .color(color.opacity(alpha * (0.15 + 0.85 * along))))
            if dot == Self.dotsPerRay - 1 {
                context.fill(embers, with: .color(.white.opacity(alpha * 0.55)))
            }
        }
    }

    /// Three layers of rays, so the shell reads as a ball and not as a wheel.
    private static func length(ofRay ray: Int) -> Double {
        [1.0, 0.74, 0.90, 0.50][ray % 4] * (0.95 + 0.05 * jitter(ray + 101))
    }

    /// A fixed irregularity in 0..<1: no two rays of a real shell are evenly spaced.
    private static func jitter(_ index: Int) -> Double {
        let value = sin(Double(index) * 12.9898 + 4.1) * 43_758.5453
        return value - value.rounded(.down)
    }
}

/// Decorative fireworks for the home and guide screens. Drawn in one `Canvas` (no assets), and
/// a still frame when Reduce Motion is on or a UI test is running.
struct FireworkCanvas: View {
    /// One frozen frame, for pictures that are shared rather than watched.
    var isStill = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Launch {
        var x: Double
        var y: Double
        var radius: Double
        var rays: Int
        var period: Double
        var offset: Double
        var color: Color
    }

    /// Positions are fractions of the view size; the radius is a fraction of its height.
    private static let launches = [
        Launch(x: 0.52, y: 0.44, radius: 0.44, rays: 64, period: 4.6, offset: 0.46, color: Theme.ember),
        Launch(x: 0.17, y: 0.62, radius: 0.24, rays: 44, period: 5.4, offset: 0.36, color: Theme.rose),
        Launch(x: 0.85, y: 0.66, radius: 0.22, rays: 40, period: 6.1, offset: 0.52, color: Theme.sky),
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
            for launch in Self.launches {
                let cycle = time / launch.period + launch.offset
                let shell = FireworkShell(
                    center: CGPoint(x: launch.x * Double(size.width), y: launch.y * Double(size.height)),
                    reach: launch.radius * Double(size.height), rays: launch.rays, color: launch.color
                )
                shell.draw(progress: cycle - cycle.rounded(.down), in: context)
            }
        }
    }
}

/// A single firework that goes off at a given moment. The practice mode shows it where the
/// camera picture would be.
struct TimedFirework: View {
    let since: Date
    /// Where it opens, as a point of the camera picture.
    var at = NormalizedPoint(x: 0.5, y: 0.5)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let duration = 2.8

    var body: some View {
        Group {
            if reduceMotion || AppLaunch.isUITest {
                canvas(progress: 0.45)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    canvas(progress: timeline.date.timeIntervalSince(since) / Self.duration)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func canvas(progress: Double) -> some View {
        Canvas { context, size in
            FireworkShell(
                center: PreviewGeometry.point(at, in: size),
                reach: min(Double(min(size.width, size.height)) * 0.42, 170), rays: 72, color: Theme.ember
            ).draw(progress: progress, in: context)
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
