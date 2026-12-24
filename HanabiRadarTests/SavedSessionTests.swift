import XCTest
import MapKit
import HanabiCore
@testable import HanabiRadar

/// What a saved session can still tell: its map, its delays, and its place in the history.
final class SavedSessionTests: XCTestCase {

    func testTheMapOfASavedBurstMatchesTheOriginal() throws {
        let sample = DemoEstimate.sample()
        let original = BurstMapModel.build(
            observer: sample.observer, estimate: sample.estimate, uncertainty: sample.uncertainty
        )
        let saved = BurstMapModel.build(
            observer: sample.observer,
            summary: BurstSummary(id: 1, estimate: sample.estimate, uncertainty: sample.uncertainty)
        )
        let before = try XCTUnwrap(original.subpoint)
        let after = try XCTUnwrap(saved.subpoint)
        XCTAssertEqual(after.latitude, before.latitude, accuracy: 1e-4)      // about 10 m
        XCTAssertEqual(after.longitude, before.longitude, accuracy: 1e-4)
        XCTAssertEqual(saved.circleRadiusMeters, original.circleRadiusMeters, accuracy: 1e-6)
        XCTAssertEqual(saved.isAreaOnly, original.isAreaOnly)
    }

    func testBurstsSavedByEarlierVersionsStillLoad() throws {
        let old = """
        {"id":1,"distanceMeters":1030,"distanceLow95":1000,"distanceHigh95":1060,"horizontalMeters":900,
         "heightMeters":500,"isHeightAboveGround":false,"azimuthDegrees":90,"elevationDegrees":29,
         "confidence":0.7,"confidenceLevel":"high"}
        """
        let burst = try JSONDecoder().decode(BurstSummary.self, from: Data(old.utf8))
        XCTAssertNil(burst.delaySeconds)
        XCTAssertEqual(burst.soundDelay, 3.0, accuracy: 0.05)
        let map = BurstMapModel.build(observer: GeodeticCoordinate(latitude: 35, longitude: 139), summary: burst)
        XCTAssertGreaterThan(map.circleRadiusMeters, 100, "an unknown error is not shown as none")
    }

    func testSoundDelayIsTheMeasuredOne() {
        let sample = DemoEstimate.sample()          // measured with a 4.0 s delay
        let summary = BurstSummary(id: 1, estimate: sample.estimate, uncertainty: sample.uncertainty)
        XCTAssertEqual(summary.soundDelay, 4.0, accuracy: 1e-6)
    }

    @MainActor
    func testHistoryIsGroupedByMonthNewestFirst() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let sessions = try [(8, 20), (8, 1), (7, 31)].map { month, day in
            let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 20)))
            return MeasurementSessionRecord(
                startedAt: start, endedAt: start, latitude: 35, longitude: 139, deviceModel: "test",
                appVersion: "1", calculationVersion: "1", burstCount: 1, usedBurstCount: 1,
                representativeDistanceMeters: 1000, representativeAltitudeMeters: 300,
                launchClusterCount: 0, largestClusterRadiusMeters: nil
            )
        }
        let months = HistoryMonth.group(sessions, calendar: calendar)
        XCTAssertEqual(months.map(\.sessions.count), [2, 1])
        XCTAssertEqual(months[0].sessions.map { calendar.component(.day, from: $0.startedAt) }, [20, 1])
    }

    @MainActor
    func testTheHistoryMapShowsTheSurroundingsAndEveryPlace() {
        func session(_ latitude: Double, _ longitude: Double) -> MeasurementSessionRecord {
            MeasurementSessionRecord(
                startedAt: Date(), endedAt: Date(), latitude: latitude, longitude: longitude, deviceModel: "test",
                appVersion: "1", calculationVersion: "1", burstCount: 1, usedBurstCount: 1,
                representativeDistanceMeters: 1000, representativeAltitudeMeters: 300,
                launchClusterCount: 0, largestClusterRadiusMeters: nil
            )
        }
        let single = HistoryMap.region(holding: [session(35.7, 139.8)])
        XCTAssertEqual(single.center.latitude, 35.7, accuracy: 1e-9)
        XCTAssertGreaterThanOrEqual(single.span.latitudeDelta, 0.05)
        let far = HistoryMap.region(holding: [session(35, 135), session(43, 141)])
        XCTAssertGreaterThan(far.span.latitudeDelta, 8)
        XCTAssertGreaterThan(far.span.longitudeDelta, 6)
    }
}
