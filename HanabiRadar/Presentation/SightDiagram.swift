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

/// The bursts of a session from the side at true scale: you, the line of sight, and each burst
/// above the ground, with Tokyo Tower as a yardstick when it fits.
struct SightDiagram: View {
    let bursts: [BurstSummary]
    let selectedID: Int?
    let metric: Bool

    private static let towerMeters = 333.0

    /// Height above the observer's eye level, which is what the sight line shows.
    private static func rise(_ burst: BurstSummary) -> Double {
        max(burst.distanceMeters * sin(burst.elevationDegrees * .pi / 180), 0)
    }

    var body: some View {
        Canvas { context, size in
            let left = 24.0, right = 30.0, top = 34.0, bottom = 26.0
            let ground = Double(size.height) - bottom
            let farthest = bursts.map(\.horizontalMeters).max() ?? 0
            let highest = bursts.map(Self.rise).max() ?? 0
            let fitted = SightGeometry.burstOffset(
                horizontalMeters: farthest, heightMeters: highest,
                width: Double(size.width) - left - right, height: ground - top
            )
            // Points per meter; the larger of the two extents always has a size.
            let scale = farthest >= highest
                ? (farthest > 0 ? fitted.right / farthest : 0)
                : fitted.up / highest
            guard scale > 0 else { return }

            line(
                [CGPoint(x: 0, y: ground), CGPoint(x: Double(size.width), y: ground)],
                .white.opacity(0.3), width: 1, in: context
            )
            drawTower(scale: scale, left: left, ground: ground, reach: fitted.right, in: context)

            let observer = CGPoint(x: left, y: ground)
            // The selected burst last, so nothing covers it.
            for burst in bursts.sorted(by: { ($0.id == selectedID ? 1 : 0) < ($1.id == selectedID ? 1 : 0) }) {
                let point = CGPoint(
                    x: left + burst.horizontalMeters * scale, y: ground - Self.rise(burst) * scale
                )
                if burst.id == selectedID {
                    drawSelected(burst, at: point, observer: observer, ground: ground, width: Double(size.width), in: context)
                } else {
                    context.fill(Path(ellipseIn: circle(point, 4)), with: .color(Theme.ember.opacity(0.5)))
                }
            }
            context.draw(
                Text(Image(systemName: "figure.stand")).font(.system(size: 22)).foregroundStyle(Theme.sky),
                at: CGPoint(x: left - 8, y: ground), anchor: .bottom
            )
        }
        .frame(height: 230)
        .accessibilityHidden(true)
    }

    private func drawSelected(
        _ burst: BurstSummary, at point: CGPoint, observer: CGPoint, ground: Double, width: Double,
        in context: GraphicsContext
    ) {
        line([observer, point], Theme.ember, width: 2.5, in: context)
        var drop = Path()
        drop.move(to: point)
        drop.addLine(to: CGPoint(x: Double(point.x), y: ground))
        context.stroke(drop, with: .color(.white.opacity(0.5)), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
        // A still picture of a burst that has just opened.
        FireworkShell(center: point, reach: 28, rays: 40, color: Theme.ember).draw(progress: 0.5, in: context)

        // Labels stay inside the picture whichever side the burst is on.
        let x = min(max(Double(point.x), 44), width - 44)
        context.draw(
            Text(verbatim: Formatting.distance(meters: burst.horizontalMeters, metric: metric))
                .font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.85)),
            at: CGPoint(x: x, y: ground + 5), anchor: .top
        )
        context.draw(
            Text(verbatim: Formatting.distance(meters: burst.heightMeters, metric: metric))
                .font(.caption.weight(.semibold)).foregroundStyle(.white),
            at: CGPoint(x: Double(point.x) - 8, y: (Double(point.y) + 30 + ground) / 2), anchor: .trailing
        )
    }

    /// A faint outline of Tokyo Tower at the same scale, when it is big enough to recognize.
    private func drawTower(scale: Double, left: Double, ground: Double, reach: Double, in context: GraphicsContext) {
        let height = Self.towerMeters * scale
        guard height >= 24, height <= ground - 20, reach >= 150 else { return }
        let x = left + reach * 0.42
        let half = height * 0.14
        func at(_ dx: Double, _ up: Double) -> CGPoint { CGPoint(x: x + dx * half, y: ground - up * height) }

        var tower = Path()
        tower.move(to: at(-1, 0))
        tower.addQuadCurve(to: at(-0.12, 0.72), control: at(-0.30, 0.25))
        tower.addLine(to: at(0, 1))
        tower.addLine(to: at(0.12, 0.72))
        tower.addQuadCurve(to: at(1, 0), control: at(0.30, 0.25))
        context.fill(tower, with: .color(.white.opacity(0.07)))
        context.stroke(tower, with: .color(.white.opacity(0.32)), lineWidth: 1)
        context.draw(
            Text(verbatim: Formatting.towerName()).font(.caption2).foregroundStyle(.white.opacity(0.6)),
            at: CGPoint(x: x, y: ground + 5), anchor: .top
        )
    }

    private func line(_ points: [CGPoint], _ color: Color, width: Double, in context: GraphicsContext) {
        var path = Path()
        path.addLines(points)
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }

    private func circle(_ center: CGPoint, _ radius: Double) -> CGRect {
        CGRect(x: Double(center.x) - radius, y: Double(center.y) - radius, width: radius * 2, height: radius * 2)
    }
}

/// The bursts of a session drawn from the side or from above, with a switch between the two.
struct BurstPlots: View {
    let bursts: [BurstSummary]
    let selectedID: Int?
    let metric: Bool

    private enum Viewpoint: Hashable { case side, above }

    @State private var viewpoint = Viewpoint.side

    var body: some View {
        VStack(spacing: 16) {
            Picker("見る向き", selection: $viewpoint) {
                Text("横から").tag(Viewpoint.side)
                Text("上から").tag(Viewpoint.above)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("viewpoint-picker")
            switch viewpoint {
            case .side:
                SightDiagram(bursts: bursts, selectedID: selectedID, metric: metric)
            case .above:
                RadarPlot(bursts: bursts, selectedID: selectedID, metric: metric)
                    .frame(maxWidth: 340)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

#Preview {
    ZStack {
        NightBackground()
        BurstPlots(bursts: DemoEstimate.session.bursts.map(\.summary), selectedID: 2, metric: true).padding()
    }
}
