import XCTest
import HanabiCapture
@testable import HanabiRadar

/// What the measurement screen tells the user to do.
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

    func testWithoutAMicrophoneTheBangsAreMarkedByHand() {
        XCTAssertEqual(phase(.running, .directionOnly), .soundUnavailable)
        XCTAssertEqual(phase(.running, .directionOnly, awaiting: true), .waitingForBang)
        XCTAssertEqual(phase(.running, .directionOnly, measured: 1), .ready)
    }

    func testManualLocationStillMeasures() {
        XCTAssertEqual(phase(.running, .manualLocation, measured: 1), .ready)
    }
}
