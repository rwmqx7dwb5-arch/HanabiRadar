import SwiftUI

/// Where the burst goes in a side-view drawing: observer at the bottom left, true angle, scaled
/// to fit. Pure, so the geometry is unit-tested apart from the drawing.
enum SightGeometry {
    /// The burst's offset from the observer in points (`up` is positive upward).
    static func burstOffset(
        horizontalMeters: Double, heightMeters: Double, width: Double, height: Double
    ) -> (right: Double, up: Double) {
        let horizontal = max(horizontalMeters, 0)
        let vertical = max(heightMeters, 0)       // a burst below the observer is drawn at ground level
        guard width > 0, height > 0, horizontal > 0 || vertical > 0 else { return (0, 0) }
        var scale = Double.infinity
        if horizontal > 0 { scale = min(scale, width / horizontal) }
        if vertical > 0 { scale = min(scale, height / vertical) }
        return (horizontal * scale, vertical * scale)
    }
}

/// A side view of the estimate: you, the line of sight, and the burst above its ground point.
struct SightDiagram: View {
    let horizontalMeters: Double
    let heightMeters: Double
    let metric: Bool

    var body: some View {
        VStack(spacing: 10) {
            drawing
                .frame(height: 150)
                .accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline) {
                Label("あなた", systemImage: "figure.stand")
                Spacer()
                Text("水平距離 約 \(Formatting.distance(meters: horizontalMeters, metric: metric))")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    private var drawing: some View {
        Canvas { context, size in
            let margin = 18.0
            let ground = Double(size.height) - margin
            let offset = SightGeometry.burstOffset(
                horizontalMeters: horizontalMeters, heightMeters: heightMeters,
                width: Double(size.width) - margin * 2, height: ground - margin
            )
            let observer = CGPoint(x: margin, y: ground)
            let burst = CGPoint(x: margin + offset.right, y: ground - offset.up)
            let below = CGPoint(x: margin + offset.right, y: ground)

            var groundLine = Path()
            groundLine.move(to: CGPoint(x: 0, y: ground))
            groundLine.addLine(to: CGPoint(x: Double(size.width), y: ground))
            context.stroke(groundLine, with: .color(.white.opacity(0.3)), lineWidth: 1)

            var drop = Path()
            drop.move(to: burst)
            drop.addLine(to: below)
            context.stroke(
                drop, with: .color(.white.opacity(0.5)), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4])
            )

            var sight = Path()
            sight.move(to: observer)
            sight.addLine(to: burst)
            context.stroke(sight, with: .color(Theme.ember), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))

            for ray in 0..<12 {
                let angle = Double(ray) / 12 * 2 * Double.pi
                var spark = Path()
                spark.move(to: CGPoint(x: Double(burst.x) + cos(angle) * 4, y: Double(burst.y) + sin(angle) * 4))
                spark.addLine(to: CGPoint(x: Double(burst.x) + cos(angle) * 14, y: Double(burst.y) + sin(angle) * 14))
                context.stroke(spark, with: .color(Theme.rose), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }
            let dot = CGRect(x: Double(observer.x) - 5, y: Double(observer.y) - 5, width: 10, height: 10)
            context.fill(Path(ellipseIn: dot), with: .color(Theme.sky))
        }
    }
}
