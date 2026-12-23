import Foundation
import HanabiCore

/// A fixed sample estimate for the "see a sample result" screen. Not a real measurement.
enum DemoEstimate {
    /// A deterministic estimate plus its Monte Carlo uncertainty, so the
    /// result screen can render honest error bars and confidence. Not a real measurement;
    /// it exercises the real core (`BurstSolver` + `UncertaintyEstimator`).
    static func sample() -> (observer: GeodeticCoordinate, estimate: BurstEstimate, uncertainty: UncertaintyResult) {
        let observer = GeodeticCoordinate(latitude: 35.681, longitude: 139.767, altitude: 30)
        let azimuth = 45.0 * .pi / 180
        let elevation = 40.0 * .pi / 180
        let ray = Vector3(
            cos(elevation) * sin(azimuth),
            cos(elevation) * cos(azimuth),
            sin(elevation)
        )
        let estimate = BurstSolver().estimate(
            observer: observer, enuRay: ray, deltaT: 4.0, effectiveSoundSpeed: 343.0, iterations: 1
        )
        let uncertainty = UncertaintyEstimator().evaluate(
            observer: observer, enuRay: ray, deltaT: 4.0,
            weather: WeatherConditions(temperatureCelsius: 22),
            inputs: .fromMeasurement(
                horizontalAccuracy: 10, verticalAccuracy: 15, headingAccuracyDegrees: 6,
                frameRate: 60, pairingConfidence: 0.85, sampleCount: 400
            )
        )
        return (observer, estimate, uncertainty)
    }
}
