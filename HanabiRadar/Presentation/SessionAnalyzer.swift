import Foundation
import HanabiCore
import HanabiCapture

/// Turns a session's detected candidates into an honest result. It pairs the flash/audio
/// candidates into sightings (the tested `BurstPipeline` tail), picks the most confident
/// burst, and runs `BurstSolver` + `UncertaintyEstimator` so the result screen shows a real
/// estimate with Monte Carlo error bars. Pure orchestration over the tested core.
struct SessionAnalyzer {

    struct Result {
        /// The most confident burst, shown on the result screen.
        var estimate: BurstEstimate
        var uncertainty: UncertaintyResult
        /// Representative observer for the session (the best burst's observer), used when
        /// persisting the session summary.
        var observer: GeodeticCoordinate
        /// Session-level launch-area summary aggregated over every paired burst — the input
        /// to the saved history record (§16.4).
        var summary: SessionSummary
        /// Total sightings paired this session (the result shows the most confident one).
        var sightingCount: Int
        /// True when live WeatherKit conditions were applied (so Apple's attribution must be shown).
        var weatherLive: Bool = false
        /// The air temperature at the observer used for the sound speed (a fixed fallback
        /// value when `weatherLive` is false).
        var temperatureCelsius: Double
    }

    /// Live conditions used to size the error bars honestly (§14): the observer's weather
    /// plus the sensor accuracies in effect during the measurement.
    struct Conditions {
        var weather: WeatherConditions
        var horizontalAccuracy: Double
        var verticalAccuracy: Double
        var headingAccuracyDegrees: Double
        var frameRate: Double
    }

    /// Returns the best burst's estimate + uncertainty, or `nil` when no flash/audio pair
    /// could be formed (nothing to show honestly).
    func analyze(
        flashes: [FlashCandidate],
        transients: [AudioTransientCandidate],
        timeline: SynchronizedTimeline,
        intrinsics: CameraIntrinsics,
        conditions: Conditions,
        cameraToDevice: Quaternion = .identity,
        elevationProvider: ElevationProviding? = nil,
        weatherProvider: WeatherConditionsProviding? = nil
    ) async -> Result? {
        let sightings = BurstPipeline().sightings(
            flashes: flashes, transients: transients, timeline: timeline, intrinsics: intrinsics,
            cameraToDevice: cameraToDevice
        )
        guard sightings.isEmpty == false else { return nil }

        let solver = BurstSolver()

        // Live conditions at the observer (bounded wait; any failure keeps the fallback values and
        // the result then reports weather correction as not applied).
        var observerWeather = conditions.weather
        var weatherLive = false
        if let weatherProvider, let first = sightings.first {
            let observer = first.sighting.observer
            if let live = await Self.withTimeout(seconds: 6, { try await weatherProvider.conditions(at: observer) }) {
                observerWeather = live
                weatherLive = true
            }
        }

        // Deterministic estimate for every burst (cheap: no weather/elevation providers),
        // aggregated into the session's launch-area summary.
        var sessionBursts: [SessionBurst] = []
        var estimateBySightingIndex: [Int: BurstEstimate] = [:]
        for (index, detected) in sightings.enumerated() {
            let estimate = await solver.solve(
                detected.sighting, observerWeather: observerWeather,
                weatherProvider: weatherLive ? weatherProvider : nil,
                elevationProvider: elevationProvider
            )
            estimateBySightingIndex[index] = estimate
            sessionBursts.append(SessionBurst(
                id: "\(index)",
                subpoint: estimate.subpoint,
                confidence: burstConfidence(detected),
                lineOfSightDistance: estimate.lineOfSightDistance,
                burstAltitude: estimate.burst.altitude
            ))
        }
        let summary = SessionAggregator().summarize(sessionBursts)

        // The result screen shows the single most confident burst, with full uncertainty.
        let bestIndex = sightings.indices.max(by: {
            sightings[$0].pairingConfidence < sightings[$1].pairingConfidence
        }) ?? sightings.startIndex
        let best = sightings[bestIndex]
        // Reuse the estimate already computed for this sighting above (always present).
        guard let estimate = estimateBySightingIndex[bestIndex] else { return nil }
        let ray = solver.enuRay(for: best.sighting)
        let inputs = UncertaintyEstimator.Inputs.fromMeasurement(
            horizontalAccuracy: conditions.horizontalAccuracy,
            verticalAccuracy: conditions.verticalAccuracy,
            headingAccuracyDegrees: conditions.headingAccuracyDegrees,
            frameRate: conditions.frameRate,
            pairingConfidence: best.pairingConfidence
        )
        let uncertainty = UncertaintyEstimator().evaluate(
            observer: best.sighting.observer,
            enuRay: ray,
            deltaT: best.sighting.deltaT,
            weather: observerWeather,
            inputs: inputs
        )
        return Result(
            estimate: estimate,
            uncertainty: uncertainty,
            observer: best.sighting.observer,
            summary: summary,
            sightingCount: sightings.count,
            weatherLive: weatherLive,
            temperatureCelsius: observerWeather.temperatureCelsius
        )
    }

    /// Runs `operation`, giving up (returning nil) after `seconds` or on error.
    static func withTimeout<T: Sendable>(
        seconds: Double, _ operation: @escaping @Sendable () async throws -> T
    ) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { try? await operation() }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    /// A cheap per-burst confidence for clustering weight / gating: the product of the
    /// pairing, flash and audio confidences (all 0...1), so a weak flash, a weak bang, or a
    /// weak pairing each pulls the burst's influence down without a per-burst Monte Carlo run.
    private func burstConfidence(_ detected: DetectedSighting) -> Double {
        detected.pairingConfidence * detected.flashConfidence * detected.audioConfidence
    }
}
