import XCTest
import HanabiCore
@testable import HanabiRadar

/// The plan made before a show, the replay after it, and what is said about how sure a result is.
final class PlanAndReplayTests: XCTestCase {

    private let spot = GeodeticCoordinate(latitude: 35.681, longitude: 139.767)

    private func plan(azimuth: Double = 90, meters: Double = 1000) -> ViewingPlan {
        ViewingPlan(site: Geodesy.point(from: spot, azimuthDegrees: azimuth, distanceMeters: meters), spot: spot)
    }

    private func burst(_ id: Int, at seconds: Double?) -> BurstSummary {
        var burst = DemoEstimate.session.bursts[0].summary
        burst.id = id
        burst.elapsedSeconds = seconds
        return burst
    }

    // MARK: - Plan

    func testAPlanTellsHowAShellWillLook() {
        let outlook = plan(azimuth: 300).outlook(.large)
        XCTAssertEqual(outlook.distanceMeters, 1000, accuracy: 1)
        XCTAssertEqual(outlook.azimuthDegrees, 300, accuracy: 0.1)
        XCTAssertEqual(outlook.elevationDegrees, 18.3, accuracy: 0.1)
        XCTAssertEqual(outlook.soundDelaySeconds, 3.07, accuracy: 0.02, "1053 m at 343 m/s")
        XCTAssertEqual(outlook.fists, 1.73, accuracy: 0.02)
        XCTAssertLessThan(plan().outlook(.small).widthDegrees, outlook.widthDegrees)
    }

    func testTheSameSpotAndSiteGiveFiniteFigures() {
        let outlook = ViewingPlan(site: spot, spot: spot).outlook(.medium)
        XCTAssertEqual(outlook.elevationDegrees, 90, accuracy: 0.01)
        XCTAssertTrue(outlook.azimuthDegrees.isFinite)
    }

    func testAPlanPointsToTheSiteOnlyNearTheShow() throws {
        let direction = try XCTUnwrap(plan().direction(from: spot))
        XCTAssertEqual(LineOfSight.azimuthDegrees(enuRay: direction), 90, accuracy: 0.1)
        XCTAssertEqual(LineOfSight.elevationDegrees(enuRay: direction), 10.8, accuracy: 0.1)
        XCTAssertNil(plan(meters: 30).direction(from: spot), "too near to tell a direction")
        XCTAssertNil(plan().direction(from: GeodeticCoordinate(latitude: 34.7, longitude: 135.5)), "another town")
        XCTAssertNil(plan().site(seenFrom: GeodeticCoordinate(latitude: 34.7, longitude: 135.5)))
    }

    func testAPlanIsKeptUntilTakenBack() throws {
        let name = "plan-test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertNil(ViewingPlanStore.load(from: defaults))
        ViewingPlanStore.save(plan(), to: defaults)
        XCTAssertEqual(ViewingPlanStore.load(from: defaults), plan())
        ViewingPlanStore.save(nil, to: defaults)
        XCTAssertNil(ViewingPlanStore.load(from: defaults))
    }

    // MARK: - Replay

    func testTheReplayKeepsTheOrderAndCutsPauses() throws {
        let timeline = try XCTUnwrap(ShowTimeline([burst(1, at: 5), burst(3, at: 605), burst(2, at: 6)]))
        XCTAssertEqual(timeline.cues.map(\.id), [1, 2, 3])
        XCTAssertEqual(timeline.cues.map(\.start), [0, 1, 2.5])
        XCTAssertEqual(timeline.cues.map(\.elapsed), [0, 1, 600])

        let early = timeline.moment(at: 0.5)
        XCTAssertEqual(early.count, 1)
        XCTAssertEqual(Set(early.glowing.keys), [1])
        XCTAssertEqual(early.elapsed, 0, accuracy: 1e-9)
        let pause = timeline.moment(at: 1.75)
        XCTAssertEqual(pause.count, 2)
        XCTAssertEqual(pause.elapsed, 1, accuracy: 1e-9, "the time belongs to the burst named beside it")
        let end = timeline.moment(at: timeline.duration)
        XCTAssertEqual(end.faded, [1, 2, 3])
        XCTAssertEqual(end.elapsed, 600, accuracy: 1e-9)
    }

    func testALongShowFitsIntoAMinute() throws {
        let timeline = try XCTUnwrap(ShowTimeline((1...500).map { burst($0, at: Double($0) * 8) }))
        XCTAssertLessThan(timeline.duration, 60)
        XCTAssertEqual(timeline.moment(at: timeline.duration).count, 500)
    }

    func testThereIsNoReplayWithoutTimes() {
        XCTAssertNil(ShowTimeline([burst(1, at: 0)]))
        XCTAssertNil(ShowTimeline([burst(1, at: 0), burst(2, at: nil)]))
    }

    func testTheClockReadsMinutesAndSeconds() {
        XCTAssertEqual(ShowReplayCard.clock(0), "0:00")
        XCTAssertEqual(ShowReplayCard.clock(725.9), "12:05")
    }

    // MARK: - Certainty

    private func measured(range: Double, pairing: Double?, radius: Double?) -> BurstSummary {
        var burst = burst(1, at: 0)
        burst.distanceMeters = 1500
        burst.distanceLow95 = 1500 - range
        burst.distanceHigh95 = 1500 + range
        burst.horizontalMeters = 1450
        burst.pairingConfidence = pairing
        burst.radius95Meters = radius
        return burst
    }

    func testAPoorCompassDoesNotMakeTheDistanceDoubtful() {
        let burst = measured(range: 45, pairing: 0.8, radius: 1200)
        XCTAssertEqual(burst.distanceCertainty, .high)
        XCTAssertEqual(burst.directionCertainty, .low)
        XCTAssertEqual(measured(range: 45, pairing: 0.8, radius: 200).directionCertainty, .high)
    }

    func testADoubtfulBangMakesTheDistanceDoubtfulHoweverNarrowItsRange() {
        XCTAssertEqual(measured(range: 45, pairing: 0.3, radius: nil).distanceCertainty, .medium)
        XCTAssertEqual(measured(range: 45, pairing: 0.1, radius: nil).distanceCertainty, .low)
        XCTAssertEqual(measured(range: 100, pairing: 0.9, radius: nil).distanceCertainty, .medium)
        XCTAssertNil(measured(range: 45, pairing: nil, radius: nil).distanceCertainty, "old sessions don't tell")
        XCTAssertNil(measured(range: 45, pairing: 0.9, radius: nil).directionCertainty)
    }
}
