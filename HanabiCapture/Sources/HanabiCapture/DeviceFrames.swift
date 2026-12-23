import Foundation
import HanabiCore

/// The fixed rotations between the frames iOS reports in and the ones the estimator uses.
public enum DeviceFrames {

    /// Back-camera pixel axes (+x right, +y down, +z into the scene, in the sensor's native
    /// unrotated landscape buffer) to device axes (+x right, +y up along the portrait screen,
    /// +z out of the screen). The native buffer is upright when the device's top points left,
    /// so image right is device -y, image down is device -x, and the scene is behind the
    /// screen at device -z. That is a half turn about (1, -1, 0).
    public static let backCameraToDevice = Quaternion(axis: Vector3(1, -1, 0), angle: Double.pi)

    /// Core Motion attitude in the `xTrueNorthZVertical` reference frame (+x north, +y west,
    /// +z up) to the estimator's device -> East-North-Up rotation: a quarter turn about up.
    public static func deviceToENU(trueNorthAttitude attitude: Quaternion) -> Quaternion {
        (Quaternion(axis: Vector3(0, 0, 1), angle: Double.pi / 2) * attitude).normalized()
    }

    /// Where the middle of the back camera points, for a live readout.
    public static func aim(deviceToENU: Quaternion) -> (azimuthDegrees: Double, elevationDegrees: Double) {
        let ray = LineOfSight.enuRay(
            cameraRay: Vector3(0, 0, 1), cameraToDevice: backCameraToDevice, deviceToENU: deviceToENU
        )
        return (LineOfSight.azimuthDegrees(enuRay: ray), LineOfSight.elevationDegrees(enuRay: ray))
    }
}

/// Builds camera intrinsics from what AVFoundation delivers.
public enum CameraIntrinsicsReader {

    /// Parses the sample-buffer attachment, a `matrix_float3x3`: three columns, each padded to
    /// four `Float32`s (48 bytes). K = [fx 0 cx; 0 fy cy; 0 0 1]. Nil when it isn't usable.
    public static func parse(matrix raw: Data, width: Double, height: Double) -> CameraIntrinsics? {
        let stride = MemoryLayout<Float32>.stride
        guard raw.count >= stride * 12 else { return nil }
        func element(column: Int, row: Int) -> Double {
            raw.withUnsafeBytes {
                Double($0.loadUnaligned(fromByteOffset: (column * 4 + row) * stride, as: Float32.self))
            }
        }
        let k = CameraIntrinsics(
            fx: element(column: 0, row: 0), fy: element(column: 1, row: 1),
            cx: element(column: 2, row: 0), cy: element(column: 2, row: 1),
            width: width, height: height
        )
        guard k.fx.isFinite, k.fy.isFinite, k.cx.isFinite, k.cy.isFinite, k.fx > 0, k.fy > 0 else { return nil }
        return k
    }

    /// Approximation for when no matrix is delivered: square pixels, centered principal point.
    public static func approximate(
        horizontalFieldOfViewDegrees fov: Double, width: Double, height: Double
    ) -> CameraIntrinsics? {
        guard fov > 0, fov < 180, width > 0, height > 0 else { return nil }
        let focal = width / 2 / tan(fov * Double.pi / 360)
        return CameraIntrinsics(fx: focal, fy: focal, cx: width / 2, cy: height / 2, width: width, height: height)
    }
}
