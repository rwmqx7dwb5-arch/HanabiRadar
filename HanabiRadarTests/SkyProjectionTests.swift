import XCTest
import HanabiCore
import HanabiCapture
@testable import HanabiRadar

/// Markers must land where the flash was seen, however the phone has moved since.
final class SkyProjectionTests: XCTestCase {

    private let intrinsics = CameraIntrinsics(fx: 1600, fy: 1600, cx: 960, cy: 540, width: 1920, height: 1080)

    /// The phone upright, looking along the horizon.
    private func upright(azimuthDegrees: Double) -> Quaternion {
        let azimuth = azimuthDegrees * .pi / 180
        let towardUser = Vector3(-sin(azimuth), -cos(azimuth), 0)
        let right = Vector3(cos(azimuth), -sin(azimuth), 0)
        return Quaternion(rotationMatrix: Matrix3.columns(right, towardUser.cross(right), towardUser))
    }

    func testAMarkerReturnsToWhereTheFlashWasSeen() throws {
        for attitude in [upright(azimuthDegrees: 0), upright(azimuthDegrees: 200), DemoCaptureBackend.deviceToENU] {
            let seen = NormalizedPoint(x: 0.3, y: 0.7)
            let direction = SkyProjection.direction(of: seen, intrinsics: intrinsics, deviceToENU: attitude)
            let place = SkyProjection.locate(direction, intrinsics: intrinsics, deviceToENU: attitude)
            let point = try XCTUnwrap(place.point)
            XCTAssertEqual(point.x, seen.x, accuracy: 1e-6)
            XCTAssertEqual(point.y, seen.y, accuracy: 1e-6)
        }
    }

    func testTurningRightMovesTheMarkerLeftOnScreen() throws {
        let north = Vector3(0, 1, 0)
        let size = CGSize(width: 390, height: 844)
        let place = SkyProjection.locate(north, intrinsics: intrinsics, deviceToENU: upright(azimuthDegrees: 8))
        let point = PreviewGeometry.point(try XCTUnwrap(place.point), in: size)
        XCTAssertLessThan(point.x, size.width / 2 - 20)
        XCTAssertEqual(point.y, size.height / 2, accuracy: 1)
    }

    func testABurstHigherUpIsHigherOnScreen() throws {
        let raised = Vector3(0, cos(0.1), sin(0.1))
        let size = CGSize(width: 390, height: 844)
        let place = SkyProjection.locate(raised, intrinsics: intrinsics, deviceToENU: upright(azimuthDegrees: 0))
        let point = PreviewGeometry.point(try XCTUnwrap(place.point), in: size)
        XCTAssertLessThan(point.y, size.height / 2 - 20)
        XCTAssertEqual(point.x, size.width / 2, accuracy: 1)
    }

    func testOutOfViewSaysWhichWayToTurn() {
        // The burst is north, the phone looks east: turn left. Image down is the screen's left.
        let place = SkyProjection.locate(
            Vector3(0, 1, 0), intrinsics: intrinsics, deviceToENU: upright(azimuthDegrees: 90)
        )
        XCTAssertNil(place.point)
        XCTAssertEqual(place.towardY, 1, accuracy: 1e-6)

        let behind = SkyProjection.locate(
            Vector3(0, 1, 0), intrinsics: intrinsics, deviceToENU: upright(azimuthDegrees: 180)
        )
        XCTAssertNil(behind.point, "never mirrored into the picture")
    }

    func testThePracticeShowIsHeldUprightTowardTheFireworks() {
        let aim = DeviceFrames.aim(deviceToENU: DemoCaptureBackend.deviceToENU)
        XCTAssertEqual(aim.azimuthDegrees, 45, accuracy: 1e-6)
        XCTAssertEqual(aim.elevationDegrees, 13, accuracy: 1e-6)
        let right = DemoCaptureBackend.deviceToENU.act(on: Vector3(1, 0, 0))
        XCTAssertEqual(right.z, 0, accuracy: 1e-9, "level")
    }

    func testThePictureFillsTheScreen() {
        for size in [CGSize(width: 390, height: 844), CGSize(width: 844, height: 390)] {
            let corners = [(0.0, 0.0), (1.0, 1.0)].map {
                PreviewGeometry.point(NormalizedPoint(x: $0.0, y: $0.1), in: size)
            }
            XCTAssertLessThanOrEqual(min(corners[0].x, corners[1].x), 1e-6)
            XCTAssertLessThanOrEqual(min(corners[0].y, corners[1].y), 1e-6)
            XCTAssertGreaterThanOrEqual(max(corners[0].x, corners[1].x), size.width - 1e-6)
            XCTAssertGreaterThanOrEqual(max(corners[0].y, corners[1].y), size.height - 1e-6)
        }
    }
}
