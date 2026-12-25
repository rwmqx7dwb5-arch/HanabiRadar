import Foundation
import HanabiCore
import HanabiCapture

/// Turns a session's detected candidates into an honest result. It pairs the flash/audio
/// candidates into sightings (the tested `BurstPipeline` tail), picks the most confident
/// burst, and runs `BurstSolver` + `UncertaintyEstimator` so the result screen shows a real
/// estimate with Monte Carlo error bars. Pure orchestration over the tested core.
struct SessionAnalyzer {

    /// One burst of the session with its error bars.
    struct Burst: Identifiable {
        /// 1-based position in the session.
        var id: Int
        var estimate: BurstEstimate
        var uncertainty: UncertaintyResult
        /// Weight of this burst when the launch area is estimated: the pairing confidence, which
        /// already combines how clear the flash and the bang were.
        var clusterWeight: Double
        /// Onset of its flash on the capture clock, which identifies it across analyses.
        var flashSeconds: Double
        /// The angle (radians) it filled once open, if it was measured.
        var bloomAngle: Double?
        /// Seconds since the first burst of the session.
        var elapsedSeconds = 0.0
        /// False when nobody knows how high the user stood, so no height above the sea can be told.
        var hasAltitude = true
        /// The user marked the flash or the bang by hand.
        var isTimedByHand = false
        /// Other sounds that may have been its bang, soonest first.
        var bangChoices: [BangChoice] = []
        var picture: FireworkPicture?

        var summary: BurstSummary {
            var summary = BurstSummary(id: id, estimate: estimate, uncertainty: uncertainty, bloomAngle: bloomAngle)
            summary.elapsedSeconds = elapsedSeconds
            summary.pairingConfidence = clusterWeight
            if isTimedByHand { summary.isTimedByHand = true }
            return summary
        }
    }

    /// A sound the user can say was the bang of a burst.
    struct BangChoice: Equatable, Identifiable {
        /// Its onset on the capture clock.
        var bangSeconds: Double
        var delaySeconds: Double
        var id: Double { bangSeconds }

        /// What is worth offering: the likeliest few, without echoes.
        static func choices(from pairings: [BurstPairing]) -> [BangChoice] {
            pairings.filter { $0.audio.echoProbability < 0.6 }.prefix(4)
                .map { BangChoice(bangSeconds: $0.audio.onsetTime.seconds, delaySeconds: $0.deltaT) }
                .sorted { $0.delaySeconds < $1.delaySeconds }
        }
    }

    struct Result {
        /// Every paired burst in the order they went off; never empty.
        var bursts: [Burst]
        /// The most confident burst, which the result screen opens on.
        var bestBurstID: Int
        var best: Burst { bursts.first { $0.id == bestBurstID } ?? bursts[0] }
        var estimate: BurstEstimate { best.estimate }
        var uncertainty: UncertaintyResult { best.uncertainty }
        /// Representative observer for the session (the best burst's observer), used when
        /// persisting the session summary.
        var observer: GeodeticCoordinate
        /// Session-level launch-area summary aggregated over every paired burst — the input
        /// to the saved history record (§16.4).
        var summary: SessionSummary
        /// Where the fireworks went up from, most-used first; empty until enough agree.
        var launchSites: [LaunchSite] {
            LaunchSite.sites(in: summary, bursts: bursts.map(\.summary), observer: observer)
        }
        /// Total sightings paired this session.
        var sightingCount: Int { bursts.count }
        /// True when live WeatherKit conditions were applied (so Apple's attribution must be shown).
        var weatherLive: Bool = false
        /// The air temperature at the observer used for the sound speed (a fixed fallback
        /// value when `weatherLive` is false).
        var temperatureCelsius: Double

        /// The same session without one burst, e.g. a car headlight taken for a firework. The
        /// rest keep their estimates and are renumbered. The last burst can't be removed.
        func removing(burstID: Int) -> Result {
            var kept = bursts.filter { $0.id != burstID }
            guard !kept.isEmpty, kept.count < bursts.count else { return self }
            let previousBest = bestBurstID
            let newBest = kept.firstIndex { $0.id == previousBest }
                ?? kept.indices.max { kept[$0].uncertainty.confidence < kept[$1].uncertainty.confidence }
                ?? 0
            for index in kept.indices { kept[index].id = index + 1 }
            var copy = self
            copy.bursts = kept
            copy.bestBurstID = newBest + 1
            copy.summary = SessionAnalyzer.summarize(kept)
            return copy
        }
    }

    static func summarize(_ bursts: [Burst]) -> SessionSummary {
        SessionAggregator().summarize(bursts.map { burst in
            SessionBurst(
                id: "\(burst.id)", subpoint: burst.estimate.subpoint, confidence: burst.clusterWeight,
                lineOfSightDistance: burst.estimate.lineOfSightDistance, burstAltitude: burst.estimate.burst.altitude
            )
        })
    }

    /// Live conditions used to size the error bars honestly (§14): the observer's weather
    /// plus the sensor accuracies in effect during the measurement.
    struct Conditions {
        var weather: WeatherConditions
        var horizontalAccuracy: Double
        var verticalAccuracy: Double
        /// Used (as one sigma) for bursts without a compass reading of their own.
        var headingAccuracyDegrees: Double
        var frameRate: Double
        /// The direction can't be better than this (one sigma) whatever the compass says.
        var minimumHeadingDegrees = CompassAccuracy.bestSigma
    }

    /// Without a weather report the air may be far from the assumed 20 °C, and windy.
    private static let guessedWeather = (temperatureSigma: 8.0, windSigma: 3.0)
    private static let reportedWeather = (temperatureSigma: 2.0, windSigma: 1.5)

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
        weatherProvider: WeatherConditionsProviding? = nil,
        excludedFlashes: Set<Double> = [],
        chosenBangs: [Double: Double] = [:]
    ) async -> Result? {
        let sightings = BurstPipeline().sightings(
            flashes: flashes, transients: transients, timeline: timeline, intrinsics: intrinsics,
            cameraToDevice: cameraToDevice, chosenBangs: chosenBangs
        ).filter { !excludedFlashes.contains($0.flashSeconds) }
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

        // The most confident burst goes first, so it is the one that gets the ground elevation
        // and local weather if the network is too slow for all of them.
        let bestIndex = sightings.indices.max(by: {
            sightings[$0].pairingConfidence < sightings[$1].pairingConfidence
        }) ?? sightings.startIndex
        let order = [bestIndex] + sightings.indices.filter { $0 != bestIndex }
        let burstWeather: WeatherConditionsProviding? = weatherLive ? weatherProvider.map { CachingWeatherProvider($0) } : nil
        var elevation = elevationProvider
        let deadline = Date().addingTimeInterval(Self.lookupBudgetSeconds)

        var estimates: [Int: (estimate: BurstEstimate, hasAltitude: Bool)] = [:]
        var spreads: [Int: SpreadInputs] = [:]
        for index in order {
            let detected = sightings[index]
            let hasTime = Date() < deadline
            // The ground below only gives a height when the user's own altitude is known.
            let hasAltitude = detected.location?.hasAltitude ?? true
            let ground = hasTime && hasAltitude ? elevation : nil
            let estimate = await solver.solve(
                detected.sighting, observerWeather: observerWeather,
                weatherProvider: hasTime ? burstWeather : nil,
                elevationProvider: ground
            )
            // No elevation here means no network or no coverage; asking again for every other
            // burst would only add a timeout each.
            if ground != nil, estimate.groundElevation == nil { elevation = nil }

            // The accuracy at the moment of this burst, not a typical one.
            let heading = detected.headingAccuracyDegrees.map(CompassAccuracy.sigma) ?? conditions.headingAccuracyDegrees
            let fix = detected.location.flatMap { $0.horizontalAccuracy > 0 ? $0 : nil }
            // A firework marked by hand was only roughly in the middle of the picture.
            let aim = detected.flashIsManual ? HandMark.aimSigmaDegrees : 0
            let spread = weatherLive ? Self.reportedWeather : Self.guessedWeather
            estimates[index] = (estimate, hasAltitude)
            spreads[index] = SpreadInputs(
                observer: detected.sighting.observer,
                enuRay: solver.enuRay(for: detected.sighting),
                deltaT: detected.sighting.deltaT,
                weather: observerWeather,
                inputs: .fromMeasurement(
                    horizontalAccuracy: fix?.horizontalAccuracy ?? conditions.horizontalAccuracy,
                    verticalAccuracy: fix.flatMap { $0.hasAltitude ? $0.verticalAccuracy : nil }
                        ?? conditions.verticalAccuracy,
                    headingAccuracyDegrees: hypot(max(heading, conditions.minimumHeadingDegrees), aim),
                    frameRate: conditions.frameRate,
                    pairingConfidence: detected.pairingConfidence,
                    bangOnsetSigmaSeconds: max(detected.handTimingSigma, 0.003),
                    temperatureSigma: spread.temperatureSigma,
                    elevationSigma: hypot(1.5, aim),
                    windSpeedSigma: spread.windSigma
                )
            )
        }

        let uncertainties = await Self.uncertainties(of: spreads)
        var bursts: [Burst] = []
        for (index, detected) in sightings.enumerated() {
            guard let solved = estimates[index], let uncertainty = uncertainties[index] else { continue }
            bursts.append(Burst(
                id: index + 1, estimate: solved.estimate, uncertainty: uncertainty,
                clusterWeight: detected.pairingConfidence, flashSeconds: detected.flashSeconds,
                bloomAngle: detected.bloomAngle,
                elapsedSeconds: detected.flashSeconds - sightings[0].flashSeconds, hasAltitude: solved.hasAltitude,
                isTimedByHand: detected.flashIsManual || detected.bangIsManual,
                bangChoices: BangChoice.choices(from: detected.alternatives)
            ))
        }
        return Result(
            bursts: bursts,
            bestBurstID: bestIndex + 1,
            observer: sightings[bestIndex].sighting.observer,
            summary: Self.summarize(bursts),
            weatherLive: weatherLive,
            temperatureCelsius: observerWeather.temperatureCelsius
        )
    }

    /// What the error bars of one burst are worked out from.
    private struct SpreadInputs: Sendable {
        var observer: GeodeticCoordinate
        var enuRay: Vector3
        var deltaT: Double
        var weather: WeatherConditions
        var inputs: UncertaintyEstimator.Inputs
    }

    /// Thousands of trials for each burst, on every core: a long show has hundreds of bursts. The
    /// trials are seeded, so the order they finish in changes nothing.
    private static func uncertainties(of bursts: [Int: SpreadInputs]) async -> [Int: UncertaintyResult] {
        await withTaskGroup(of: (Int, UncertaintyResult).self) { group in
            for (index, burst) in bursts {
                group.addTask {
                    (index, UncertaintyEstimator().evaluate(
                        observer: burst.observer, enuRay: burst.enuRay, deltaT: burst.deltaT,
                        weather: burst.weather, inputs: burst.inputs
                    ))
                }
            }
            var results: [Int: UncertaintyResult] = [:]
            for await (index, result) in group { results[index] = result }
            return results
        }
    }

    /// How long per-burst network lookups may take in total before the rest go without them.
    static let lookupBudgetSeconds = 8.0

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
}

/// What the accuracy Core Location reports for the compass means for an estimate.
enum CompassAccuracy {
    /// No phone compass is better than this (degrees, one sigma), whatever it reports.
    static let bestSigma = 3.0
    /// From here on it is worth asking for a calibration.
    static let poorDegrees = 25.0

    /// The reported figure is the largest deviation to expect, so about two sigma.
    static func sigma(reportedDegrees: Double) -> Double {
        min(max(reportedDegrees / 2, bestSigma), 45)
    }

    static func isPoor(reportedDegrees: Double) -> Bool { reportedDegrees > poorDegrees }
}

/// Remembers conditions per ~5 km cell, finer than weather data varies: the bursts of a session
/// are close together, so they need one request instead of several each.
actor CachingWeatherProvider: WeatherConditionsProviding {
    private let base: WeatherConditionsProviding
    private var cache: [String: WeatherConditions] = [:]

    init(_ base: WeatherConditionsProviding) { self.base = base }

    func conditions(at coordinate: GeodeticCoordinate) async throws -> WeatherConditions {
        let key = "\(Int((coordinate.latitude * 20).rounded())),\(Int((coordinate.longitude * 20).rounded()))"
        if let hit = cache[key] { return hit }
        let value = try await base.conditions(at: coordinate)
        cache[key] = value
        return value
    }
}

extension [Double: Double] {
    /// Bangs by flash with one more assigned; a bang belongs to one flash only.
    func assigning(bang: Double, to flash: Double) -> [Double: Double] {
        var copy = filter { $0.value != bang }
        copy[flash] = bang
        return copy
    }
}
