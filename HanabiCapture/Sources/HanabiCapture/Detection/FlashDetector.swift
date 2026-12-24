/// Tunables for the flash detector.
public struct FlashDetectorConfig: Sendable {
    /// Minimum rise of peak luminance over the rolling baseline to trigger an onset.
    public var onsetRise: Double
    /// Frames used for the rolling baseline (updated only while idle).
    public var baselineWindow: Int
    /// Reject onsets whose bright region covers more than this fraction (global exposure).
    public var maxBrightArea: Double
    /// Reject onsets where mean luminance rose more than this ratio of the peak rise
    /// (uniform brightening rather than a localized blob).
    public var globalRiseRatio: Double
    /// Minimum absolute peak luminance for a flash.
    public var minPeakLuminance: Double
    /// Peak is considered passed once luminance falls this far below the tracked peak.
    public var decayMargin: Double
    /// Safety cap on how many frames a single flash may keep rising.
    public var maxRisingFrames: Int
    /// A flash whose bright region never covers this fraction is a spark or a rising tail.
    public var minFlashArea: Double
    /// Seconds after an onset during which the same firework is still opening.
    public var refractorySeconds: Double

    public init(
        onsetRise: Double = 0.15,
        baselineWindow: Int = 15,
        maxBrightArea: Double = 0.5,
        globalRiseRatio: Double = 0.4,
        minPeakLuminance: Double = 0.3,
        decayMargin: Double = 0.08,
        maxRisingFrames: Int = 20,
        minFlashArea: Double = 0.0005,
        refractorySeconds: Double = 0.5
    ) {
        self.onsetRise = onsetRise
        self.baselineWindow = baselineWindow
        self.maxBrightArea = maxBrightArea
        self.globalRiseRatio = globalRiseRatio
        self.minPeakLuminance = minPeakLuminance
        self.decayMargin = decayMargin
        self.maxRisingFrames = maxRisingFrames
        self.minFlashArea = minFlashArea
        self.refractorySeconds = refractorySeconds
    }
}

/// Deterministic, explainable flash detector. Fed one frame's luminance features at a
/// time, it emits a `FlashCandidate` when a localized bright onset rises sharply and then
/// peaks. Global exposure changes and gradual ramps are rejected; edge-clipped flashes
/// are kept but down-weighted. One firework gives one flash, however slowly it fades.
public final class FlashDetector {
    private let config: FlashDetectorConfig
    /// The latest frames while nothing goes off.
    private var baseline: [FrameLuminanceSample] = []
    /// Every frame since the onset of the flash in progress, or empty.
    private var rise: [FrameLuminanceSample] = []
    private var lastOnset: Double?

    /// Onset of the flash in progress, if any.
    public var risingSince: CaptureTimestamp? { rise.first.map { $0.growingSince ?? $0.time } }

    public init(config: FlashDetectorConfig = FlashDetectorConfig()) {
        self.config = config
    }

    /// Feeds one frame; returns a `FlashCandidate` once a flash has peaked, else nil.
    public func process(_ frame: FrameLuminanceSample) -> FlashCandidate? {
        if rise.isEmpty {
            if startsFlash(frame) {
                rise = [frame]
            } else {
                baseline.append(frame)
                if baseline.count > config.baselineWindow { baseline.removeFirst() }
            }
            return nil
        }

        rise.append(frame)
        let peak = rise.map(\.peakLuminance).max() ?? 0
        let peaked = frame.peakLuminance < peak - config.decayMargin
        guard peaked || rise.count > config.maxRisingFrames else { return nil }

        let candidate = makeCandidate(
            basePeak: average(\.peakLuminance, fallback: 0), baseMean: average(\.meanLuminance, fallback: 0)
        )
        // The level the firework has reached is the new normal: only something brighter or
        // larger is another one, not this one still burning.
        baseline = Array(rise.suffix(config.baselineWindow))
        rise.removeAll()
        guard candidate.brightArea >= config.minFlashArea else { return nil }
        lastOnset = candidate.onsetTime.seconds
        return candidate
    }

    private func startsFlash(_ frame: FrameLuminanceSample) -> Bool {
        if let lastOnset, abs(frame.time.seconds - lastOnset) < config.refractorySeconds { return false }
        let peakRise = frame.peakLuminance - average(\.peakLuminance, fallback: frame.peakLuminance)
        let meanRise = frame.meanLuminance - average(\.meanLuminance, fallback: frame.meanLuminance)
        // Among fireworks still glowing the peak can't rise any more, but the lit area does.
        let areaJumped = frame.brightArea
            >= 3 * average(\.brightArea, fallback: frame.brightArea) + 4 * config.minFlashArea
        guard peakRise >= config.onsetRise || areaJumped else { return false }
        let allowedRise = areaJumped ? Swift.max(peakRise, config.onsetRise) : peakRise
        return frame.peakLuminance >= config.minPeakLuminance
            && frame.brightArea <= config.maxBrightArea
            && meanRise <= config.globalRiseRatio * allowedRise
    }

    private func makeCandidate(basePeak: Double, baseMean: Double) -> FlashCandidate {
        // `rise` is never empty here. The first of equally bright frames is the peak.
        let onset = rise[0]
        let peak = rise.dropFirst().reduce(onset) { $1.peakLuminance > $0.peakLuminance ? $1 : $0 }
        // Where most new light appeared at once is where it burst.
        let widest = rise.dropFirst().reduce(onset) { $1.brightArea > $0.brightArea ? $1 : $0 }
        let peakRise = peak.peakLuminance - basePeak
        let meanRise = peak.meanLuminance - baseMean

        let sharpness = clamp01(peakRise / 0.4)
        let localization = clamp01(1.0 - widest.brightArea / Swift.max(config.maxBrightArea, 1e-9))
        let globalPenalty = (peakRise > 0 && meanRise > 0) ? clamp01(meanRise / peakRise) : 0.0
        let edgePenalty = widest.atFrameEdge ? 0.3 : 0.0
        let confidence = clamp01(0.5 * sharpness + 0.4 * localization + 0.1 - 0.3 * globalPenalty - edgePenalty)

        return FlashCandidate(
            onsetTime: onset.growingSince ?? onset.time,
            peakTime: peak.time,
            centroid: widest.brightCentroid,
            peakLuminance: peak.peakLuminance,
            brightArea: widest.brightArea,
            visualConfidence: confidence,
            atFrameEdge: widest.atFrameEdge
        )
    }

    private func average(_ value: (FrameLuminanceSample) -> Double, fallback: Double) -> Double {
        baseline.isEmpty ? fallback : baseline.map(value).reduce(0, +) / Double(baseline.count)
    }

    private func clamp01(_ value: Double) -> Double {
        Swift.max(0.0, Swift.min(1.0, value))
    }
}
