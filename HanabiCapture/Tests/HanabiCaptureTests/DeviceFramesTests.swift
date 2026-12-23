import Foundation
import XCTest
import HanabiCore
@testable import HanabiCapture

/// Checks the iOS-frame conversions against physical poses worked out by hand, not against the
/// implementation's own formulas.
final class DeviceFramesTests: XCTestCase {

    /// The device -> (north, west, up) attitude whose device axes point along the given
    /// north-west-up vectors, i.e. what Core Motion reports for that pose.
    private func attitude(x: Vector3, y: Vector3, z: Vector3) -> Quaternion {
        Quaternion(rotationMatrix: Matrix3(
            x.x, y.x, z.x,
            x.y, y.y, z.y,
            x.z, y.z, z.z
        ))
    }

    private let north = Vector3(1, 0, 0)
    private let west = Vector3(0, 1, 0)
    private let up = Vector3(0, 0, 1)

    private func assertAim(
        _ attitude: Quaternion, azimuth: Double, elevation: Double, line: UInt = #line
    ) {
        let aim = DeviceFrames.aim(deviceToENU: DeviceFrames.deviceToENU(trueNorthAttitude: attitude))
        let difference = (aim.azimuthDegrees - azimuth + 540).truncatingRemainder(dividingBy: 360) - 180
        XCTAssertEqual(difference, 0, accuracy: 1e-6, "azimuth", line: line)
        XCTAssertEqual(aim.elevationDegrees, elevation, accuracy: 1e-6, "elevation", line: line)
    }

    func testUprightPortraitPhoneAimsWhereItsBackFaces() {
        // Back facing north: screen faces south, top is up, right edge points east.
        assertAim(attitude(x: -west, y: up, z: -north), azimuth: 0, elevation: 0)
        // Back facing east: screen faces west, right edge points south.
        assertAim(attitude(x: -north, y: up, z: west), azimuth: 90, elevation: 0)
    }

    func testLandscapePhoneAimsTheSameWay() {
        // Back facing north, turned so the top points left (west) and the right edge up.
        assertAim(attitude(x: up, y: west, z: -north), azimuth: 0, elevation: 0)
    }

    func testTiltedBackAimsUpward() {
        // Facing north, back raised 30 degrees above the horizon.
        let c = cos(30 * Double.pi / 180), s = sin(30 * Double.pi / 180)
        assertAim(
            attitude(x: -west, y: Vector3(-s, 0, c), z: Vector3(-c, 0, -s)), azimuth: 0, elevation: 30)
    }

    /// Portrait, back facing north. The native buffer is landscape: its left edge is the top of
    /// the portrait picture and its top edge is the picture's right side.
    func testOffCenterPixelsMapToTheRightSideOfTheSky() {
        let deviceToENU = DeviceFrames.deviceToENU(trueNorthAttitude: attitude(x: -west, y: up, z: -north))
        let k = CameraIntrinsics(fx: 1000, fy: 1000, cx: 960, cy: 540, width: 1920, height: 1080)
        func ray(_ u: Double, _ v: Double) -> Vector3 {
            LineOfSight.enuRay(
                cameraRay: CameraRaySolver.cameraRay(from: ImagePoint(u: u, v: v), intrinsics: k),
                cameraToDevice: DeviceFrames.backCameraToDevice, deviceToENU: deviceToENU
            )
        }
        XCTAssertGreaterThan(LineOfSight.elevationDegrees(enuRay: ray(100, 540)), 30, "buffer left is up")
        XCTAssertEqual(LineOfSight.azimuthDegrees(enuRay: ray(960, 0)), 28.369, accuracy: 0.01, "buffer top is east")
    }

    func testIntrinsicMatrixSkipsColumnPadding() throws {
        // Columns of a matrix_float3x3, each padded to four floats; the padding is garbage.
        let floats: [Float32] = [1500, 0, 0, 99, 0, 1510, 0, 98, 961, 541, 1, 97]
        let data = floats.withUnsafeBytes { Data($0) }
        let k = try XCTUnwrap(CameraIntrinsicsReader.parse(matrix: data, width: 1920, height: 1080))
        XCTAssertEqual(k, CameraIntrinsics(fx: 1500, fy: 1510, cx: 961, cy: 541, width: 1920, height: 1080))
        XCTAssertNil(CameraIntrinsicsReader.parse(matrix: Data(count: 48), width: 1920, height: 1080))
        XCTAssertNil(CameraIntrinsicsReader.parse(matrix: Data(count: 36), width: 1920, height: 1080))
    }

    func testApproximateIntrinsicsMatchTheFieldOfView() throws {
        let k = try XCTUnwrap(CameraIntrinsicsReader.approximate(
            horizontalFieldOfViewDegrees: 90, width: 1920, height: 1080))
        XCTAssertEqual(k.fx, 960, accuracy: 1e-9)
        XCTAssertEqual(k.cy, 540, accuracy: 1e-9)
        XCTAssertNil(CameraIntrinsicsReader.approximate(horizontalFieldOfViewDegrees: 0, width: 1920, height: 1080))
    }

    func testAttitudeHistoryCanOutlastTheOtherBuffers() {
        var timeline = SynchronizedTimeline(capacity: 2, attitudeCapacity: 5)
        for second in 0..<5 {
            timeline.recordAttitude(.identity, at: CaptureTimestamp(seconds: Double(second)))
        }
        XCTAssertEqual(timeline.attitude.count, 5)
        XCTAssertEqual(timeline.location.capacity, 2)
    }
}
