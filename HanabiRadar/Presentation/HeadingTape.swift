import SwiftUI
import HanabiCore

/// Where the camera points right now. Its own object, so many updates a second redraw only
/// the compass and the sky markers, not the whole measurement screen.
@MainActor
final class AimModel: ObservableObject {
    struct Aim: Equatable {
        var azimuthDegrees: Double
        var elevationDegrees: Double
    }

    /// What it takes to place a direction in the camera picture.
    struct Pose: Equatable {
        var deviceToENU: Quaternion
        var intrinsics: CameraIntrinsics
    }

    @Published private(set) var aim: Aim?
    @Published private(set) var pose: Pose?
    /// Measured bursts, oldest first, and the flash whose bang is still on its way.
    @Published private(set) var markers: [SkyMarker] = []
    @Published private(set) var pendingDirection: Vector3?
    /// Where the plan made before the show puts the launch site.
    @Published private(set) var plannedDirection: Vector3?

    func update(_ new: Aim?, pose newPose: Pose?) {
        if aim != new { aim = new }
        if pose != newPose { pose = newPose }
    }

    func show(planned new: Vector3?) {
        if plannedDirection != new { plannedDirection = new }
    }

    func show(markers new: [SkyMarker], pending: Vector3?) {
        if markers != new { markers = new }
        if pendingDirection != pending { pendingDirection = pending }
    }
}

/// Which marks a compass strip shows. Pure, so it is unit-tested apart from the drawing.
enum HeadingScale {
    struct Mark: Equatable {
        /// 0..<360
        var degrees: Int
        /// -0.5...0.5 of the strip's width, from its middle.
        var position: Double
    }

    static func marks(centerDegrees: Double, spanDegrees: Double = 90, every step: Int = 15) -> [Mark] {
        guard centerDegrees.isFinite, spanDegrees > 0, step > 0 else { return [] }
        let first = Int(((centerDegrees - spanDegrees / 2) / Double(step)).rounded(.up))
        let last = Int(((centerDegrees + spanDegrees / 2) / Double(step)).rounded(.down))
        guard first <= last else { return [] }
        return (first...last).map { index in
            let degrees = index * step
            return Mark(
                degrees: ((degrees % 360) + 360) % 360,
                position: (Double(degrees) - centerDegrees) / spanDegrees
            )
        }
    }
}

/// One slim line: the compass direction, a sliding strip like a viewfinder's, and the angle above
/// the horizon.
struct HeadingTape: View {
    @ObservedObject var model: AimModel

    var body: some View {
        if let aim = model.aim {
            HStack(spacing: 10) {
                Text(verbatim: Formatting.azimuth(aim.azimuthDegrees))
                    .frame(minWidth: 72, alignment: .leading)
                strip(aim)
                    .frame(height: 26)
                Label {
                    Text(verbatim: String(format: "%.0f°", aim.elevationDegrees))
                } icon: {
                    Image(systemName: "angle")
                }
                .labelStyle(.titleAndIcon)
                .frame(minWidth: 56, alignment: .trailing)
                .accessibilityLabel(Text("仰角 \(String(format: "%.0f°", aim.elevationDegrees))"))
            }
            .font(.footnote.weight(.semibold).monospacedDigit())
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.vertical, 8)
            .padding(.horizontal, 14)
            .frame(maxWidth: 520)
            .background(.black.opacity(0.5), in: Capsule())
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("aim-readout")
        }
    }

    private func strip(_ aim: AimModel.Aim) -> some View {
        Canvas { context, size in
            let width = Double(size.width)
            let height = Double(size.height)
            for mark in HeadingScale.marks(centerDegrees: aim.azimuthDegrees, every: 5) {
                let x = width * (0.5 + mark.position)
                let isNamed = mark.degrees.isMultiple(of: 45)
                // Gone before the ends, where a name would be cut in half.
                let fade = max(1 - abs(mark.position) * 2.4, 0)
                var tick = Path()
                tick.move(to: CGPoint(x: x, y: height))
                tick.addLine(to: CGPoint(x: x, y: height - (isNamed ? 8 : 5)))
                context.stroke(tick, with: .color(.white.opacity(0.75 * fade)), lineWidth: isNamed ? 2 : 1)
                if isNamed {
                    context.draw(
                        Text(verbatim: Formatting.compassName(Double(mark.degrees)))
                            .font(.caption2.bold()).foregroundStyle(.white.opacity(fade)),
                        at: CGPoint(x: x, y: height - 17)
                    )
                }
            }
            var pointer = Path()
            pointer.move(to: CGPoint(x: width / 2, y: height - 9))
            pointer.addLine(to: CGPoint(x: width / 2, y: height))
            context.stroke(pointer, with: .color(Theme.ember), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}
