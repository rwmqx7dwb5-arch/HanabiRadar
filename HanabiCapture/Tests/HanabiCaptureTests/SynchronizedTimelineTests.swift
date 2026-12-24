import XCTest
import Foundation
import HanabiCore
@testable import HanabiCapture

final class SynchronizedTimelineTests: XCTestCase {

    func testAttitudeInterpolation() {
        var timeline = SynchronizedTimeline(capacity: 100)
        timeline.recordAttitude(.identity, at: CaptureTimestamp(seconds: 0))
        timeline.recordAttitude(
            Quaternion(axis: Vector3(0, 0, 1), angle: .pi / 2),
            at: CaptureTimestamp(seconds: 2)
        )
        let q = timeline.interpolatedAttitude(at: CaptureTimestamp(seconds: 1))
        let r = q!.act(on: Vector3(1, 0, 0))
        XCTAssertEqual(r.x, cos(Double.pi / 4), accuracy: 1e-6)
        XCTAssertEqual(r.y, sin(Double.pi / 4), accuracy: 1e-6)
    }

    private func fix(_ latitude: Double, accuracy: Double, vertical: Double = 8) -> LocationSample {
        LocationSample(
            coordinate: GeodeticCoordinate(latitude: latitude, longitude: 139, altitude: 0),
            horizontalAccuracy: accuracy, verticalAccuracy: vertical
        )
    }

    func testTheObserverIsTheSharpestRecentFixNotTheNearest() {
        var timeline = SynchronizedTimeline(capacity: 100)
        timeline.recordLocation(fix(35, accuracy: 300), at: CaptureTimestamp(seconds: 0))
        timeline.recordLocation(fix(36, accuracy: 5), at: CaptureTimestamp(seconds: 20))
        timeline.recordLocation(fix(37, accuracy: 5), at: CaptureTimestamp(seconds: 1000))
        func latitude(_ seconds: Double) -> Double? {
            timeline.observerFix(at: CaptureTimestamp(seconds: seconds))?.value.coordinate.latitude
        }
        XCTAssertEqual(latitude(1), 36)
        XCTAssertEqual(latitude(990), 37, "the user may have moved since")
        XCTAssertEqual(latitude(500), 36, "an old fix is better than none")
    }

    func testTheObserverPrefersAKnownAltitudeAndSkipsInvalidFixes() {
        var timeline = SynchronizedTimeline(capacity: 100)
        XCTAssertNil(timeline.observerFix(at: CaptureTimestamp(seconds: 0)))
        timeline.recordLocation(fix(35, accuracy: -1), at: CaptureTimestamp(seconds: 0))
        XCTAssertNil(timeline.observerFix(at: CaptureTimestamp(seconds: 0)))
        timeline.recordLocation(fix(36, accuracy: 5, vertical: -1), at: CaptureTimestamp(seconds: 1))
        timeline.recordLocation(fix(37, accuracy: 10), at: CaptureTimestamp(seconds: 2))
        XCTAssertEqual(timeline.observerFix(at: CaptureTimestamp(seconds: 1))?.value.coordinate.latitude, 37)
    }

    func testNearestLocationWithLag() {
        var timeline = SynchronizedTimeline(capacity: 100)
        let a = LocationSample(
            coordinate: GeodeticCoordinate(latitude: 35, longitude: 139, altitude: 0),
            horizontalAccuracy: 5, verticalAccuracy: 8
        )
        let b = LocationSample(
            coordinate: GeodeticCoordinate(latitude: 36, longitude: 140, altitude: 0),
            horizontalAccuracy: 5, verticalAccuracy: 8
        )
        timeline.recordLocation(a, at: CaptureTimestamp(seconds: 0))
        timeline.recordLocation(b, at: CaptureTimestamp(seconds: 10))

        let near = timeline.nearestLocation(at: CaptureTimestamp(seconds: 2))
        XCTAssertEqual(near?.sample, a)
        XCTAssertEqual(near?.lagSeconds ?? -1, 2, accuracy: 1e-9)

        let near2 = timeline.nearestLocation(at: CaptureTimestamp(seconds: 8))
        XCTAssertEqual(near2?.sample, b)
        XCTAssertEqual(near2?.lagSeconds ?? -1, 2, accuracy: 1e-9)
    }

    func testHeadingAndPrune() {
        var timeline = SynchronizedTimeline(capacity: 100)
        timeline.recordHeading(HeadingSample(trueHeadingDegrees: 90, accuracyDegrees: 3), at: CaptureTimestamp(seconds: 0))
        timeline.recordHeading(HeadingSample(trueHeadingDegrees: 100, accuracyDegrees: 3), at: CaptureTimestamp(seconds: 5))

        XCTAssertEqual(timeline.nearestHeading(at: CaptureTimestamp(seconds: 4))?.sample.trueHeadingDegrees, 100)

        timeline.prune(olderThan: CaptureTimestamp(seconds: 3))
        XCTAssertEqual(timeline.heading.count, 1)
        XCTAssertEqual(timeline.heading.oldest?.time.seconds, 5)
    }

    func testTurnBetweenTwoMoments() throws {
        var timeline = SynchronizedTimeline(capacity: 10)
        XCTAssertNil(timeline.turnDegrees(from: CaptureTimestamp(seconds: 0), to: CaptureTimestamp(seconds: 1)))
        timeline.recordAttitude(.identity, at: CaptureTimestamp(seconds: 0))
        timeline.recordAttitude(
            Quaternion(axis: Vector3(0, 0, 1), angle: .pi / 6), at: CaptureTimestamp(seconds: 1)
        )
        let turn = try XCTUnwrap(
            timeline.turnDegrees(from: CaptureTimestamp(seconds: 0), to: CaptureTimestamp(seconds: 0.5))
        )
        XCTAssertEqual(turn, 15, accuracy: 0.01)
    }
}
