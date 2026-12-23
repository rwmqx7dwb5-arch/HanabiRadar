import XCTest
import HanabiCapture
@testable import HanabiRadar

/// What the measurement screen tells the user to do, and the result diagram's geometry.
final class MeasurementGuidanceTests: XCTestCase {

    private func phase(
        _ stage: CaptureStage = .running, _ capability: MeasurementCapability = .full,
        measured: Int = 0, awaiting: Bool = false, analyzing: Bool = false
    ) -> MeasurementPhase {
        .resolve(
            stage: stage, capability: capability, measuredCount: measured, awaitingSound: awaiting, analyzing: analyzing
        )
    }

    func testNormalFlow() {
        XCTAssertEqual(phase(.preparing), .preparing)
        XCTAssertEqual(phase(), .waitingForFlash)
        XCTAssertEqual(phase(awaiting: true), .waitingForBang)
        XCTAssertEqual(phase(measured: 1), .ready)
        XCTAssertEqual(phase(measured: 1, awaiting: true), .waitingForBang, "the next firework counts up again")
        XCTAssertEqual(phase(measured: 1, analyzing: true), .analyzing)
    }

    func testCameraDenialIsNotReportedAsAGenericFailure() {
        XCTAssertEqual(phase(.failed, .unavailable), .cameraBlocked)
        XCTAssertEqual(phase(.failed), .failed)
    }

    func testMicrophoneDenialNeverPromisesAnAnalysis() {
        XCTAssertEqual(phase(.running, .directionOnly, awaiting: true), .soundUnavailable)
    }

    func testManualLocationStillMeasures() {
        XCTAssertEqual(phase(.running, .manualLocation, measured: 1), .ready)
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
