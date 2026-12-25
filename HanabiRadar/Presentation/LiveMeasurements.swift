import Foundation
import HanabiCore
import HanabiCapture

/// A flash and bang matched while measuring: enough to tell the user "about this far" at once,
/// before the full analysis with weather, elevation and error bars.
struct LiveMeasurement: Equatable, Identifiable {
    /// 1-based position in the session.
    let id: Int
    let flashSeconds: Double
    let delaySeconds: Double
    let distanceMeters: Double
    /// How wide it opened, if that could be measured.
    var bloomMeters: Double?
}

/// What is known so far in a running session. Pure, so it is unit-tested without sensors.
struct LiveMeasurements: Equatable {
    var measured: [LiveMeasurement] = []
    /// Onset (capture clock) of the flash whose bang is still on its way, if any.
    var pendingFlashSeconds: Double?
    /// How long that flash is waited for.
    var waitSeconds = LiveMeasurements.maxWaitSeconds

    /// Live figures assume 20 °C air; the analysis replaces this with the actual conditions.
    static let soundSpeed = SoundSpeedModel().drySpeed(temperatureCelsius: 20)
    /// How long a flash is waited for. Longer means it was missed or too far to hear.
    static let maxWaitSeconds = PairingConfig().maxDeltaT

    static func resolve(
        flashes: [FlashCandidate], transients: [AudioTransientCandidate], nowSeconds: Double,
        excludedFlashes: Set<Double> = [], chosenBangs: [Double: Double] = [:]
    ) -> LiveMeasurements {
        // The same pairing the analysis uses, so the live list and the result agree.
        let pairs = EventPairingEngine().pair(
            flashes: flashes, audio: EchoDetector().annotate(transients), chosenBangs: chosenBangs
        )
        // Dropped after pairing, so a removed burst can't hand its bang to another flash.
        let kept = pairs.filter { !excludedFlashes.contains($0.best.flash.onsetTime.seconds) }
        let measured = kept.enumerated().map { index, pair in
            LiveMeasurement(
                id: index + 1, flashSeconds: pair.best.flash.onsetTime.seconds,
                delaySeconds: pair.best.deltaT, distanceMeters: pair.best.deltaT * soundSpeed,
                bloomMeters: pair.best.flash.bloomAngle.map { $0 * pair.best.deltaT * soundSpeed }
            )
        }
        // Sound arrives in order, so only flashes after the last matched one can still be waited for.
        let waitSeconds = patience(delays: kept.map(\.best.deltaT))
        let lastMatched = pairs.last?.best.flash.onsetTime.seconds ?? -Double.infinity
        let pending = flashes.map(\.onsetTime.seconds)
            .filter { $0 > lastMatched && nowSeconds - $0 <= waitSeconds && !excludedFlashes.contains($0) }
            .min()
        return LiveMeasurements(measured: measured, pendingFlashSeconds: pending, waitSeconds: waitSeconds)
    }

    /// Once two bursts have shown how long the sound takes, a bang well overdue was missed, and
    /// waiting on would hide the next firework. A later bang is still matched if it does come.
    static func patience(delays: [Double]) -> Double {
        guard delays.count > 1 else { return maxWaitSeconds }
        let usual = Statistics.median(delays)
        return min(max(usual * 1.5, usual + 3), maxWaitSeconds)
    }
}

extension LiveMeasurements {
    /// How long the bang usually takes in this session, for "about N seconds to go".
    var usualDelaySeconds: Double? {
        measured.isEmpty ? nil : Statistics.median(measured.map(\.delaySeconds))
    }
}

/// The scale of the strip along which the sound travels. Pure, so it is unit-tested.
enum SoundTrackScale {
    /// A round distance in the user's unit that holds everything shown on the strip.
    static func outerMeters(farthestMeters: Double, metric: Bool) -> Double {
        let mile = 1609.344
        let steps: [Double] = metric
            ? [1000, 2000, 3000, 5000, 8000, 12_000]
            : [0.5 * mile, mile, 2 * mile, 3 * mile, 5 * mile, 8 * mile]
        return steps.first { $0 >= farthestMeters } ?? farthestMeters
    }
}

/// Maps microphone energy (RMS) to a 0...1 level on a decibel scale, as loudness is heard.
enum AudioLevel {
    static func normalized(energy: Double) -> Double {
        guard energy > 0, energy.isFinite else { return 0 }
        return min(max((20 * log10(energy) + 60) / 60, 0), 1)
    }
}
