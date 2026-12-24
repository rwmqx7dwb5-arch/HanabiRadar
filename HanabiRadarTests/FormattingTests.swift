import XCTest
import HanabiCore
@testable import HanabiRadar

final class FormattingTests: XCTestCase {

    func testMetricMeters() {
        XCTAssertEqual(Formatting.distance(meters: 840, metric: true), "840 m")
    }

    func testMetricKilometers() {
        XCTAssertEqual(Formatting.distance(meters: 1840, metric: true), "1.84 km")
    }

    func testImperialFeet() {
        XCTAssertEqual(Formatting.distance(meters: 100, metric: false), "328 ft")
    }

    func testRoughDistanceDoesNotOverstatePrecision() {
        XCTAssertEqual(Formatting.roughDistance(meters: 863, metric: true), "860 m")
        XCTAssertEqual(Formatting.roughDistance(meters: 997, metric: true), "1.0 km")
        XCTAssertEqual(Formatting.roughDistance(meters: 1376, metric: true), "1.4 km")
        XCTAssertEqual(Formatting.roughDistance(meters: 100, metric: false), "350 ft")
        XCTAssertEqual(Formatting.roughDistance(meters: 1609.344, metric: false), "1.0 mi")
    }

    func testShortDistanceDropsNeedlessZeros() {
        XCTAssertEqual(Formatting.shortDistance(meters: 500, metric: true), "500 m")
        XCTAssertEqual(Formatting.shortDistance(meters: 1000, metric: true), "1 km")
        XCTAssertEqual(Formatting.shortDistance(meters: 1500, metric: true), "1.5 km")
        XCTAssertEqual(Formatting.shortDistance(meters: 0.25 * 1609.344, metric: false), "0.25 mi")
        XCTAssertEqual(Formatting.shortDistance(meters: 1000 * 0.3048, metric: false), "1000 ft")
    }

    func testDistanceLineShowsInterval() {
        let line = Formatting.distanceLine(median: 1840, low95: 1770, high95: 1910, metric: true, language: .ja)
        XCTAssertEqual(line, "1.84 km（1.77 km–1.91 km）")
    }

    func testCoordinatePrecisionGatesDecimals() {
        let coord = GeodeticCoordinate(latitude: 35.6812345, longitude: 139.7678912)
        XCTAssertEqual(Formatting.coordinate(coord, precision: .fine), "35.68123, 139.76789")   // 5 dp
        XCTAssertEqual(Formatting.coordinate(coord, precision: .coarse), "35.681, 139.768")      // 3 dp
        XCTAssertEqual(Formatting.coordinate(coord, precision: .areaOnly), "35.68, 139.77")       // 2 dp
    }

    private func verticalEstimate(iterations: Int, ground: Double? = nil) -> BurstEstimate {
        let est = BurstSolver().estimate(
            observer: GeodeticCoordinate(latitude: 35, longitude: 139, altitude: 30),
            enuRay: Vector3(0, 0, 1),
            deltaT: 1,
            effectiveSoundSpeed: 340,
            iterations: iterations
        )
        guard let ground else { return est }
        return est.applyingGroundElevation(ElevationSample(elevation: ground, source: "t"))
    }

    func testHeightLineWithGroundClaimsAboveGround() {
        let line = Formatting.heightLine(estimate: verticalEstimate(iterations: 1, ground: 20), metric: true, language: .ja)
        XCTAssertTrue(line.contains("地上高約"))
        XCTAssertTrue(line.contains("海抜約"))
        XCTAssertFalse(line.contains("標高データなし"))
    }

    func testHeightLineWithoutGroundWithholdsAboveGround() {
        let line = Formatting.heightLine(estimate: verticalEstimate(iterations: 1), metric: true, language: .ja)
        XCTAssertTrue(line.contains("標高データなし"))
        XCTAssertTrue(line.contains("観測点から +"))
        XCTAssertFalse(line.contains("地上高約"))
    }

    func testWeatherPartialNote() {
        XCTAssertEqual(Formatting.weatherPartialNote(estimate: verticalEstimate(iterations: 0), language: .ja), "気象補正: 一部未適用")
        XCTAssertNil(Formatting.weatherPartialNote(estimate: verticalEstimate(iterations: 2), language: .ja))
    }

    func testConfidenceAndFactorLabels() {
        XCTAssertEqual(Formatting.confidenceLabel(.high, language: .ja), "高")
        XCTAssertEqual(Formatting.confidenceLabel(.medium, language: .ja), "中")
        XCTAssertEqual(Formatting.confidenceLabel(.low, language: .ja), "低")
        XCTAssertEqual(Formatting.dominantFactorLabel(.heading, language: .ja), "方位精度")
        XCTAssertEqual(Formatting.dominantFactorLabel(.timeDifference, language: .ja), "時間差")
        XCTAssertEqual(Formatting.dominantFactorLabel(.gpsVertical, language: .ja), "GPS垂直精度")
    }

    func testTemperatureUnits() {
        XCTAssertEqual(Formatting.temperature(celsius: 22, fahrenheit: false), "22°C")
        XCTAssertEqual(Formatting.temperature(celsius: 20, fahrenheit: true), "68°F")
        XCTAssertEqual(Formatting.temperature(celsius: 0, fahrenheit: true), "32°F")
        XCTAssertEqual(Formatting.temperature(celsius: 100, fahrenheit: true), "212°F")
    }

    func testAzimuthNamesTheNearestDirectionAndWraps() {
        XCTAssertEqual(Formatting.azimuth(0, language: .ja), "北 0°")
        XCTAssertEqual(Formatting.azimuth(45, language: .ja), "北東 45°")
        XCTAssertEqual(Formatting.azimuth(200, language: .ja), "南 200°")
        XCTAssertEqual(Formatting.azimuth(359.8, language: .ja), "北 0°")
        XCTAssertEqual(Formatting.azimuth(-90, language: .en), "W 270°")
    }

    func testShareTextIsLabelledEstimateAndOmitsCoordinates() {
        let sample = DemoEstimate.sample()
        for language in [Formatting.Language.ja, .en] {
            let text = Formatting.shareText(
                estimate: sample.estimate, uncertainty: sample.uncertainty, metric: true, language: language)
            XCTAssertTrue(text.contains(language == .ja ? "推定" : "estimates"))
            XCTAssertFalse(text.contains("35.6"), "must not leak the observer's latitude")
            XCTAssertFalse(text.contains("139.7"), "must not leak the observer's longitude")
        }
    }

    // MARK: English

    func testEnglishDistanceLine() {
        let line = Formatting.distanceLine(median: 1840, low95: 1770, high95: 1910, metric: true, language: .en)
        XCTAssertEqual(line, "1.84 km (1.77 km–1.91 km)")
    }

    func testEnglishHeightLines() {
        let withGround = Formatting.heightLine(
            estimate: verticalEstimate(iterations: 1, ground: 20), metric: true, language: .en)
        XCTAssertTrue(withGround.contains("above ground"))
        XCTAssertTrue(withGround.contains("above sea level"))
        let without = Formatting.heightLine(estimate: verticalEstimate(iterations: 1), metric: true, language: .en)
        XCTAssertTrue(without.contains("no elevation data"))
        XCTAssertFalse(without.contains("海"))
    }

    func testEnglishLabelsAndNote() {
        XCTAssertEqual(Formatting.confidenceLabel(.high, language: .en), "High")
        XCTAssertEqual(Formatting.dominantFactorLabel(.pairing, language: .en), "Flash/bang pairing")
        XCTAssertEqual(
            Formatting.weatherPartialNote(estimate: verticalEstimate(iterations: 0), language: .en),
            "Weather correction: partly not applied")
    }

    func testHeightIsComparedWithASensibleTower() {
        XCTAssertNil(Formatting.heightComparison(meters: 60, language: .ja))
        XCTAssertEqual(Formatting.heightComparison(meters: 110, language: .ja), "通天閣とほぼ同じ高さ")
        XCTAssertEqual(Formatting.heightComparison(meters: 500, language: .ja), "東京タワーの約 1.5 倍の高さ")
        XCTAssertEqual(Formatting.heightComparison(meters: 640, language: .en), "About as high as Tokyo Skytree")
    }

    func testShellNamesFollowTheUsualSizes() {
        XCTAssertNil(Formatting.shellName(bloomMeters: 5, language: .ja))
        XCTAssertEqual(Formatting.shellName(bloomMeters: 60, language: .ja), "3号玉以下")
        XCTAssertEqual(Formatting.shellName(bloomMeters: 170, language: .ja), "5号玉くらい")
        XCTAssertEqual(Formatting.shellName(bloomMeters: 280, language: .ja), "8〜10号玉（尺玉）くらい")
        XCTAssertEqual(Formatting.shellName(bloomMeters: 320, language: .en), "about a 10–12-inch shell")
        XCTAssertNil(Formatting.shellName(bloomMeters: 2000, language: .ja), "no firework is that wide")
    }

    func testWalkingTime() {
        XCTAssertEqual(Formatting.walkingMinutes(meters: 1200), 15)
        XCTAssertEqual(Formatting.walkingMinutes(meters: 0), 1)
    }
}
