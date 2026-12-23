import SwiftUI

/// How far the sound has traveled, on a line that starts at the user: while a bang is on its way
/// the front moves outward, and the firework is somewhere beyond it. Bursts already measured stay
/// on the line, so it is plain to see whether they agree and when the next bang is due.
struct SoundTrack: View {
    /// Distances of the measured bursts in meters, oldest first.
    let measured: [Double]
    /// When the flash was seen whose bang is still on its way.
    let since: Date?
    let metric: Bool

    var body: some View {
        Group {
            if let since {
                TimelineView(.periodic(from: since, by: 1.0 / 20)) { timeline in
                    let elapsed = max(timeline.date.timeIntervalSince(since), 0)
                    canvas(traveled: elapsed * LiveMeasurements.soundSpeed)
                }
            } else {
                canvas(traveled: nil)
            }
        }
        .frame(height: 40)
        .accessibilityHidden(true)
    }

    private func canvas(traveled: Double?) -> some View {
        // A little headroom, so the front doesn't sit at the very end of the line.
        let farthest = max((traveled ?? 0) * 1.1, measured.max() ?? 0)
        let outer = SoundTrackScale.outerMeters(farthestMeters: farthest, metric: metric)
        return Canvas { context, size in
            let start = 24.0                                  // room for the figure
            let end = Double(size.width) - 6
            let line = 13.0
            func x(_ meters: Double) -> Double { start + (end - start) * min(max(meters / outer, 0), 1) }

            stroke(from: start, to: end, at: line, color: .white.opacity(0.18), width: 3, in: context)
            for step in 0...4 {
                let tick = start + (end - start) * Double(step) / 4
                var path = Path()
                path.move(to: CGPoint(x: tick, y: line + 7))
                path.addLine(to: CGPoint(x: tick, y: line + 11))
                context.stroke(path, with: .color(.white.opacity(0.35)), lineWidth: 1)
            }
            for (fraction, anchor) in [(0.5, UnitPoint.top), (1.0, UnitPoint.topTrailing)] {
                context.draw(
                    Text(verbatim: Formatting.shortDistance(meters: outer * fraction, metric: metric))
                        .font(.caption2).foregroundStyle(.white.opacity(0.7)),
                    at: CGPoint(x: fraction == 1 ? end + 6 : start + (end - start) * fraction, y: line + 13),
                    anchor: anchor
                )
            }
            context.draw(
                Text(Image(systemName: "figure.stand")).font(.system(size: 17)).foregroundStyle(Theme.sky),
                at: CGPoint(x: 9, y: line)
            )
            if let traveled {
                stroke(from: start, to: x(traveled), at: line, color: Theme.rose, width: 3, in: context)
            }
            for (index, meters) in measured.enumerated() {
                let isNewest = index == measured.count - 1 && traveled == nil
                let radius = isNewest ? 7.0 : 4.0
                let dot = CGRect(x: x(meters) - radius, y: line - radius, width: radius * 2, height: radius * 2)
                context.fill(Path(ellipseIn: dot), with: .color(Theme.ember.opacity(isNewest ? 1 : 0.55)))
            }
            if let traveled {
                drawFront(at: CGPoint(x: x(traveled), y: line), in: context)
            }
        }
    }

    /// Three short arcs, like a sound wave heading outward.
    private func drawFront(at point: CGPoint, in context: GraphicsContext) {
        for wave in 0..<3 {
            var arc = Path()
            arc.addArc(
                center: CGPoint(x: Double(point.x) - 12, y: Double(point.y)), radius: 6 + Double(wave) * 5,
                startAngle: .degrees(-38), endAngle: .degrees(38), clockwise: false
            )
            context.stroke(
                arc, with: .color(Theme.rose.opacity(0.5 + Double(wave) * 0.25)),
                style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
            )
        }
    }

    private func stroke(
        from start: Double, to end: Double, at y: Double, color: Color, width: Double, in context: GraphicsContext
    ) {
        var path = Path()
        path.move(to: CGPoint(x: start, y: y))
        path.addLine(to: CGPoint(x: end, y: y))
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }
}

/// Proof that the microphone hears something: bars that follow the loudness, and light up when a
/// bang is recognized.
struct MicrophoneMeter: View {
    /// 0...1
    let level: Double
    let bangDetected: Bool

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "mic.fill")
                .font(.footnote)
                .foregroundStyle(bangDetected ? Theme.rose : .white.opacity(0.7))
                .padding(.trailing, 2)
            ForEach(0..<5, id: \.self) { bar in
                Capsule()
                    .fill(level * 5 > Double(bar) ? Theme.rose : Color.white.opacity(0.22))
                    .frame(width: 3, height: 6 + CGFloat(bar) * 2.5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("マイクの音量"))
        .accessibilityValue(Text(verbatim: "\(Int((level * 100).rounded()))%"))
        .accessibilityIdentifier("microphone-meter")
    }
}

#Preview {
    ZStack {
        Color.black
        VStack(spacing: 30) {
            SoundTrack(measured: [], since: nil, metric: true)
            SoundTrack(measured: [1100, 1150], since: Date(), metric: true)
            SoundTrack(measured: [1100, 1150, 1060], since: nil, metric: true)
            MicrophoneMeter(level: 0.6, bangDetected: false)
        }
        .padding()
    }
}
