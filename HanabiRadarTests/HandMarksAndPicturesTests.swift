import XCTest
import SwiftData
import UIKit
import HanabiCore
import HanabiCapture
@testable import HanabiRadar

/// Marks made by hand, sounds chosen by hand, and the pictures of the fireworks.
@MainActor
final class HandMarksAndPicturesTests: XCTestCase {

    private let conditions = SessionAnalyzer.Conditions(
        weather: WeatherConditions(temperatureCelsius: 20),
        horizontalAccuracy: 8, verticalAccuracy: 12, headingAccuracyDegrees: 6, frameRate: 30
    )

    private func analyze(_ sample: RecordedMeasurement, chosen: [Double: Double] = [:]) async throws -> SessionAnalyzer.Result {
        let result = await sample.replay(chosenBangs: chosen)
        return try XCTUnwrap(result)
    }

    // MARK: - Marks

    func testABangMarkedByHandHasWiderErrorBars() async throws {
        let sample = RecordedMeasurement.syntheticSample()
        var marked = sample
        marked.transients[0].isManual = true
        let heard = try await analyze(sample).best, tapped = try await analyze(marked).best
        XCTAssertFalse(heard.isTimedByHand)
        XCTAssertNil(heard.summary.isTimedByHand)
        XCTAssertTrue(tapped.isTimedByHand)
        XCTAssertEqual(tapped.summary.isTimedByHand, true)
        XCTAssertEqual(tapped.estimate.lineOfSightDistance, heard.estimate.lineOfSightDistance, accuracy: 1)
        func spread(_ burst: SessionAnalyzer.Burst) -> Double {
            burst.uncertainty.distanceHigh95 - burst.uncertainty.distanceLow95
        }
        XCTAssertGreaterThan(spread(tapped), spread(heard) + 60, "a tap is 0.15 s off, about 50 m")
    }

    func testAFlashMarkedByHandHasAVagueDirection() async throws {
        let sample = RecordedMeasurement.syntheticSample()
        var marked = sample
        marked.flashes[0].isManual = true
        let seen = try await analyze(sample).best, tapped = try await analyze(marked).best
        XCTAssertGreaterThan(
            tapped.uncertainty.horizontalEllipse.semiMajorMeters, seen.uncertainty.horizontalEllipse.semiMajorMeters * 1.3
        )
    }

    func testMarksSurviveARecording() throws {
        var sample = RecordedMeasurement.syntheticSample()
        sample.flashes[0].isManual = true
        sample.transients[0].isManual = true
        let decoded = try RecordedMeasurement.decode(sample.encoded())
        XCTAssertTrue(decoded.flashCandidates()[0].isManual)
        XCTAssertTrue(decoded.transientCandidates()[0].isManual)
    }

    // MARK: - Another sound

    /// The bang, and an equally clear sound two seconds after it.
    private func twoSounds() -> (sample: RecordedMeasurement, flash: Double, later: Double) {
        var sample = RecordedMeasurement.syntheticSample()
        var other = sample.transients[0]
        other.onset += 2
        other.peak += 2
        sample.transients.append(other)
        return (sample, sample.flashes[0].onset, other.onset)
    }

    func testAnotherSoundIsOfferedAndCanBeChosen() async throws {
        let scene = twoSounds()
        let before = try await analyze(scene.sample).best
        let choice = try XCTUnwrap(before.bangChoices.first { abs($0.bangSeconds - scene.later) < 0.001 })
        XCTAssertEqual(choice.delaySeconds, before.summary.soundDelay + 2, accuracy: 0.05)

        let after = try await analyze(scene.sample, chosen: [scene.flash: choice.bangSeconds]).best
        XCTAssertEqual(after.summary.soundDelay, choice.delaySeconds, accuracy: 0.05)
        XCTAssertGreaterThan(after.estimate.lineOfSightDistance, before.estimate.lineOfSightDistance + 600)
        XCTAssertFalse(after.bangChoices.isEmpty, "the first sound is offered in return")
    }

    func testTheLiveFiguresFollowTheChoice() {
        let scene = twoSounds()
        let live = LiveMeasurements.resolve(
            flashes: scene.sample.flashCandidates(), transients: scene.sample.transientCandidates(),
            nowSeconds: 0, chosenBangs: [scene.flash: scene.later]
        )
        XCTAssertEqual(live.measured.first?.delaySeconds ?? 0, scene.later - scene.flash, accuracy: 0.001)
    }

    func testABangBelongsToOneFlashOnly() {
        let chosen = [1.0: 4.0, 10.0: 13.0]
        XCTAssertEqual(chosen.assigning(bang: 13, to: 1), [1: 13])
        XCTAssertEqual(chosen.assigning(bang: 5, to: 1), [1: 5, 10: 13])
    }

    func testADraftKeepsTheChoice() async throws {
        let scene = twoSounds()
        let draft = MeasurementDraft(
            startedAt: Date(timeIntervalSince1970: 0), savedAt: Date(timeIntervalSince1970: 60), excludedFlashes: [],
            chosenBangs: [scene.flash: scene.later], recording: scene.sample
        )
        let decoded = try JSONDecoder().decode(MeasurementDraft.self, from: JSONEncoder().encode(draft))
        XCTAssertEqual(decoded, draft)
        XCTAssertEqual(decoded.burstCount, 1)
    }

    // MARK: - Pictures

    private func picture(width: Int = 40, height: Int = 20) -> FireworkPicture {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let jpeg = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
            .jpegData(withCompressionQuality: 0.8) { $0.fill(CGRect(x: 0, y: 0, width: 5, height: 5)) }
        return FireworkPicture(jpeg: jpeg, orientation: .right)
    }

    func testAPictureStandsUpright() throws {
        let image = try XCTUnwrap(picture().image)
        XCTAssertEqual(image.size, CGSize(width: 20, height: 40))
    }

    func testAnAlbumSurvivesEncoding() {
        let album = [1: picture(), 3: picture(width: 60)]
        XCTAssertEqual(PictureAlbum.decode(PictureAlbum.encode(album)), album)
        XCTAssertNil(PictureAlbum.encode([:]))
        XCTAssertEqual(PictureAlbum.decode(nil), [:])
        XCTAssertEqual(PictureAlbum.decode(Data("nonsense".utf8)), [:])
    }

    func testPicturesWithoutADistanceGoFirstThenTheSmallest() {
        let sizes = [1.0: 0.1, 50.0: 0.05, 90.0: 0.3, 100.0: 0.01]
        XCTAssertEqual(
            PictureAlbum.leastWanted(of: [1, 50, 90, 100], measured: [1, 90], sizes: sizes, now: 101), 50,
            "its bang never came"
        )
        XCTAssertEqual(
            PictureAlbum.leastWanted(of: [1, 90], measured: [1, 90], sizes: sizes, now: 101), 1, "the smallest"
        )
        XCTAssertNil(PictureAlbum.leastWanted(of: [], measured: [], sizes: [:], now: 0))
    }

    func testPicturesAreSavedWithTheSession() async throws {
        let container = try ModelContainer(
            for: MeasurementSessionRecord.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        var result = DemoEstimate.session
        let kept = picture()
        result.bursts[1].picture = kept
        let record = try await SessionSaving.save(
            result, startedAt: Date(), endedAt: Date(), context: ModelContext(container)
        )
        XCTAssertEqual(record.pictures, [2: kept])
    }

    // MARK: - Starting from Siri

    func testTheShortcutAsksToMeasure() async throws {
        MeasureRequest.shared.isPending = false
        _ = try await StartMeasuringIntent().perform()
        XCTAssertTrue(MeasureRequest.shared.isPending)
        MeasureRequest.shared.isPending = false      // before the app hosting the tests acts on it
    }
}
