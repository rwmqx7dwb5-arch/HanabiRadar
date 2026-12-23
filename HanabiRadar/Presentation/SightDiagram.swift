import SwiftUI
import UIKit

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
    /// A moment of the replay, or nil for the still picture.
    var replay: Replay?

    /// The burst going off again, in real time.
    struct Replay {
        /// Seconds since the flash.
        var elapsed: Double
        /// How long the bang took.
        var delay: Double

        var hasArrived: Bool { elapsed >= delay }
        /// How far the sound has come, 0...1.
        var traveled: Double { delay > 0 ? min(max(elapsed / delay, 0), 1) : 1 }
    }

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
        if let replay {
            drawSound(replay, from: point, to: observer, width: width, in: context)
        } else {
            line([observer, point], Theme.ember, width: 2.5, in: context)
        }
        var drop = Path()
        drop.move(to: point)
        drop.addLine(to: CGPoint(x: Double(point.x), y: ground))
        context.stroke(drop, with: .color(.white.opacity(0.5)), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
        // Opens at once and hangs there while its sound is on the way; the still picture is the open burst.
        let opened = replay.map { min(0.05 + $0.elapsed * 0.6, 0.5) } ?? 0.5
        FireworkShell(center: point, reach: 28, rays: 40, color: Theme.ember).draw(progress: opened, in: context)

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

    /// The sound on its way from the burst to the user, with the seconds counting up.
    private func drawSound(
        _ replay: Replay, from burst: CGPoint, to observer: CGPoint, width: Double, in context: GraphicsContext
    ) {
        let dx = Double(observer.x - burst.x), dy = Double(observer.y - burst.y)
        line([burst, observer], .white.opacity(0.25), width: 1.5, in: context)
        let front = CGPoint(x: Double(burst.x) + dx * replay.traveled, y: Double(burst.y) + dy * replay.traveled)
        line([burst, front], Theme.rose, width: 2.5, in: context)

        if replay.hasArrived {
            let since = replay.elapsed - replay.delay
            context.stroke(
                Path(ellipseIn: circle(observer, 10 + since * 40)),
                with: .color(Theme.rose.opacity(max(1 - since, 0))), lineWidth: 3
            )
        } else {
            let heading = Angle(radians: atan2(dy, dx))
            for wave in 0..<3 {
                let radius = (dx * dx + dy * dy).squareRoot() * replay.traveled - Double(wave) * 9
                guard radius > 0 else { continue }
                // About the same length all the way, instead of growing out of the picture.
                let half = Angle(radians: min(24 / radius, 0.9))
                var arc = Path()
                arc.addArc(
                    center: burst, radius: radius, startAngle: heading - half, endAngle: heading + half, clockwise: false
                )
                context.stroke(
                    arc, with: .color(Theme.rose.opacity(0.95 - Double(wave) * 0.28)),
                    style: StrokeStyle(lineWidth: 3, lineCap: .round)
                )
            }
        }
        // In the corner the burst isn't in.
        let isBurstRight = Double(burst.x) > width / 2
        context.draw(
            Text(verbatim: Formatting.seconds(min(replay.elapsed, replay.delay)))
                .font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(replay.hasArrived ? Theme.ember : .white),
            at: CGPoint(x: isBurstRight ? 0 : width, y: 0), anchor: isBurstRight ? .topLeading : .topTrailing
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

/// The bursts of a session drawn from the side or from above, with a switch between the two. From
/// the side, the selected burst can go off again with its sound arriving as late as it really did.
struct BurstPlots: View {
    let bursts: [BurstSummary]
    let selectedID: Int?
    let metric: Bool
    /// Off while the microphone may still be listening for bangs.
    var allowsHaptics = false

    private enum Viewpoint: Hashable { case side, above }

    @State private var viewpoint = Viewpoint.side
    @State private var replayStart: Date?

    private var delay: Double? { bursts.first { $0.id == selectedID }?.soundDelay }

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
                sideView
                if delay != nil { replayButton }
            case .above:
                RadarPlot(bursts: bursts, selectedID: selectedID, metric: metric)
                    .frame(maxWidth: 340)
                    .frame(maxWidth: .infinity)
            }
        }
        .onChange(of: selectedID) { _, _ in replayStart = nil }
        .onChange(of: viewpoint) { _, _ in replayStart = nil }
        .task(id: replayStart) { await finishReplay() }
    }

    @ViewBuilder
    private var sideView: some View {
        if let replayStart, let delay {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                SightDiagram(
                    bursts: bursts, selectedID: selectedID, metric: metric,
                    replay: .init(elapsed: max(timeline.date.timeIntervalSince(replayStart), 0), delay: delay)
                )
            }
        } else {
            SightDiagram(bursts: bursts, selectedID: selectedID, metric: metric)
        }
    }

    private var replayButton: some View {
        Button {
            replayStart = replayStart == nil ? Date() : nil
        } label: {
            if replayStart == nil {
                Label("音が届くまでを再生", systemImage: "play.fill")
            } else {
                Label("停止", systemImage: "stop.fill")
            }
        }
        .buttonStyle(SecondaryButtonStyle())
        .accessibilityIdentifier("replay-sound")
    }

    /// Waits for the bang, then returns to the still picture.
    private func finishReplay() async {
        guard let replayStart, let delay else { return }
        try? await Task.sleep(for: .seconds(max(delay - Date().timeIntervalSince(replayStart), 0)))
        guard !Task.isCancelled else { return }
        if allowsHaptics { UIImpactFeedbackGenerator(style: .heavy).impactOccurred() }
        try? await Task.sleep(for: .seconds(1.5))
        guard !Task.isCancelled else { return }
        self.replayStart = nil
    }
}

#Preview {
    ZStack {
        NightBackground()
        BurstPlots(bursts: DemoEstimate.session.bursts.map(\.summary), selectedID: 2, metric: true).padding()
    }
}
