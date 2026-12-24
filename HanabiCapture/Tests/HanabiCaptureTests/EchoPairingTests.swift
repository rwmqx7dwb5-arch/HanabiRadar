import XCTest
import Foundation
@testable import HanabiCapture

final class EchoPairingTests: XCTestCase {

    private func transient(_ t: Double, energy: Double, confidence: Double = 0.8, echo: Double = 0) -> AudioTransientCandidate {
        AudioTransientCandidate(
            onsetTime: CaptureTimestamp(seconds: t),
            peakTime: CaptureTimestamp(seconds: t),
            peakEnergy: energy,
            transientConfidence: confidence,
            echoProbability: echo
        )
    }

    private func flash(_ t: Double, confidence: Double = 0.9) -> FlashCandidate {
        FlashCandidate(
            onsetTime: CaptureTimestamp(seconds: t),
            peakTime: CaptureTimestamp(seconds: t),
            centroid: NormalizedPoint(x: 0.5, y: 0.5),
            peakLuminance: 0.9,
            brightArea: 0.05,
            visualConfidence: confidence,
            atFrameEdge: false
        )
    }

    func testEchoGetsHighProbability() {
        let direct = transient(10.0, energy: 0.8)
        let echo = transient(10.3, energy: 0.3)
        let annotated = EchoDetector().annotate([echo, direct])   // unsorted input
        // Sorted by time: direct first, echo second.
        XCTAssertEqual(annotated[0].peakTime.seconds, 10.0, accuracy: 1e-9)
        XCTAssertLessThan(annotated[0].echoProbability, 0.01)
        XCTAssertGreaterThan(annotated[1].echoProbability, 0.5)
    }

    func testTwoSeparateBangsAreNotEchoes() {
        let first = transient(10.0, energy: 0.8)
        let second = transient(15.0, energy: 0.8)   // far apart, equally loud
        let annotated = EchoDetector().annotate([first, second])
        XCTAssertLessThan(annotated[0].echoProbability, 0.01)
        XCTAssertLessThan(annotated[1].echoProbability, 0.01)
    }

    func testPairingPicksBestAndKeepsAlternatives() {
        let source = flash(5.0, confidence: 0.9)
        let good = transient(9.8, energy: 0.8, confidence: 0.85, echo: 0)     // dt 4.8
        let echoey = transient(11.1, energy: 0.3, confidence: 0.5, echo: 0.7) // dt 6.1

        let bursts = EventPairingEngine().pair(flashes: [source], audio: [good, echoey])
        XCTAssertEqual(bursts.count, 1)
        XCTAssertEqual(bursts[0].best.audio, good)
        XCTAssertEqual(bursts[0].best.deltaT, 4.8, accuracy: 1e-9)
        XCTAssertGreaterThan(bursts[0].best.pairingConfidence, 0.7)
        XCTAssertEqual(bursts[0].alternatives.count, 1)
        XCTAssertEqual(bursts[0].alternatives[0].audio, echoey)
    }

    func testALongShowIsPairedCorrectlyAndQuickly() {
        // Two hours, a firework every 6 s, each heard 4 s later with an echo behind it.
        let flashes = (0..<1200).map { flash(Double($0) * 6) }
        let sounds = (0..<1200).flatMap { index -> [AudioTransientCandidate] in
            let bang = Double(index) * 6 + 4
            return [transient(bang, energy: 0.8), transient(bang + 0.4, energy: 0.2)]
        }
        let start = Date()
        let pairs = EventPairingEngine().pair(flashes: flashes, audio: EchoDetector().annotate(sounds.reversed()))
        XCTAssertLessThan(Date().timeIntervalSince(start), 3, "it runs again for every flash and bang")
        XCTAssertEqual(pairs.count, 1200)
        XCTAssertTrue(pairs.allSatisfy { abs($0.best.deltaT - 4) < 1e-6 })
    }

    func testAudioTooSoonIsNotPaired() {
        let source = flash(5.0)
        let tooSoon = transient(5.1, energy: 0.8)   // dt 0.1 < minDeltaT
        XCTAssertTrue(EventPairingEngine().pair(flashes: [source], audio: [tooSoon]).isEmpty)
    }

    func testOneBangBelongsToOnlyOneFlash() {
        let bursts = EventPairingEngine().pair(
            flashes: [flash(0), flash(3)], audio: [transient(4, energy: 0.8), transient(7, energy: 0.8)]
        )
        XCTAssertEqual(bursts.map(\.best.deltaT), [4, 4])
    }

    func testALaterLouderBangDoesNotTakeOverTheFirstFlash() {
        let first = transient(4, energy: 0.5, confidence: 0.5), second = transient(14, energy: 0.9, confidence: 0.95)
        let two = EventPairingEngine().pair(flashes: [flash(0), flash(10)], audio: [first, second])
        XCTAssertEqual(two.map(\.best.deltaT), [4, 4], "each flash keeps its own bang")
        let waiting = EventPairingEngine().pair(flashes: [flash(0), flash(10), flash(20)], audio: [first, second])
        XCTAssertEqual(waiting.map(\.best.deltaT), [4, 4], "a third flash still waiting changes nothing")
        let alone = EventPairingEngine().pair(flashes: [flash(0)], audio: [first, second])
        XCTAssertEqual(alone.map(\.best.deltaT), [4], "nor does a loud noise long after")
        XCTAssertEqual(alone[0].best.pairingConfidence, 0.45, accuracy: 1e-9, "the delay only orders, it doesn't doubt")
    }

    func testAFarShowIsStillPairedWhenFlashesOverlap() {
        // 12 s away, a firework every 5 s: two more go off before the first is heard.
        let flashTimes = (0..<6).map { Double($0) * 5 }
        let bursts = EventPairingEngine().pair(
            flashes: flashTimes.map { flash($0) }, audio: flashTimes.map { transient($0 + 12, energy: 0.8) }
        )
        XCTAssertEqual(bursts.map(\.best.deltaT), Array(repeating: 12, count: 6))
    }

    /// Rapid fireworks: when a flash is followed by the previous firework's bang, the delay the
    /// session agrees on must win over the nearest or loudest sound.
    func testSharedDelayResolvesARapidSeries() {
        let flashTimes = [0.0, 3.0, 5.0, 9.0, 10.5]
        // The second bang is much clearer than the others and would attract the first flash.
        let bangs = flashTimes.enumerated().map { index, time in
            transient(time + 4.0 + Double(index % 2) * 0.1, energy: 0.8, confidence: index == 1 ? 0.95 : 0.6)
        }
        let bursts = EventPairingEngine().pair(flashes: flashTimes.map { flash($0) }, audio: bangs)
        XCTAssertEqual(bursts.count, 5)
        for burst in bursts { XCTAssertEqual(burst.best.deltaT, 4.0, accuracy: 0.11) }
    }

    func testStrayFlashIsKeptButDoubted() {
        let flashTimes = [0.0, 10.0, 20.0]
        var bangs = flashTimes.map { transient($0 + 4, energy: 0.8) }
        bangs.append(transient(28, energy: 0.8))
        let bursts = EventPairingEngine().pair(flashes: (flashTimes + [21.5]).map { flash($0) }, audio: bangs)
        XCTAssertEqual(bursts.count, 4)
        XCTAssertEqual(bursts[2].best.deltaT, 4, accuracy: 1e-9)
        XCTAssertEqual(bursts[3].best.deltaT, 6.5, accuracy: 1e-9)
        XCTAssertLessThan(bursts[3].best.pairingConfidence, bursts[2].best.pairingConfidence * 0.6)
    }

    func testManualOverride() {
        let source = flash(5.0)
        let chosen = transient(11.1, energy: 0.3, confidence: 0.5, echo: 0.7)
        let pairing = EventPairingEngine().override(flash: source, with: chosen)
        XCTAssertEqual(pairing.audio, chosen)
        XCTAssertTrue(pairing.isUserCorrected)
        XCTAssertEqual(pairing.deltaT, 6.1, accuracy: 1e-9)
    }
}
