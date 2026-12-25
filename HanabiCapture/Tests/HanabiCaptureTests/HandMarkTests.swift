import XCTest
import HanabiCore
@testable import HanabiCapture

/// Marks made by tapping, and pairings put right by the user.
final class HandMarkTests: XCTestCase {

    private func at(_ seconds: Double) -> CaptureTimestamp { CaptureTimestamp(seconds: seconds) }

    private func flash(_ seconds: Double) -> FlashCandidate {
        FlashCandidate(
            onsetTime: at(seconds), peakTime: at(seconds), centroid: NormalizedPoint(x: 0.4, y: 0.4),
            peakLuminance: 0.9, brightArea: 0.05, visualConfidence: 0.9, atFrameEdge: false
        )
    }

    private func bang(_ seconds: Double, energy: Double = 0.8, confidence: Double = 0.8) -> AudioTransientCandidate {
        AudioTransientCandidate(
            onsetTime: at(seconds), peakTime: at(seconds), peakEnergy: energy, transientConfidence: confidence
        )
    }

    func testTwoTapsGiveTheDelayBetweenLightAndSound() {
        var flashes: [FlashCandidate] = [], bangs: [AudioTransientCandidate] = []
        XCTAssertNotNil(HandMark.addFlash(tappedAt: at(10 + HandMark.flashReaction), to: &flashes))
        XCTAssertNotNil(HandMark.addBang(tappedAt: at(14 + HandMark.bangReaction), to: &bangs))
        let pairs = EventPairingEngine().pair(flashes: flashes, audio: EchoDetector().annotate(bangs))
        XCTAssertEqual(pairs.count, 1)
        XCTAssertEqual(pairs[0].best.deltaT, 4, accuracy: 1e-9, "the reaction time is taken off")
    }

    func testATapForSomethingAlreadyDetectedAddsNothing() {
        var flashes = [flash(10)], bangs = [bang(14)]
        XCTAssertNil(HandMark.addFlash(tappedAt: at(10.6), to: &flashes))
        XCTAssertNil(HandMark.addBang(tappedAt: at(14.3), to: &bangs))
        XCTAssertEqual(flashes, [flash(10)])
        XCTAssertEqual(bangs, [bang(14)])
    }

    func testADetectionReplacesTheTapForTheSameEventOnly() {
        var flashes: [FlashCandidate] = [], bangs: [AudioTransientCandidate] = []
        _ = HandMark.addFlash(tappedAt: at(5), to: &flashes)
        _ = HandMark.addFlash(tappedAt: at(10.3), to: &flashes)
        HandMark.add(flash(10), to: &flashes)
        XCTAssertEqual(flashes.map(\.isManual), [true, false])
        _ = HandMark.addBang(tappedAt: at(14.2), to: &bangs)
        HandMark.add(bang(14.1), to: &bangs)
        XCTAssertEqual(bangs, [bang(14.1)])
    }

    func testATappedBangIsNoEchoOfALouderNoise() throws {
        var bangs = [bang(13)]
        _ = HandMark.addBang(tappedAt: at(14), to: &bangs)
        let tapped = try XCTUnwrap(EchoDetector().annotate(bangs).first { $0.isManual })
        XCTAssertEqual(tapped.echoProbability, 0)
    }

    func testTheUsersChoiceWinsAndPutsTheOthersRight() {
        // Noise 2 s after every flash is clearer than the real bangs, which come after 6 s.
        let onsets = [0.0, 20, 40]
        let flashes = onsets.map { flash($0) }
        let bangs = onsets.flatMap { [bang($0 + 2), bang($0 + 6, confidence: 0.4)] }
        let engine = EventPairingEngine()
        XCTAssertEqual(engine.pair(flashes: flashes, audio: bangs).map(\.best.deltaT), [2, 2, 2])

        let corrected = engine.pair(flashes: flashes, audio: bangs, chosenBangs: [0: 6])
        XCTAssertEqual(corrected.map(\.best.deltaT), [6, 6, 6])
        XCTAssertTrue(corrected[0].best.isUserCorrected)
        XCTAssertGreaterThanOrEqual(corrected[0].best.pairingConfidence, 0.7)
        XCTAssertTrue(corrected[0].alternatives.contains { $0.deltaT == 2 }, "it can be changed back")
    }

    func testAChosenBangIsNotUsedTwice() {
        // Taken for the bang of the second flash, it belongs to the first.
        let flashes = [flash(0), flash(3)], bangs = [bang(5)]
        let pairs = EventPairingEngine().pair(flashes: flashes, audio: bangs, chosenBangs: [3: 5])
        XCTAssertEqual(pairs.map(\.best.flash.onsetTime.seconds), [3])
        let unknown = EventPairingEngine().pair(flashes: flashes, audio: bangs, chosenBangs: [3: 99])
        XCTAssertEqual(unknown.map(\.best.flash.onsetTime.seconds), [0], "a choice that is gone changes nothing")
    }

    func testPicturesAreTurnedUpright() {
        /// The phone as its right side, top and screen point: east, north, up.
        func attitude(_ x: Vector3, _ y: Vector3, _ z: Vector3) -> Quaternion {
            Quaternion(rotationMatrix: Matrix3.columns(x, y, z))
        }
        let east = Vector3(1, 0, 0), south = Vector3(0, -1, 0), up = Vector3(0, 0, 1)
        // The back looks north, so the screen faces south.
        XCTAssertEqual(DeviceFrames.pictureOrientation(deviceToENU: attitude(east, up, south)), .right)
        XCTAssertEqual(DeviceFrames.pictureOrientation(deviceToENU: attitude(east * -1, up * -1, south)), .left)
        XCTAssertEqual(
            DeviceFrames.pictureOrientation(deviceToENU: attitude(up, east * -1, south)), .up, "top pointing left"
        )
        XCTAssertEqual(DeviceFrames.pictureOrientation(deviceToENU: attitude(up * -1, east, south)), .down)
    }
}
