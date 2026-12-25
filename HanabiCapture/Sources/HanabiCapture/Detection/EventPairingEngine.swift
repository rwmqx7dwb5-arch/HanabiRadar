public struct PairingConfig: Sendable {
    /// The flash-to-bang delay must be at least this (0.25 s ~ 85 m).
    public var minDeltaT: Double
    /// ...and at most this.
    public var maxDeltaT: Double
    /// Bursts from one launch site arrive with nearly the same delay; this is how far (s) a
    /// delay may differ from the session's usual one (0.5 s ~ 170 m of slant distance).
    public var delayTolerance: Double
    /// How many flashes must share a delay before it counts as the session's usual one. While
    /// only two flashes have been answered, those two are enough.
    public var minConsistentFlashes: Int
    /// Bangs this late (s) count half when a flash has several to choose from: fireworks are
    /// mostly watched from nearer, and a later sound is more likely that of the next one.
    public var halfWeightDelay: Double

    public init(
        minDeltaT: Double = 0.25, maxDeltaT: Double = 30.0,
        delayTolerance: Double = 0.5, minConsistentFlashes: Int = 3, halfWeightDelay: Double = 10
    ) {
        self.minDeltaT = minDeltaT
        self.maxDeltaT = maxDeltaT
        self.delayTolerance = delayTolerance
        self.minConsistentFlashes = minConsistentFlashes
        self.halfWeightDelay = halfWeightDelay
    }
}

/// One flash paired with one audio transient.
public struct BurstPairing: Sendable, Equatable {
    public var flash: FlashCandidate
    public var audio: AudioTransientCandidate
    public var deltaT: Double
    public var pairingConfidence: Double
    public var isUserCorrected: Bool

    public init(
        flash: FlashCandidate,
        audio: AudioTransientCandidate,
        deltaT: Double,
        pairingConfidence: Double,
        isUserCorrected: Bool = false
    ) {
        self.flash = flash
        self.audio = audio
        self.deltaT = deltaT
        self.pairingConfidence = pairingConfidence
        self.isUserCorrected = isUserCorrected
    }
}

/// The best pairing for a flash plus the other plausible audio matches (kept so the user
/// can pick a different one when the choice is ambiguous).
public struct PairedBurst: Sendable {
    public var best: BurstPairing
    public var alternatives: [BurstPairing]

    public init(best: BurstPairing, alternatives: [BurstPairing]) {
        self.best = best
        self.alternatives = alternatives
    }
}

/// Pairs flashes with audio transients, keeping multiple hypotheses. It never assumes the
/// "next" sound is the match: candidates are scored by flash quality, audio quality, and
/// (1 - echo probability), within the physically plausible delay window. Of several, a late
/// one has to be clearer than an early one, or a distance would change with every new bang.
///
/// Two things keep a rapid series of fireworks from being mixed up: one bang belongs to at
/// most one flash, and once several flashes agree on a delay (they come from the same launch
/// site) that delay decides which bang belongs to which flash.
public struct EventPairingEngine: Sendable {

    public init() {}

    /// `chosenBangs` holds what the user corrected: the onset of a flash, and that of its bang.
    public func pair(
        flashes: [FlashCandidate],
        audio: [AudioTransientCandidate],
        config: PairingConfig = PairingConfig(),
        chosenBangs: [Double: Double] = [:]
    ) -> [PairedBurst] {
        let ordered = flashes.sorted { $0.onsetTime.seconds < $1.onsetTime.seconds }
        let heard = Heard(audio)
        let options = ordered.map { candidates(for: $0, heard: heard, config: config) }
        var usedAudio: Set<Int> = []
        var results: [Int: PairedBurst] = [:]
        var voters = options

        // The user knows best.
        for (index, all) in options.enumerated() {
            guard let bang = chosenBangs[ordered[index].onsetTime.seconds], var chosen = all.first(where: {
                abs($0.pairing.audio.onsetTime.seconds - bang) < 1e-6 && !usedAudio.contains($0.audioIndex)
            }) else { continue }
            chosen.pairing.isUserCorrected = true
            chosen.pairing.pairingConfidence = Swift.max(chosen.pairing.pairingConfidence, Self.chosenConfidence)
            usedAudio.insert(chosen.audioIndex)
            results[index] = burst(chosen, among: all)
            // One bang put right tells how far away the others are, too.
            chosen.pairing.pairingConfidence = Self.chosenVote
            voters[index] = [chosen]
        }
        let usualDelay = usualDelay(voters, config: config)

        // Flashes that fit the usual delay choose first, so a stray flash can't take their bang.
        if let usualDelay {
            for (index, all) in options.enumerated() where results[index] == nil {
                let fitting = all.first {
                    !usedAudio.contains($0.audioIndex)
                        && abs($0.pairing.deltaT - usualDelay) <= config.delayTolerance
                }
                guard let chosen = fitting else { continue }
                usedAudio.insert(chosen.audioIndex)
                results[index] = burst(chosen, among: all)
            }
        }
        for (index, all) in options.enumerated() where results[index] == nil {
            guard var chosen = all.first(where: { !usedAudio.contains($0.audioIndex) }) else { continue }
            usedAudio.insert(chosen.audioIndex)
            // It disagrees with the rest of the session: possible (another site), but doubtful.
            if usualDelay != nil { chosen.pairing.pairingConfidence *= 0.5 }
            results[index] = burst(chosen, among: all)
        }
        return ordered.indices.compactMap { results[$0] }
    }

    /// A pairing the user chose is at least this sure, however faint its bang.
    private static let chosenConfidence = 0.7
    /// How much it counts towards the usual delay; a detected one counts 1 at most.
    private static let chosenVote = 2.0

    private struct Candidate {
        var audioIndex: Int
        var pairing: BurstPairing
        /// The pairing confidence, less for a late bang. Only orders the candidates of a flash.
        var rank: Double
    }

    /// The bangs in time order. A flash can only belong to those of the next half minute, so a
    /// long show doesn't take longer and longer to pair.
    private struct Heard {
        let bangs: [(index: Int, transient: AudioTransientCandidate)]

        init(_ audio: [AudioTransientCandidate]) {
            bangs = audio.enumerated().map { (index: $0.offset, transient: $0.element) }
                .sorted { $0.transient.onsetTime < $1.transient.onsetTime }
        }

        /// Position of the first bang at `seconds` or later.
        func firstPosition(from seconds: Double) -> Int {
            var low = 0, high = bangs.count
            while low < high {
                let middle = (low + high) / 2
                if bangs[middle].transient.onsetTime.seconds < seconds { low = middle + 1 } else { high = middle }
            }
            return low
        }
    }

    /// Every plausible bang for `flash`, best first.
    private func candidates(for flash: FlashCandidate, heard: Heard, config: PairingConfig) -> [Candidate] {
        var found: [Candidate] = []
        // A little early; the exact limits are checked below.
        let start = heard.firstPosition(from: flash.onsetTime.seconds + config.minDeltaT - 0.001)
        for (index, transient) in heard.bangs[start...] {
            let deltaT = transient.onsetTime.seconds - flash.onsetTime.seconds
            guard deltaT <= config.maxDeltaT else { break }
            guard deltaT >= config.minDeltaT else { continue }
            let sureness = confidence(flash: flash, audio: transient)
            let lateness = deltaT / config.halfWeightDelay
            found.append(Candidate(
                audioIndex: index,
                pairing: BurstPairing(flash: flash, audio: transient, deltaT: deltaT, pairingConfidence: sureness),
                rank: sureness / (1 + lateness * lateness)
            ))
        }
        return found.sorted { lhs, rhs in
            lhs.rank != rhs.rank ? lhs.rank > rhs.rank : lhs.pairing.deltaT < rhs.pairing.deltaT
        }
    }

    private func burst(_ chosen: Candidate, among all: [Candidate]) -> PairedBurst {
        PairedBurst(
            best: chosen.pairing,
            alternatives: all.filter { $0.audioIndex != chosen.audioIndex }.map(\.pairing)
        )
    }

    /// The delay most flashes agree on, or nil when too few do. Each flash votes once per 0.1 s
    /// bin, with its best bang within the tolerance; the best-supported bin wins.
    private func usualDelay(_ options: [[Candidate]], config: PairingConfig) -> Double? {
        let step = 0.1
        // Flashes still waiting for their bang have no say yet.
        let answered = options.filter { !$0.isEmpty }.count
        let needed = Swift.min(config.minConsistentFlashes, answered)
        guard needed >= 2, config.maxDeltaT > config.minDeltaT else { return nil }
        let binCount = Int(((config.maxDeltaT - config.minDeltaT) / step).rounded(.up)) + 1
        var scores = [Double](repeating: 0, count: binCount)
        var supports = [Int](repeating: 0, count: binCount)

        for candidates in options where !candidates.isEmpty {
            var votes = [Double](repeating: 0, count: binCount)
            for candidate in candidates {
                let deltaT = candidate.pairing.deltaT
                let low = (deltaT - config.delayTolerance - config.minDeltaT) / step
                let high = (deltaT + config.delayTolerance - config.minDeltaT) / step
                let first = Swift.max(0, Int(low.rounded(.up)))
                let last = Swift.min(binCount - 1, Int(high.rounded(.down)))
                guard first <= last else { continue }
                let weight = candidate.pairing.pairingConfidence
                for bin in first...last { votes[bin] = Swift.max(votes[bin], weight) }
            }
            for bin in votes.indices where votes[bin] > 0 {
                scores[bin] += votes[bin]
                supports[bin] += 1
            }
        }

        guard let best = scores.max(), best > 0,
              let start = scores.firstIndex(where: { $0 >= best - 1e-9 }) else { return nil }
        // Equally good neighbors form a plateau; its middle is the most central delay.
        var end = start
        while end + 1 < binCount, scores[end + 1] >= best - 1e-9 { end += 1 }
        let middle = (start + end) / 2
        guard supports[middle] >= needed else { return nil }
        return config.minDeltaT + Double(middle) * step
    }

    /// Rebuilds a pairing with a user-chosen audio transient (manual correction).
    public func override(flash: FlashCandidate, with audio: AudioTransientCandidate) -> BurstPairing {
        BurstPairing(
            flash: flash,
            audio: audio,
            deltaT: audio.onsetTime.seconds - flash.onsetTime.seconds,
            pairingConfidence: confidence(flash: flash, audio: audio),
            isUserCorrected: true
        )
    }

    private func confidence(flash: FlashCandidate, audio: AudioTransientCandidate) -> Double {
        let value = flash.visualConfidence * audio.transientConfidence * (1.0 - audio.echoProbability)
        return Swift.max(0.0, Swift.min(1.0, value))
    }
}
