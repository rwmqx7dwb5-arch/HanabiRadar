import XCTest
import HanabiCapture
@testable import HanabiRadar

/// What the measurement screen shows while fireworks are going off, and the radar and compass
/// geometry behind it.
final class LiveMeasurementsTests: XCTestCase {

    private func flash(_ seconds: Double) -> FlashCandidate {
        FlashCandidate(
            onsetTime: CaptureTimestamp(seconds: seconds), peakTime: CaptureTimestamp(seconds: seconds),
            centroid: NormalizedPoint(x: 0.5, y: 0.5), peakLuminance: 0.9, brightArea: 0.05,
            visualConfidence: 0.9, atFrameEdge: false
        )
    }

    private func bang(_ seconds: Double) -> AudioTransientCandidate {
        AudioTransientCandidate(
            onsetTime: CaptureTimestamp(seconds: seconds), peakTime: CaptureTimestamp(seconds: seconds),
            peakEnergy: 0.5, transientConfidence: 0.8
        )
    }

    func testFlashIsPendingUntilItsBangArrives() {
        let waiting = LiveMeasurements.resolve(flashes: [flash(10)], transients: [bang(5)], nowSeconds: 12)
        XCTAssertTrue(waiting.measured.isEmpty, "an earlier noise can't belong to the flash")
        XCTAssertEqual(waiting.pendingFlashSeconds, 10)

        let measured = LiveMeasurements.resolve(flashes: [flash(10)], transients: [bang(13)], nowSeconds: 13)
        XCTAssertEqual(measured.measured.count, 1)
        XCTAssertEqual(measured.measured[0].distanceMeters, 1030, accuracy: 5)
        XCTAssertNil(measured.pendingFlashSeconds)
    }

    func testNextFlashCountsUpWhileEarlierOnesStayMeasured() {
        let live = LiveMeasurements.resolve(
            flashes: [flash(10), flash(20), flash(21)], transients: [bang(13)], nowSeconds: 22
        )
        XCTAssertEqual(live.measured.count, 1)
        XCTAssertEqual(live.pendingFlashSeconds, 20, "the first unanswered flash is next to be heard")
    }

    func testAFlashNobodyHearsIsGivenUp() {
        let live = LiveMeasurements.resolve(flashes: [flash(10)], transients: [], nowSeconds: 41)
        XCTAssertNil(live.pendingFlashSeconds)
    }

    func testAnOverdueBangIsNotWaitedForOnceTheDelayIsKnown() {
        let flashes = [flash(10), flash(20), flash(30)], bangs = [bang(13), bang(23)]
        func pending(at now: Double) -> Double? {
            LiveMeasurements.resolve(flashes: flashes, transients: bangs, nowSeconds: now).pendingFlashSeconds
        }
        XCTAssertEqual(pending(at: 35), 30)
        XCTAssertNil(pending(at: 37), "3 s is usual, so after 6 s it was missed")
        XCTAssertEqual(LiveMeasurements.patience(delays: [3]), LiveMeasurements.maxWaitSeconds, "one is no pattern")
        XCTAssertEqual(LiveMeasurements.patience(delays: [25, 26]), LiveMeasurements.maxWaitSeconds)
    }

    func testARemovedBurstDisappearsWithoutChangingTheOthers() {
        let flashes = [flash(10), flash(20), flash(30)]
        let bangs = [bang(13), bang(23.1), bang(32.9)]
        let live = LiveMeasurements.resolve(
            flashes: flashes, transients: bangs, nowSeconds: 33, excludedFlashes: [20]
        )
        XCTAssertEqual(live.measured.map(\.flashSeconds), [10, 30])
        XCTAssertEqual(live.measured.map(\.id), [1, 2])
        XCTAssertNil(live.pendingFlashSeconds)

        let last = LiveMeasurements.resolve(
            flashes: flashes, transients: bangs, nowSeconds: 33, excludedFlashes: [30]
        )
        XCTAssertNil(last.pendingFlashSeconds, "a removed burst must not start counting up again")
    }

    func testUsualDelayIsTheMedianSoFar() {
        XCTAssertNil(LiveMeasurements().usualDelaySeconds)
        let live = LiveMeasurements.resolve(
            flashes: [flash(10), flash(20), flash(30)], transients: [bang(13), bang(23.2), bang(33.1)], nowSeconds: 34
        )
        XCTAssertEqual(live.usualDelaySeconds ?? 0, 3.1, accuracy: 1e-6)
    }

    func testSoundTrackHoldsWhatItShows() {
        XCTAssertEqual(SoundTrackScale.outerMeters(farthestMeters: 0, metric: true), 1000)
        XCTAssertEqual(SoundTrackScale.outerMeters(farthestMeters: 1100, metric: true), 2000)
        for meters in stride(from: 0.0, through: 15_000, by: 250) {
            XCTAssertGreaterThanOrEqual(SoundTrackScale.outerMeters(farthestMeters: meters, metric: true), meters)
            XCTAssertGreaterThanOrEqual(SoundTrackScale.outerMeters(farthestMeters: meters, metric: false), meters)
        }
    }

    func testAudioLevelIsBounded() {
        XCTAssertEqual(AudioLevel.normalized(energy: 0), 0)
        XCTAssertEqual(AudioLevel.normalized(energy: 1), 1)
        XCTAssertEqual(AudioLevel.normalized(energy: 5), 1)
        XCTAssertEqual(AudioLevel.normalized(energy: 0.0316), 0.5, accuracy: 0.01)
    }

    func testRadarRingsAreRoundAndHoldEveryBurst() {
        XCTAssertEqual(RadarScale.ringSpacing(farthestMeters: 1400, metric: true), 500)
        XCTAssertEqual(RadarScale.ringSpacing(farthestMeters: 0, metric: true), 50)
        for meters in stride(from: 10.0, through: 30_000, by: 333) {
            for metric in [true, false] {
                let outer = RadarScale.ringSpacing(farthestMeters: meters, metric: metric) * Double(RadarScale.ringCount)
                XCTAssertGreaterThanOrEqual(outer, meters - 1e-6)
            }
        }
    }

    func testRadarPutsNorthUpAndEastRight() {
        let north = RadarScale.offset(azimuthDegrees: 0, distanceMeters: 500, outerMeters: 1000)
        XCTAssertEqual(north.x, 0, accuracy: 1e-9)
        XCTAssertEqual(north.y, -0.5, accuracy: 1e-9)
        let east = RadarScale.offset(azimuthDegrees: 90, distanceMeters: 1000, outerMeters: 1000)
        XCTAssertEqual(east.x, 1, accuracy: 1e-9)
        XCTAssertEqual(east.y, 0, accuracy: 1e-9)
    }

    func testCompassStripWrapsAroundNorth() {
        let marks = HeadingScale.marks(centerDegrees: 350, spanDegrees: 90, every: 45)
        XCTAssertEqual(marks.map(\.degrees), [315, 0])
        XCTAssertEqual(marks[0].position, -35.0 / 90, accuracy: 1e-9)
        XCTAssertEqual(marks[1].position, 10.0 / 90, accuracy: 1e-9)
    }
}
