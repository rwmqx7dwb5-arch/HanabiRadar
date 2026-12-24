import XCTest
import HanabiCore
import HanabiCapture
@testable import HanabiRadar

/// What a session adds up to, and that it survives the app being closed.
final class SessionExtrasTests: XCTestCase {

    private let observer = GeodeticCoordinate(latitude: 35.681, longitude: 139.767, altitude: 30)

    private func burst(_ id: Int, at seconds: Double?, distance: Double = 1500) -> BurstSummary {
        var burst = DemoEstimate.session.bursts[0].summary
        burst.id = id
        burst.distanceMeters = distance
        burst.elapsedSeconds = seconds
        return burst
    }

    // MARK: Launch site

    func testALaunchSiteKeepsItsPlaceAndIsNeverSurerThanItsBursts() throws {
        let center = Geodesy.point(from: observer, azimuthDegrees: 300, distanceMeters: 1200)
        let summary = SessionSummary(
            clusters: [LaunchCluster(
                memberIDs: ["1", "2"], center: center, confidenceRadiusMeters: 20, eventCount: 2, confidence: 0.8
            )],
            burstCount: 2, usedBurstCount: 2, clusteredBurstCount: 2,
            representativeDistance: 1500, representativeAltitude: 300
        )
        var bursts = [burst(1, at: 0), burst(2, at: 5)]
        bursts[0].radius95Meters = 140
        bursts[1].radius95Meters = 160
        let site = try XCTUnwrap(LaunchSite.sites(in: summary, bursts: bursts, observer: observer).first)
        XCTAssertEqual(site.azimuthDegrees, 300, accuracy: 0.1)
        XCTAssertEqual(site.distanceMeters, 1200, accuracy: 1)
        XCTAssertEqual(site.radiusMeters, 150, accuracy: 1e-6)
        XCTAssertEqual(site.coordinate(from: observer).latitude, center.latitude, accuracy: 1e-5)

        var map = BurstMapModel.build(observer: observer, summary: bursts[0])
        var vague = site
        vague.radiusMeters = 2000
        map.add([site, vague], observer: observer)
        XCTAssertEqual(map.launchSites.map(\.radiusMeters), [150])
        XCTAssertGreaterThan(map.region.span.longitudeDelta, 1200 * 0.8 / 111_320)
    }

    // MARK: Show statistics

    func testStatisticsNeedSomethingToCompare() {
        XCTAssertNil(ShowStatistics([]))
        XCTAssertNil(ShowStatistics([burst(1, at: 0)]))
    }

    func testStatisticsCountEveryBurstAndFindTheBusiestMinute() throws {
        let times = [30.0, 90, 200, 210, 220, 259, 600]
        let bursts = times.enumerated().map { burst($0.offset + 1, at: $0.element, distance: 1000 + $0.element) }
        let statistics = try XCTUnwrap(ShowStatistics(bursts))
        XCTAssertEqual(statistics.durationSeconds, 570, accuracy: 1e-9)
        XCTAssertEqual(statistics.busiestMinute, 4)
        XCTAssertEqual(statistics.bins.map(\.count).reduce(0, +), bursts.count)
        XCTAssertLessThanOrEqual(statistics.bins.count, 24)
        XCTAssertEqual(statistics.nearest.id, 1)
        XCTAssertEqual(statistics.farthest.id, 7)
    }

    func testShortOrOldSessionsShowNoPace() throws {
        XCTAssertTrue(try XCTUnwrap(ShowStatistics([burst(1, at: 0), burst(2, at: 20)])).bins.isEmpty)
        let old = try XCTUnwrap(ShowStatistics([burst(1, at: nil), burst(2, at: nil)]))
        XCTAssertTrue(old.bins.isEmpty)
        XCTAssertNil(old.busiestMinute)
    }

    // MARK: Drafts

    private func temporaryFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    private func makeDraft() -> MeasurementDraft {
        MeasurementDraft(
            startedAt: Date(timeIntervalSince1970: 1_700_000_000), savedAt: Date(timeIntervalSince1970: 1_700_000_600),
            excludedFlashes: [], recording: .syntheticSample()
        )
    }

    func testAnUnsavedMeasurementSurvivesTheAppBeingClosed() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let draft = makeDraft()
        let before = MeasurementDraftStore(folder: folder)
        before.save { draft }
        await before.finish()

        let after = MeasurementDraftStore(folder: folder)
        let found = await after.takeLeftover()
        XCTAssertEqual(found, draft)
        after.clear()       // a new measurement begins, and must not take the old one with it
        let again = await after.takeLeftover()
        XCTAssertEqual(again, draft)
        let result = await draft.analyze()
        XCTAssertEqual(try XCTUnwrap(result).estimate.lineOfSightDistance, 1800, accuracy: 5)
        after.clearLeftover()
        let gone = await after.takeLeftover()
        XCTAssertNil(gone)
    }

    func testASavedMeasurementLeavesNothingBehind() async {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let draft = makeDraft()
        let store = MeasurementDraftStore(folder: folder)
        store.save { draft }
        store.clear()
        let found = await store.takeLeftover()
        XCTAssertNil(found)
    }

    func testADraftWithoutFireworksIsNotOffered() async {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var draft = makeDraft()
        draft.excludedFlashes = draft.recording.flashes.map(\.onset)
        let kept = draft
        let store = MeasurementDraftStore(folder: folder)
        store.save { kept }
        let found = await store.takeLeftover()
        XCTAssertNil(found)
    }

    // MARK: Recordings

    func testACompactRecordingGivesTheSameResult() async throws {
        let sample = RecordedMeasurement.syntheticSample()
        var timeline = sample.timeline()
        timeline.recordHeading(HeadingSample(trueHeadingDegrees: 0, accuracyDegrees: 40), at: CaptureTimestamp(seconds: 99))
        for second in 200..<260 {
            timeline.recordLocation(
                LocationSample(coordinate: observer, horizontalAccuracy: 60, verticalAccuracy: 60),
                at: CaptureTimestamp(seconds: Double(second))
            )
        }
        func record(compact: Bool) -> RecordedMeasurement {
            .capture(
                flashes: sample.flashCandidates(), transients: sample.transientCandidates(), timeline: timeline,
                intrinsics: sample.cameraIntrinsics(), temperatureCelsius: 20, minimumHeadingDegrees: 15, compact: compact
            )
        }
        let full = record(compact: false), compact = record(compact: true)
        XCTAssertEqual(compact.locations.count, 1)
        XCTAssertEqual(compact.headings, [RecordedMeasurement.Heading(t: 100, accuracy: 40)])
        XCTAssertEqual(compact.minimumHeadingDegrees, 15)
        let decoded = try RecordedMeasurement.decode(compact.encoded())
        let fullResult = await full.replay(), compactResult = await decoded.replay()
        let expected = try XCTUnwrap(fullResult), actual = try XCTUnwrap(compactResult)
        XCTAssertEqual(actual.estimate.lineOfSightDistance, expected.estimate.lineOfSightDistance, accuracy: 1e-6)
        XCTAssertEqual(
            actual.uncertainty.horizontalEllipse.semiMajorMeters,
            expected.uncertainty.horizontalEllipse.semiMajorMeters, accuracy: 1e-6
        )
    }

    // MARK: Error bars

    private struct FixedWeather: WeatherConditionsProviding {
        func conditions(at coordinate: GeodeticCoordinate) async throws -> WeatherConditions {
            WeatherConditions(temperatureCelsius: 20)
        }
    }

    private func replay(compass: Double? = nil, altitudeKnown: Bool = true, weather: Bool = false) async throws
        -> SessionAnalyzer.Burst {
        var sample = RecordedMeasurement.syntheticSample()
        sample.headings = compass.map { [.init(t: 100, accuracy: $0)] }
        if !altitudeKnown { sample.locations[0].verticalAccuracy = -1 }
        let result = await sample.replay(weatherProvider: weather ? FixedWeather() : nil)
        return try XCTUnwrap(result).best
    }

    func testAPoorCompassWidensTheAreaButNotTheDistance() async throws {
        let good = try await replay(compass: 6).uncertainty, poor = try await replay(compass: 50).uncertainty
        XCTAssertGreaterThan(poor.horizontalEllipse.semiMajorMeters, good.horizontalEllipse.semiMajorMeters * 3)
        XCTAssertEqual(
            poor.distanceHigh95 - poor.distanceLow95, good.distanceHigh95 - good.distanceLow95, accuracy: 15
        )
        XCTAssertEqual(CompassAccuracy.sigma(reportedDegrees: 0), CompassAccuracy.bestSigma)
        XCTAssertEqual(CompassAccuracy.sigma(reportedDegrees: 30), 15)
        XCTAssertEqual(CompassAccuracy.sigma(reportedDegrees: 180), 45)
    }

    func testGuessedWeatherWidensTheDistance() async throws {
        let guessed = try await replay().uncertainty, reported = try await replay(weather: true).uncertainty
        XCTAssertGreaterThan(
            guessed.distanceHigh95 - guessed.distanceLow95, (reported.distanceHigh95 - reported.distanceLow95) * 1.5
        )
    }

    func testAnUnknownAltitudeClaimsNoHeightAboveSeaOrGround() async throws {
        let burst = try await replay(altitudeKnown: false)
        XCTAssertFalse(burst.hasAltitude)
        XCTAssertNil(burst.estimate.heightAboveGround)
        let line = Formatting.heightLine(estimate: burst.estimate, metric: true, hasAltitude: false, language: .en)
        XCTAssertTrue(line.contains("above you"), line)
        let record = MeasurementSessionRecord.from(
            summary: SessionAnalyzer.summarize([burst]), observer: observer, startedAt: Date(), endedAt: Date(),
            deviceModel: "test", appVersion: "1", bursts: [burst.summary], hasAltitude: false
        )
        XCTAssertNil(record.representativeAltitudeMeters)
    }

    // MARK: Export

    func testGeoJSONTellsSessionBurstsAndLaunchSitesApart() throws {
        struct Collection: Decodable {
            struct Feature: Decodable {
                struct Properties: Decodable { let kind: String; let sessionID: String?; let title: String? }
                struct Geometry: Decodable { let coordinates: [Double] }
                let properties: Properties
                let geometry: Geometry
            }
            let features: [Feature]
        }
        let site = LaunchSite(id: 1, distanceMeters: 1000, azimuthDegrees: 90, radiusMeters: 150, burstCount: 2)
        let record = MeasurementSessionRecord.from(
            summary: DemoEstimate.session.summary, observer: observer, startedAt: Date(), endedAt: Date(),
            deviceModel: "test", appVersion: "1", bursts: DemoEstimate.session.bursts.map(\.summary), launchSites: [site]
        )
        record.rename(to: "Sumida, 2026")
        XCTAssertEqual(record.launchSites, [site])
        XCTAssertEqual(record.largestClusterRadiusMeters, 150, "the same error wherever it is shown")
        let json = try SessionExporter.geoJSON([record])
        let features = try JSONDecoder().decode(Collection.self, from: Data(json.utf8)).features
        XCTAssertEqual(features.map(\.properties.kind), ["session", "burst", "burst", "burst", "burst", "launchSite"])
        XCTAssertEqual(features[0].properties.title, "Sumida, 2026")
        XCTAssertEqual(features[5].properties.sessionID, record.id.uuidString)
        XCTAssertGreaterThan(features[5].geometry.coordinates[0], observer.longitude, "due east")
        XCTAssertTrue(SessionExporter.csv([record]).contains("\"Sumida, 2026\""))
    }
}
