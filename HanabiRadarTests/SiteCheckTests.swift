import XCTest
import HanabiCore
@testable import HanabiRadar

/// The measurement held against the launch site the user pointed out.
final class SiteCheckTests: XCTestCase {

    private let observer = GeodeticCoordinate(latitude: 35.681, longitude: 139.767)

    private func place(_ azimuth: Double, _ distance: Double) -> GeodeticCoordinate {
        Geodesy.point(from: observer, azimuthDegrees: azimuth, distanceMeters: distance)
    }

    private func burst(_ id: Int, azimuth: Double, horizontal: Double = 1500, radius: Double? = 600) -> BurstSummary {
        var burst = DemoEstimate.session.bursts[0].summary
        burst.id = id
        burst.azimuthDegrees = azimuth
        burst.horizontalMeters = horizontal
        burst.radius95Meters = radius
        burst.distanceLow95 = 1480
        burst.distanceHigh95 = 1540
        return burst
    }

    func testTheCompassErrorIsFoundAndPutRightAcrossNorth() throws {
        let bursts = [burst(1, azimuth: 350), burst(2, azimuth: 352), burst(3, azimuth: 354)]
        let check = try XCTUnwrap(SiteCheck(site: place(7, 1450), observer: observer, bursts: bursts, sites: []))
        XCTAssertEqual(check.turnDegrees, 15, accuracy: 0.2)
        XCTAssertEqual(check.mapDistanceMeters, 1450, accuracy: 1)
        XCTAssertEqual(check.differenceMeters, 50, accuracy: 3)
        XCTAssertFalse(check.isDoubtful)

        let corrected = bursts.map { check.corrected($0) }
        XCTAssertEqual(corrected[0].azimuthDegrees, 5, accuracy: 0.2)
        XCTAssertEqual(corrected[2].azimuthDegrees, 9, accuracy: 0.2)
        XCTAssertEqual(corrected[0].distanceMeters, bursts[0].distanceMeters, "the distance is only compared")
    }

    func testTheErrorShrinksButNeverVanishesOrGrows() throws {
        let vague = burst(1, azimuth: 40), sharp = burst(2, azimuth: 40, radius: 30), old = burst(3, azimuth: 40, radius: nil)
        let check = try XCTUnwrap(SiteCheck(site: place(50, 1500), observer: observer, bursts: [vague], sites: []))
        let radius = try XCTUnwrap(check.corrected(vague).radius95Meters)
        XCTAssertLessThan(radius, 250)
        XCTAssertGreaterThan(radius, 150, "a launch site is an area")
        XCTAssertEqual(check.corrected(sharp).radius95Meters, 30)
        XCTAssertNil(check.corrected(old).radius95Meters)
    }

    func testOfSeveralSitesTheOneInThatDirectionIsCompared() throws {
        let sites = [
            LaunchSite(id: 1, distanceMeters: 1500, azimuthDegrees: 20, radiusMeters: 300, burstCount: 9),
            LaunchSite(id: 2, distanceMeters: 4000, azimuthDegrees: 110, radiusMeters: 500, burstCount: 3),
        ]
        let check = try XCTUnwrap(SiteCheck(
            site: place(100, 3900), observer: observer, bursts: [burst(1, azimuth: 20)], sites: sites
        ))
        XCTAssertEqual(check.turnDegrees, -10, accuracy: 0.2)
        XCTAssertEqual(check.differenceMeters, 100, accuracy: 3)
        XCTAssertEqual(check.corrected(sites[0], bursts: [burst(1, azimuth: 20)]).azimuthDegrees, 10, accuracy: 0.2)
    }

    func testAPlaceThatCanNotBeRightIsQuestioned() throws {
        let bursts = [burst(1, azimuth: 0)]
        XCTAssertNil(SiteCheck(site: place(0, 50), observer: observer, bursts: bursts, sites: []), "too near")
        XCTAssertNil(SiteCheck(site: place(0, 900), observer: observer, bursts: [], sites: []), "nothing to compare")
        XCTAssertTrue(try XCTUnwrap(
            SiteCheck(site: place(180, 1500), observer: observer, bursts: bursts, sites: [])
        ).isDoubtful)
        XCTAssertTrue(try XCTUnwrap(
            SiteCheck(site: place(0, 5000), observer: observer, bursts: bursts, sites: [])
        ).isDoubtful)
    }

    @MainActor
    func testASavedSessionIsCorrectedAndCanBeRestored() throws {
        let session = DemoEstimate.session
        let record = MeasurementSessionRecord.from(
            summary: session.summary, observer: session.observer, startedAt: Date(), endedAt: Date(),
            deviceModel: "test", appVersion: "1", bursts: session.bursts.map(\.summary), launchSites: session.launchSites
        )
        let before = record.bursts, sites = record.launchSites
        XCTAssertNil(record.siteCheck)
        let measured = try XCTUnwrap(sites.first)
        record.knownSite = Geodesy.point(
            from: record.observer, azimuthDegrees: measured.azimuthDegrees + 12, distanceMeters: measured.distanceMeters
        )
        XCTAssertEqual(record.bursts[0].azimuthDegrees, before[0].azimuthDegrees + 12, accuracy: 0.2)
        XCTAssertEqual(try XCTUnwrap(record.launchSites.first).azimuthDegrees, measured.azimuthDegrees + 12, accuracy: 0.2)
        XCTAssertEqual(record.measuredBursts, before, "the measurement itself is kept")
        record.knownSite = nil
        XCTAssertEqual(record.bursts, before)
        XCTAssertEqual(record.launchSites, sites)
    }

    func testTheMapHoldsTheKnownSite() {
        var model = BurstMapModel.build(observer: observer, summary: burst(1, azimuth: 0))
        model.add(knownSite: place(90, 6000))
        XCTAssertNotNil(model.knownSite)
        XCTAssertGreaterThan(model.region.span.longitudeDelta, 6000 / 111_320)
    }

    func testTurnsAreToldInWords() {
        XCTAssertEqual(Formatting.turn(degrees: 12.4, language: .ja), "右へ 12°")
        XCTAssertEqual(Formatting.turn(degrees: -3, language: .en), "3° to the left")
        XCTAssertEqual(Formatting.turn(degrees: 0.3, language: .ja), "なし")
    }

    func testTheWholeShowIsSharedWithoutSayingWhereItWas() throws {
        let show = try XCTUnwrap(ShowStatistics(DemoEstimate.session.bursts.map(\.summary)))
        let text = Formatting.shareText(show: show, metric: true, language: .ja)
        XCTAssertTrue(text.contains("4 発"))
        XCTAssertFalse(text.contains("35."))
        XCTAssertFalse(text.contains("北"))
    }
}
