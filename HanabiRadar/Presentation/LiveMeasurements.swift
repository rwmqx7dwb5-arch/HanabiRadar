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
}

/// What is known so far in a running session. Pure, so it is unit-tested without sensors.
struct LiveMeasurements: Equatable {
    var measured: [LiveMeasurement] = []
    /// Onset (capture clock) of the flash whose bang is still on its way, if any.
    var pendingFlashSeconds: Double?

    /// Live figures assume 20 °C air; the analysis replaces this with the actual conditions.
    static let soundSpeed = SoundSpeedModel().drySpeed(temperatureCelsius: 20)
    /// How long a flash is waited for. Longer means it was missed or too far to hear.
    static let maxWaitSeconds = PairingConfig().maxDeltaT

    static func resolve(
        flashes: [FlashCandidate], transients: [AudioTransientCandidate], nowSeconds: Double
    ) -> LiveMeasurements {
        // The same pairing the analysis uses, so the live list and the result agree.
        let pairs = EventPairingEngine().pair(flashes: flashes, audio: EchoDetector().annotate(transients))
        let measured = pairs.enumerated().map { index, pair in
            LiveMeasurement(
                id: index + 1, flashSeconds: pair.best.flash.onsetTime.seconds,
                delaySeconds: pair.best.deltaT, distanceMeters: pair.best.deltaT * soundSpeed
            )
        }
        // Sound arrives in order, so only flashes after the last matched one can still be waited for.
        let lastMatched = measured.last?.flashSeconds ?? -Double.infinity
        let pending = flashes.map(\.onsetTime.seconds)
            .filter { $0 > lastMatched && nowSeconds - $0 <= maxWaitSeconds }
            .min()
        return LiveMeasurements(measured: measured, pendingFlashSeconds: pending)
    }
}

/// Maps microphone energy (RMS) to a 0...1 level on a decibel scale, as loudness is heard.
enum AudioLevel {
    static func normalized(energy: Double) -> Double {
        guard energy > 0, energy.isFinite else { return 0 }
        return min(max((20 * log10(energy) + 60) / 60, 0), 1)
    }
}
