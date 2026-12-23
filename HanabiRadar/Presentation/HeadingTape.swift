import SwiftUI

/// Where the camera points right now. Its own object, so a dozen updates a second redraw only
/// the compass and not the whole measurement screen.
@MainActor
final class AimModel: ObservableObject {
    struct Aim: Equatable {
        var azimuthDegrees: Double
        var elevationDegrees: Double
    }

    @Published private(set) var aim: Aim?

    func update(_ new: Aim?) {
        if aim != new { aim = new }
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

/// A sliding compass strip, like a viewfinder's, with the elevation angle next to it.
struct HeadingTape: View {
    @ObservedObject var model: AimModel

    var body: some View {
        if let aim = model.aim {
            VStack(spacing: 4) {
                strip(aim)
                    .frame(height: 34)
                HStack(spacing: 14) {
                    Label {
                        Text(verbatim: Formatting.azimuth(aim.azimuthDegrees))
                    } icon: {
                        Image(systemName: "location.north.line.fill")
                    }
                    Label {
                        Text("仰角 \(String(format: "%.0f°", aim.elevationDegrees))")
                    } icon: {
                        Image(systemName: "angle")
                    }
                }
                .font(.footnote.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 12)
            .frame(maxWidth: 520)
            .background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 18))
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
                let fade = 1 - abs(mark.position) * 1.6      // fades out toward both ends
                var tick = Path()
                tick.move(to: CGPoint(x: x, y: height))
                tick.addLine(to: CGPoint(x: x, y: height - (isNamed ? 11 : 6)))
                context.stroke(tick, with: .color(.white.opacity(0.75 * fade)), lineWidth: isNamed ? 2 : 1)
                if isNamed {
                    context.draw(
                        Text(verbatim: Formatting.compassName(Double(mark.degrees)))
                            .font(.footnote.bold()).foregroundStyle(.white.opacity(fade)),
                        at: CGPoint(x: x, y: height - 21)
                    )
                }
            }
            var pointer = Path()
            pointer.move(to: CGPoint(x: width / 2, y: height - 15))
            pointer.addLine(to: CGPoint(x: width / 2, y: height))
            context.stroke(pointer, with: .color(Theme.ember), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}
