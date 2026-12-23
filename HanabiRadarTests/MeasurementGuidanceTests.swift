import XCTest
import HanabiCapture
@testable import HanabiRadar

/// What the measurement screen tells the user to do, and the result diagram's geometry.
final class MeasurementGuidanceTests: XCTestCase {

    private func phase(
        _ stage: CaptureStage = .running, _ capability: MeasurementCapability = .full,
        flashes: Int = 0, bangs: Int = 0, analyzing: Bool = false
    ) -> MeasurementPhase {
        .resolve(
            stage: stage, capability: capability, flashCount: flashes, bangCount: bangs, analyzing: analyzing
        )
    }

    func testNormalFlow() {
        XCTAssertEqual(phase(.preparing), .preparing)
        XCTAssertEqual(phase(), .waitingForFlash)
        XCTAssertEqual(phase(bangs: 2), .waitingForFlash, "a bang alone can't be paired")
        XCTAssertEqual(phase(flashes: 1), .waitingForBang)
        XCTAssertEqual(phase(flashes: 1, bangs: 1), .ready)
        XCTAssertEqual(phase(flashes: 1, bangs: 1, analyzing: true), .analyzing)
    }

    func testCameraDenialIsNotReportedAsAGenericFailure() {
        XCTAssertEqual(phase(.failed, .unavailable), .cameraBlocked)
        XCTAssertEqual(phase(.failed), .failed)
    }

    func testMicrophoneDenialNeverPromisesAnAnalysis() {
        XCTAssertEqual(phase(.running, .directionOnly, flashes: 3), .soundUnavailable)
    }

    func testManualLocationStillMeasures() {
        XCTAssertEqual(phase(.running, .manualLocation, flashes: 1, bangs: 1), .ready)
    }

    func testSightGeometryKeepsTheTrueAngleAndFits() {
        let wide = SightGeometry.burstOffset(horizontalMeters: 1000, heightMeters: 250, width: 200, height: 100)
        XCTAssertEqual(wide.right, 200, accuracy: 1e-9)
        XCTAssertEqual(wide.up, 50, accuracy: 1e-9)
        let steep = SightGeometry.burstOffset(horizontalMeters: 0, heightMeters: 300, width: 200, height: 100)
        XCTAssertEqual(steep.right, 0, accuracy: 1e-9)
        XCTAssertEqual(steep.up, 100, accuracy: 1e-9)
    }

    func testSightGeometryHandlesDegenerateInput() {
        let below = SightGeometry.burstOffset(horizontalMeters: 100, heightMeters: -20, width: 200, height: 100)
        XCTAssertEqual(below.up, 0, accuracy: 1e-9)
        let empty = SightGeometry.burstOffset(horizontalMeters: 0, heightMeters: 0, width: 200, height: 100)
        XCTAssertEqual(empty.right, 0, accuracy: 1e-9)
    }
}
