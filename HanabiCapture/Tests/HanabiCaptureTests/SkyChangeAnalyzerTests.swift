import XCTest
import Foundation
import HanabiCore
@testable import HanabiCapture

/// Drawn night skies run through the analyzer and the detector, the way the live camera does.
final class SkyChangeAnalyzerTests: XCTestCase {

    private static let width = 96, height = 54

    private struct Burst {
        var time: Double
        var x = 48.0, y = 22.0
        /// Radius once open, in cells.
        var radius = 12.0
        var life = 1.5
    }

    private struct Sky {
        var bursts: [Burst] = []
        var lamps: [(x: Double, y: Double)] = []
        /// How far a hand moves the picture, in cells.
        var shake = 0.0
        /// How fast the phone turns, in cells per second.
        var pan = 0.0
        /// A light climbing before the first burst.
        var hasTail = false

        func frame(at time: Double, seed: UInt64) -> [UInt8] {
            var generator = SplitMix64(seed: seed)
            var grid = (0..<(width * height)).map { _ in 0.05 + Double.random(in: 0...0.08, using: &generator) }
            let dx = shake * sin(time * 5) - pan * time, dy = shake * cos(time * 4)
            func disc(_ x: Double, _ y: Double, _ radius: Double, _ light: Double) {
                let columns = max(0, Int(x + dx - radius))..<max(0, min(width, Int(x + dx + radius) + 2))
                let rows = max(0, Int(y + dy - radius))..<max(0, min(height, Int(y + dy + radius) + 2))
                for row in rows where !columns.isEmpty {
                    for column in columns where hypot(Double(column) - x - dx, Double(row) - y - dy) <= radius {
                        grid[row * width + column] = max(grid[row * width + column], light)
                    }
                }
            }
            for lamp in lamps { disc(lamp.x, lamp.y, 0.8, 1) }
            for burst in bursts {
                let age = time - burst.time
                if hasTail, age < 0, age > -1.5 { disc(burst.x, burst.y - age * 8, 0.5, 0.8) }
                guard age >= 0, age <= burst.life else { continue }
                let radius = max(1.5, burst.radius * (1 - exp(-age * 4)))
                disc(burst.x, burst.y, radius, min(1, 1.3 * exp(-age / burst.life * 2)))
            }
            return grid.map { UInt8(min($0, 1) * 255) }
        }

        private var width: Int { SkyChangeAnalyzerTests.width }
        private var height: Int { SkyChangeAnalyzerTests.height }
    }

    private static let lamps = [(x: 12.0, y: 50.0), (x: 80.0, y: 51.0), (x: 86.0, y: 12.0)]

    private func watch(_ sky: Sky, seconds: Double) -> (flashes: [FlashCandidate], blooms: [Bloom]) {
        let analyzer = SkyChangeAnalyzer()
        let detector = FlashDetector()
        var flashes: [FlashCandidate] = []
        var blooms: [Bloom] = []
        for index in 0..<Int(seconds * 30) {
            let time = Double(index) / 30
            let sample = analyzer.process(
                luma: sky.frame(at: time, seed: UInt64(index)), width: Self.width, height: Self.height,
                time: CaptureTimestamp(seconds: time)
            )
            if let flash = detector.process(sample) { flashes.append(flash) }
            if let bloom = sample.bloom {
                if blooms.last?.onset == bloom.onset { blooms[blooms.count - 1] = bloom } else { blooms.append(bloom) }
            }
        }
        return (flashes, blooms)
    }

    private func assertOneFlash(
        _ flashes: [FlashCandidate], at time: Double, _ message: String, line: UInt = #line
    ) {
        XCTAssertEqual(flashes.count, 1, message, line: line)
        guard let flash = flashes.first else { return }
        XCTAssertEqual(flash.onsetTime.seconds, time, accuracy: 0.04, message, line: line)
        XCTAssertEqual(flash.centroid.x, 0.505, accuracy: 0.03, message, line: line)
        XCTAssertEqual(flash.centroid.y, 0.417, accuracy: 0.05, message, line: line)
    }

    func testABurstIsSeenAmongStreetLamps() {
        let sky = Sky(bursts: [Burst(time: 1)], lamps: Self.lamps)
        assertOneFlash(watch(sky, seconds: 3).flashes, at: 1, "steady lamps must not hide a firework")
    }

    func testAHandheldPhoneChangesNothing() {
        let sky = Sky(bursts: [Burst(time: 1)], lamps: Self.lamps, shake: 1)
        assertOneFlash(watch(sky, seconds: 3).flashes, at: 1, "neither the lamps nor the shaking are flashes")
    }

    func testASlowlyFadingBurstCountsOnce() {
        let sky = Sky(bursts: [Burst(time: 1, life: 3.5)])
        assertOneFlash(watch(sky, seconds: 5).flashes, at: 1, "one firework, one flash")
    }

    func testTheRisingTailIsNotTheBurst() {
        let sky = Sky(bursts: [Burst(time: 2)], hasTail: true)
        assertOneFlash(watch(sky, seconds: 3.5).flashes, at: 2, "only the burst counts")
        let shaken = Sky(bursts: [Burst(time: 2)], lamps: Self.lamps, shake: 1, hasTail: true)
        assertOneFlash(watch(shaken, seconds: 3.5).flashes, at: 2, "nor when held by hand among lamps")
    }

    func testARapidSeriesIsCountedOneByOne() {
        let bursts = (0..<3).map { Burst(time: 1 + Double($0) * 1.1, x: 28 + Double($0) * 18, y: 20) }
        let flashes = watch(Sky(bursts: bursts, lamps: Self.lamps), seconds: 5).flashes
        XCTAssertEqual(flashes.count, 3)
        for (flash, burst) in zip(flashes, bursts) {
            XCTAssertEqual(flash.onsetTime.seconds, burst.time, accuracy: 0.07)
            XCTAssertEqual(flash.centroid.x, (burst.x + 0.5) / 96, accuracy: 0.05)
        }
    }

    func testTwoBurstsAtOnceAreNotTakenForOneBetweenThem() throws {
        let large = Burst(time: 1, x: 24, y: 22, radius: 13), small = Burst(time: 1, x: 74, y: 24, radius: 7)
        let result = watch(Sky(bursts: [large, small], lamps: Self.lamps), seconds: 3)
        let flash = try XCTUnwrap(result.flashes.first)
        XCTAssertEqual(flash.centroid.x, 24.5 / 96, accuracy: 0.03, "it points at the larger one")
        let bloom = try XCTUnwrap(result.blooms.first)
        XCTAssertEqual(bloom.width, 26.0 / 96, accuracy: 0.05, "and measures only that one")
    }

    func testTheSparksOfOneShellStayTogether() throws {
        // A ring of single sparks, as an open chrysanthemum looks.
        let sparks = (0..<20).map { index -> Burst in
            let angle = Double(index) / 20 * 2 * Double.pi
            return Burst(time: 1, x: 48 + 14 * cos(angle), y: 26 + 14 * sin(angle), radius: 1.5)
        }
        let flash = try XCTUnwrap(watch(Sky(bursts: sparks), seconds: 3).flashes.first)
        XCTAssertEqual(flash.centroid.x, 48.5 / 96, accuracy: 0.03)
        XCTAssertEqual(flash.centroid.y, 26.5 / 54, accuracy: 0.05)
    }

    func testLightsAloneAreNoFlash() {
        XCTAssertTrue(watch(Sky(lamps: Self.lamps, shake: 1), seconds: 3).flashes.isEmpty)
        XCTAssertTrue(watch(Sky(lamps: Self.lamps, pan: 8), seconds: 3).flashes.isEmpty)
    }

    func testTheSizeOfTheOpenBurstIsMeasured() throws {
        let result = watch(Sky(bursts: [Burst(time: 1)], lamps: Self.lamps), seconds: 3)
        let bloom = try XCTUnwrap(result.blooms.first)
        XCTAssertEqual(result.blooms.count, 1)
        XCTAssertEqual(bloom.onset, result.flashes.first?.onsetTime, "a size belongs to its flash")
        XCTAssertFalse(bloom.touchesEdge)
        XCTAssertEqual(bloom.width, 24.0 / 96, accuracy: 0.05)
    }

    func testACutOffBurstHasNoSize() throws {
        let result = watch(Sky(bursts: [Burst(time: 1, x: 3)]), seconds: 3)
        let bloom = try XCTUnwrap(result.blooms.first)
        XCTAssertTrue(bloom.touchesEdge)
        let camera = CameraIntrinsics(fx: 1600, fy: 1600, cx: 960, cy: 540, width: 1920, height: 1080)
        XCTAssertNil(bloom.angle(at: NormalizedPoint(x: 0, y: 0.5), intrinsics: camera))
    }

    func testTheAngleGivesTheDiameter() throws {
        // 280 m at 1100 m, seen by a camera with a focal length of 1600 pixels.
        let camera = CameraIntrinsics(fx: 1600, fy: 1600, cx: 960, cy: 540, width: 1920, height: 1080)
        let bloom = Bloom(onset: CaptureTimestamp(seconds: 0), width: 280.0 / 1100 * 1600 / 1920)
        let angle = try XCTUnwrap(bloom.angle(at: NormalizedPoint(x: 0.5, y: 0.5), intrinsics: camera))
        XCTAssertEqual(angle * 1100, 280, accuracy: 3)
    }

    func testMalformedInputIsSafe() {
        let sample = SkyChangeAnalyzer().process(luma: [1, 2], width: 10, height: 10, time: CaptureTimestamp(seconds: 0))
        XCTAssertEqual(sample.brightArea, 0)
    }
}
