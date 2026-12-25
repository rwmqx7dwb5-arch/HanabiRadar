import SwiftUI
import AVFoundation
import HanabiCore
import HanabiCapture

/// A burst pinned to the sky, so it can be drawn over the camera picture wherever the phone points.
struct SkyMarker: Equatable, Identifiable {
    /// 1-based position in the session.
    let id: Int
    /// Unit vector from the user to the burst: east, north, up.
    let direction: Vector3
    let distanceMeters: Double
}

/// Between a point in the camera picture and a direction in the sky. Pure, so it is unit-tested.
/// Both ways use the frames the estimator uses, so a marker lands exactly where the flash was seen.
enum SkyProjection {
    struct Place: Equatable {
        /// Where it is in the camera picture, or nil when it is outside.
        var point: NormalizedPoint?
        /// Which way it lies from the middle of the picture (unit length, image right and down).
        var towardX: Double
        var towardY: Double
    }

    static func direction(
        of point: NormalizedPoint, intrinsics: CameraIntrinsics, deviceToENU: Quaternion
    ) -> Vector3 {
        LineOfSight.enuRay(
            cameraRay: CameraRaySolver.cameraRay(
                from: ImagePoint(u: point.x * intrinsics.width, v: point.y * intrinsics.height),
                intrinsics: intrinsics
            ),
            cameraToDevice: DeviceFrames.backCameraToDevice, deviceToENU: deviceToENU
        )
    }

    static func locate(_ direction: Vector3, intrinsics: CameraIntrinsics, deviceToENU: Quaternion) -> Place {
        let inDevice = deviceToENU.normalized().conjugate.act(on: direction)
        let ray = DeviceFrames.backCameraToDevice.conjugate.act(on: inDevice)
        let sideways = (ray.x * ray.x + ray.y * ray.y).squareRoot()
        var place = Place(
            point: nil,
            towardX: sideways > 1e-9 ? ray.x / sideways : 1, towardY: sideways > 1e-9 ? ray.y / sideways : 0
        )
        // Behind the camera the projection would mirror the point back into the picture.
        guard ray.z > 1e-3, intrinsics.width > 0, intrinsics.height > 0 else { return place }
        let x = (intrinsics.fx * ray.x / ray.z + intrinsics.cx) / intrinsics.width
        let y = (intrinsics.fy * ray.y / ray.z + intrinsics.cy) / intrinsics.height
        if (0...1).contains(x), (0...1).contains(y) { place.point = NormalizedPoint(x: x, y: y) }
        return place
    }
}

/// Where a point of the camera picture appears on screen when there is no preview layer to ask:
/// the 16:9 sensor picture fills the view, turned upright when the view is taller than wide.
enum PreviewGeometry {
    static func point(_ point: NormalizedPoint, in size: CGSize) -> CGPoint {
        let isPortrait = size.height >= size.width
        let (contentWidth, contentHeight) = isPortrait ? (9.0, 16.0) : (16.0, 9.0)
        let scale = max(Double(size.width) / contentWidth, Double(size.height) / contentHeight)
        let x = isPortrait ? 1 - point.y : point.x
        let y = isPortrait ? point.x : point.y
        return CGPoint(
            x: Double(size.width) / 2 + (x - 0.5) * contentWidth * scale,
            y: Double(size.height) / 2 + (y - 0.5) * contentHeight * scale
        )
    }
}

/// Asks the live preview where a point of the camera picture is on screen; it knows about
/// rotation and cropping. Falls back to `PreviewGeometry` without a camera.
@MainActor
final class PreviewProjector {
    weak var layer: AVCaptureVideoPreviewLayer?

    func viewPoint(_ point: NormalizedPoint, in size: CGSize) -> CGPoint {
        guard let layer, layer.connection != nil else { return PreviewGeometry.point(point, in: size) }
        return layer.layerPointConverted(fromCaptureDevicePoint: CGPoint(x: point.x, y: point.y))
    }
}

/// The measured bursts over the camera picture: the newest with its distance, earlier ones as
/// dots, and a ring where a flash was seen whose bang is still on its way. When the place to
/// watch is out of the picture, an arrow points back to it.
struct SkyOverlay: View {
    @ObservedObject var model: AimModel
    let projector: PreviewProjector
    let metric: Bool
    /// How far from the middle the arrow sits.
    let arrowRadius: CGFloat

    private static let earlierShown = 12

    var body: some View {
        GeometryReader { geometry in
            if let pose = model.pose {
                ZStack {
                    ForEach(model.markers.dropLast().suffix(Self.earlierShown)) { marker in
                        if let point = screenPoint(marker.direction, pose, geometry.size) {
                            Circle()
                                .fill(Theme.ember.opacity(0.55))
                                .frame(width: 8, height: 8)
                                .position(point)
                                .accessibilityHidden(true)
                        }
                    }
                    if let newest = model.markers.last,
                       let point = screenPoint(newest.direction, pose, geometry.size) {
                        // Steps back, but stays readable, while the next bang is awaited.
                        NewestMarker(distance: Formatting.roughDistance(meters: newest.distanceMeters, metric: metric))
                            .opacity(model.pendingDirection == nil ? 1 : 0.6)
                            .position(point)
                    }
                    if let pending = model.pendingDirection {
                        if let point = screenPoint(pending, pose, geometry.size) {
                            Circle()
                                .strokeBorder(Theme.rose, lineWidth: 2.5)
                                .frame(width: 44, height: 44)
                                .position(point)
                                .accessibilityHidden(true)
                        }
                    }
                    // Only until the first firework shows where they really are.
                    if model.markers.isEmpty, model.pendingDirection == nil, let planned = model.plannedDirection,
                       let point = screenPoint(planned, pose, geometry.size) {
                        PlannedMarker()
                            .position(point)
                    }
                    if let target = model.pendingDirection ?? model.markers.last?.direction ?? model.plannedDirection,
                       screenPoint(target, pose, geometry.size) == nil {
                        arrow(toward: target, pose, geometry.size)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }

    /// Nil when it is out of view, including the part of the picture the screen crops away.
    private func screenPoint(_ direction: Vector3, _ pose: AimModel.Pose, _ size: CGSize) -> CGPoint? {
        let place = SkyProjection.locate(direction, intrinsics: pose.intrinsics, deviceToENU: pose.deviceToENU)
        guard let point = place.point.map({ projector.viewPoint($0, in: size) }) else { return nil }
        return CGRect(origin: .zero, size: size).insetBy(dx: 12, dy: 12).contains(point) ? point : nil
    }

    private func arrow(toward direction: Vector3, _ pose: AimModel.Pose, _ size: CGSize) -> some View {
        let place = SkyProjection.locate(direction, intrinsics: pose.intrinsics, deviceToENU: pose.deviceToENU)
        // Through the projector, so it is right in every orientation.
        let from = projector.viewPoint(NormalizedPoint(x: 0.5, y: 0.5), in: size)
        let to = projector.viewPoint(
            NormalizedPoint(x: 0.5 + place.towardX * 0.1, y: 0.5 + place.towardY * 0.1 * 16 / 9), in: size
        )
        let angle = atan2(Double(to.y - from.y), Double(to.x - from.x))
        return Image(systemName: "chevron.right.2")
            .font(.title.bold())
            .foregroundStyle(Theme.ember)
            .shadow(color: .black, radius: 4)
            .rotationEffect(.radians(angle))
            .position(
                x: size.width / 2 + arrowRadius * CGFloat(cos(angle)),
                y: size.height / 2 + arrowRadius * CGFloat(sin(angle))
            )
            .accessibilityLabel(
                model.markers.isEmpty && model.pendingDirection == nil
                    ? Text("打ち上げ場所は画面の外です") : Text("花火は画面の外です")
            )
            .accessibilityIdentifier("sky-arrow")
    }
}

/// Where to expect the first firework. A dashed ring, as nothing has been measured there.
private struct PlannedMarker: View {
    var body: some View {
        Circle()
            .strokeBorder(Theme.sky, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
            .frame(width: 56, height: 56)
            .overlay(alignment: .bottom) {
                Text("下見した打ち上げ場所")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.6), in: Capsule())
                    .fixedSize()
                    .offset(y: 28)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("planned-marker")
    }
}

/// A dot on the burst with its distance above it.
private struct NewestMarker: View {
    let distance: String

    var body: some View {
        Circle()
            .fill(Theme.ember)
            .overlay(Circle().strokeBorder(.white, lineWidth: 2))
            .frame(width: 16, height: 16)
            .overlay(alignment: .bottom) {
                Text(verbatim: distance)
                    .font(.subheadline.bold().monospacedDigit())
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Theme.ember, in: Capsule())
                    .fixedSize()
                    .offset(y: -24)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("sky-marker")
    }
}
