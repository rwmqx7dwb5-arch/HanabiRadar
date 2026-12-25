import Foundation

/// Flashes and bangs the user reports with a tap, for when the detectors miss them: a firework too
/// faint for the camera, a bang drowned by the crowd, or no microphone at all. They run through the
/// same pairing and estimate as detected ones, with wider error bars.
public enum HandMark {
    /// People tap this long (s) after they saw or heard something.
    public static let flashReaction = 0.25
    public static let bangReaction = 0.20
    /// How far off (s, one sigma) a tap still is after that.
    public static let sigmaSeconds = 0.15
    /// How far (degrees, one sigma) the firework may have been from the middle of the picture, where
    /// it is assumed to be.
    public static let aimSigmaDegrees = 8.0

    /// A tap and a detection this close together (s) mean the same event.
    static let sameFlash = 0.8
    static let sameBang = 0.5

    /// Adds the flash reported by a tap at `time`; nil when it was detected or reported already.
    public static func addFlash(tappedAt time: CaptureTimestamp, to flashes: inout [FlashCandidate]) -> FlashCandidate? {
        let onset = CaptureTimestamp(seconds: time.seconds - flashReaction)
        guard !flashes.contains(where: { isNear($0.onsetTime, onset, within: sameFlash) }) else { return nil }
        let flash = FlashCandidate(
            onsetTime: onset, peakTime: onset, centroid: NormalizedPoint(x: 0.5, y: 0.5),
            peakLuminance: 0, brightArea: 0, visualConfidence: 0.7, atFrameEdge: false, isManual: true
        )
        flashes.append(flash)
        return flash
    }

    /// Adds the bang reported by a tap at `time`; nil when it was detected or reported already.
    public static func addBang(
        tappedAt time: CaptureTimestamp, to bangs: inout [AudioTransientCandidate]
    ) -> AudioTransientCandidate? {
        let onset = CaptureTimestamp(seconds: time.seconds - bangReaction)
        guard !bangs.contains(where: { isNear($0.onsetTime, onset, within: sameBang) }) else { return nil }
        let bang = AudioTransientCandidate(
            onsetTime: onset, peakTime: onset, peakEnergy: 0, transientConfidence: 0.9, isManual: true
        )
        bangs.append(bang)
        return bang
    }

    /// Adds a detected flash. It replaces a tap for the same one: detectors are slower to report,
    /// but far more exact.
    public static func add(_ flash: FlashCandidate, to flashes: inout [FlashCandidate]) {
        flashes.removeAll { $0.isManual && isNear($0.onsetTime, flash.onsetTime, within: sameFlash) }
        flashes.append(flash)
    }

    /// The same for a detected bang.
    public static func add(_ bang: AudioTransientCandidate, to bangs: inout [AudioTransientCandidate]) {
        bangs.removeAll { $0.isManual && isNear($0.onsetTime, bang.onsetTime, within: sameBang) }
        bangs.append(bang)
    }

    private static func isNear(_ a: CaptureTimestamp, _ b: CaptureTimestamp, within seconds: Double) -> Bool {
        abs(a.seconds - b.seconds) <= seconds
    }
}
