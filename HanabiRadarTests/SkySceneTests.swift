import XCTest
@testable import HanabiRadar

/// Where things land in the scene, seen from every side.
final class SkySceneTests: XCTestCase {
    private let size = CGSize(width: 390, height: 300)

    private func burst(_ id: Int = 1, azimuth: Double, horizontal: Double, elevation: Double) -> BurstSummary {
        let distance = horizontal / cos(elevation * .pi / 180)
        return BurstSummary(
            id: id, distanceMeters: distance, distanceLow95: distance, distanceHigh95: distance,
            horizontalMeters: horizontal, heightMeters: distance * sin(elevation * .pi / 180),
            isHeightAboveGround: false, azimuthDegrees: azimuth, elevationDegrees: elevation,
            confidence: 0.9, confidenceLevel: "high"
        )
    }

    private func points(
        _ layout: SceneLayout, _ camera: SceneCamera
    ) -> (user: CGPoint, burst: CGPoint, projection: SceneProjection) {
        let projection = layout.projection(camera, size: size)
        return (projection.point(.init()), projection.point(SceneLayout.position(layout.bursts[0])), projection)
    }

    func testFromAboveNorthIsUpAndEastIsRight() {
        let north = points(SceneLayout(bursts: [burst(azimuth: 0, horizontal: 1000, elevation: 20)]),
                           SceneCamera(headingDegrees: 0, pitchDegrees: 90))
        XCTAssertEqual(north.burst.x, north.user.x, accuracy: 1e-6)
        XCTAssertLessThan(north.burst.y, north.user.y)
        let east = points(SceneLayout(bursts: [burst(azimuth: 90, horizontal: 1000, elevation: 20)]),
                          SceneCamera(headingDegrees: 0, pitchDegrees: 90))
        XCTAssertGreaterThan(east.burst.x, east.user.x)
        XCTAssertEqual(east.burst.y, east.user.y, accuracy: 1e-6)
    }

    func testTheSideViewShowsTheTrueAngleWithTheUserOnTheLeft() {
        for azimuth in [0.0, 45, 200, 359] {
            let layout = SceneLayout(bursts: [burst(azimuth: azimuth, horizontal: 900, elevation: 30)])
            let seen = points(layout, SceneViewpoint.side.camera(for: layout))
            let right = Double(seen.burst.x - seen.user.x)
            let up = Double(seen.user.y - seen.burst.y)
            XCTAssertGreaterThan(right, 0)
            XCTAssertEqual(atan2(up, right) * 180 / .pi, 30, accuracy: 1e-6)
        }
    }

    func testEverythingFitsFromEverySide() {
        let sessions = [
            [burst(azimuth: 45, horizontal: 1300, elevation: 25), burst(2, azimuth: 300, horizontal: 700, elevation: 40)],
            [burst(azimuth: 10, horizontal: 80, elevation: 75)],
            [burst(azimuth: 120, horizontal: 4000, elevation: 3)],
        ]
        for bursts in sessions {
            let layout = SceneLayout(bursts: bursts)
            for heading in stride(from: 0.0, to: 360, by: 30) {
                for pitch in [0.0, 24, 60, 90] {
                    let projection = layout.projection(
                        SceneCamera(headingDegrees: heading, pitchDegrees: pitch), size: size
                    )
                    for position in bursts.map(SceneLayout.position) + [.init()] {
                        let point = projection.point(position)
                        XCTAssertTrue(
                            CGRect(origin: .zero, size: size).insetBy(dx: 30, dy: 30).contains(point), "\(point)"
                        )
                    }
                }
            }
        }
    }

    func testRangeRingsMatchDistances() {
        let layout = SceneLayout(bursts: [burst(azimuth: 70, horizontal: 1000, elevation: 20)])
        let seen = points(layout, SceneCamera(headingDegrees: 0, pitchDegrees: 90))
        let ring = seen.projection.groundCircle(around: .init(), radius: 1000)
        let distance = hypot(Double(seen.burst.x - seen.user.x), Double(seen.burst.y - seen.user.y))
        XCTAssertEqual(Double(ring.width) / 2, distance, accuracy: 1e-6)
        XCTAssertEqual(ring.width, ring.height, accuracy: 1e-6)
    }

    func testDegenerateSessionsStayFinite() {
        for bursts in [[], [burst(azimuth: 0, horizontal: 0, elevation: 0)]] {
            let point = SceneLayout(bursts: bursts)
                .projection(SceneCamera(headingDegrees: 0, pitchDegrees: 24), size: size).point(.init())
            XCTAssertTrue(point.x.isFinite && point.y.isFinite)
        }
    }

    func testReplayProgress() {
        XCTAssertEqual(SceneReplay(elapsed: 1, delay: 4).traveled, 0.25, accuracy: 1e-9)
        XCTAssertTrue(SceneReplay(elapsed: 4, delay: 4).hasArrived)
        XCTAssertEqual(SceneReplay(elapsed: 1, delay: 0).traveled, 1)
    }
}
