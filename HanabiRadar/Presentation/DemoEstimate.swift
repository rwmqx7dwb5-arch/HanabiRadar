import Foundation
import HanabiCore

/// Fixed sample estimates for the "see a sample result" screen. Not a real measurement; they
/// exercise the real core (`BurstSolver` + `UncertaintyEstimator`).
enum DemoEstimate {
    static let observer = GeodeticCoordinate(latitude: 35.681, longitude: 139.767, altitude: 30)

    /// One deterministic estimate plus its Monte Carlo uncertainty.
    static func sample() -> (observer: GeodeticCoordinate, estimate: BurstEstimate, uncertainty: UncertaintyResult) {
        let burst = burst(id: 1, azimuth: 45, elevation: 40, delay: 4.0, pairing: 0.85)
        return (observer, burst.estimate, burst.uncertainty)
    }

    /// A whole sample session: a few bursts from about the same place. Static, so the Monte
    /// Carlo runs happen once.
    static let session: SessionAnalyzer.Result = {
        let bursts = [
            burst(id: 1, azimuth: 43, elevation: 21, delay: 4.12, pairing: 0.80),
            burst(id: 2, azimuth: 45, elevation: 25, delay: 4.21, pairing: 0.90),
            burst(id: 3, azimuth: 47, elevation: 18, delay: 4.05, pairing: 0.72),
            burst(id: 4, azimuth: 44, elevation: 27, delay: 4.30, pairing: 0.55),
        ]
        let summary = SessionAggregator().summarize(bursts.map { burst in
            SessionBurst(
                id: "\(burst.id)", subpoint: burst.estimate.subpoint, confidence: burst.uncertainty.confidence,
                lineOfSightDistance: burst.estimate.lineOfSightDistance, burstAltitude: burst.estimate.burst.altitude
            )
        })
        return SessionAnalyzer.Result(
            bursts: bursts, bestBurstID: 2, observer: observer, summary: summary, temperatureCelsius: 26
        )
    }()

    private static func burst(
        id: Int, azimuth: Double, elevation: Double, delay: Double, pairing: Double
    ) -> SessionAnalyzer.Burst {
        let azimuthRadians = azimuth * .pi / 180
        let elevationRadians = elevation * .pi / 180
        let ray = Vector3(
            cos(elevationRadians) * sin(azimuthRadians),
            cos(elevationRadians) * cos(azimuthRadians),
            sin(elevationRadians)
        )
        let estimate = BurstSolver().estimate(
            observer: observer, enuRay: ray, deltaT: delay, effectiveSoundSpeed: 347.0, iterations: 1
        )
        let uncertainty = UncertaintyEstimator().evaluate(
            observer: observer, enuRay: ray, deltaT: delay,
            weather: WeatherConditions(temperatureCelsius: 26),
            inputs: .fromMeasurement(
                horizontalAccuracy: 10, verticalAccuracy: 15, headingAccuracyDegrees: 6,
                frameRate: 60, pairingConfidence: pairing, sampleCount: 400
            )
        )
        return SessionAnalyzer.Burst(id: id, estimate: estimate, uncertainty: uncertainty)
    }
}
