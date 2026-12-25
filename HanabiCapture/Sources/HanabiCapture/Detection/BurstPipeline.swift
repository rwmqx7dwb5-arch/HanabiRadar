import HanabiCore

/// A detected, paired burst turned into an estimator input.
public struct DetectedSighting: Sendable {
    public var sighting: BurstSolver.Sighting
    public var pairingConfidence: Double
    public var flashConfidence: Double
    public var audioConfidence: Double
    public var echoProbability: Double
    /// Onset of the flash on the capture clock; identifies the burst within its session.
    public var flashSeconds: Double
    /// The angle (radians) the open firework filled, if it was measured.
    public var bloomAngle: Double?
    /// The location fix used as the observer, with the accuracy it was reported with.
    public var location: LocationSample?
    /// How far off (degrees) the compass said it might be at the flash; nil when it said nothing.
    public var headingAccuracyDegrees: Double?
    /// The user marked the flash or the bang by hand, which is less exact than detecting it.
    public var flashIsManual: Bool
    public var bangIsManual: Bool
    /// The other bangs that could belong to this flash, most likely first.
    public var alternatives: [BurstPairing]

    public init(
        sighting: BurstSolver.Sighting,
        pairingConfidence: Double,
        flashConfidence: Double,
        audioConfidence: Double,
        echoProbability: Double,
        flashSeconds: Double,
        bloomAngle: Double? = nil,
        location: LocationSample? = nil,
        headingAccuracyDegrees: Double? = nil,
        flashIsManual: Bool = false,
        bangIsManual: Bool = false,
        alternatives: [BurstPairing] = []
    ) {
        self.sighting = sighting
        self.pairingConfidence = pairingConfidence
        self.flashConfidence = flashConfidence
        self.audioConfidence = audioConfidence
        self.echoProbability = echoProbability
        self.flashSeconds = flashSeconds
        self.bloomAngle = bloomAngle
        self.location = location
        self.headingAccuracyDegrees = headingAccuracyDegrees
        self.flashIsManual = flashIsManual
        self.bangIsManual = bangIsManual
        self.alternatives = alternatives
    }

    /// How far off (seconds, one sigma) the delay may be because of marks made by hand.
    public var handTimingSigma: Double {
        Double((flashIsManual ? 1 : 0) + (bangIsManual ? 1 : 0)).squareRoot() * HandMark.sigmaSeconds
    }
}

/// Ties detection to estimation: runs the flash/audio/echo detectors and the pairing
/// engine over feature streams, then, at each flash onset, reads the interpolated
/// attitude (device->ENU) and best observer location from the timeline and builds a
/// `BurstSolver.Sighting`. The app passes each sighting to `BurstSolver.solve`.
///
/// The timeline's stored attitude is the resolved device->ENU rotation; converting Core
/// Motion attitude into device->ENU is the (device-verified) capture layer's job.
public struct BurstPipeline: Sendable {
    public var flashConfig: FlashDetectorConfig
    public var audioConfig: AudioTransientDetectorConfig
    public var echoConfig: EchoDetectorConfig
    public var pairingConfig: PairingConfig

    public init(
        flashConfig: FlashDetectorConfig = FlashDetectorConfig(),
        audioConfig: AudioTransientDetectorConfig = AudioTransientDetectorConfig(),
        echoConfig: EchoDetectorConfig = EchoDetectorConfig(),
        pairingConfig: PairingConfig = PairingConfig()
    ) {
        self.flashConfig = flashConfig
        self.audioConfig = audioConfig
        self.echoConfig = echoConfig
        self.pairingConfig = pairingConfig
    }

    public func process(
        frames: [FrameLuminanceSample],
        audio: [AudioFeatureFrame],
        timeline: SynchronizedTimeline,
        intrinsics: CameraIntrinsics,
        cameraToDevice: Quaternion = .identity
    ) -> [DetectedSighting] {
        let flashDetector = FlashDetector(config: flashConfig)
        let audioDetector = AudioTransientDetector(config: audioConfig)
        let flashes = frames.compactMap { flashDetector.process($0) }
        let transients = audio.compactMap { audioDetector.process($0) }
        return sightings(
            flashes: flashes, transients: transients,
            timeline: timeline, intrinsics: intrinsics, cameraToDevice: cameraToDevice
        )
    }

    /// The pairing + sighting-building tail of the pipeline, taking already-detected flash
    /// and audio candidates. The live measurement screen runs the streaming detectors as
    /// frames arrive and calls this at the end of a session, so real-time detection and the
    /// final analysis share exactly this (tested) logic.
    public func sightings(
        flashes: [FlashCandidate],
        transients: [AudioTransientCandidate],
        timeline: SynchronizedTimeline,
        intrinsics: CameraIntrinsics,
        cameraToDevice: Quaternion = .identity,
        chosenBangs: [Double: Double] = [:]
    ) -> [DetectedSighting] {
        let annotated = EchoDetector(config: echoConfig).annotate(transients)
        let bursts = EventPairingEngine().pair(flashes: flashes, audio: annotated, config: pairingConfig, chosenBangs: chosenBangs)

        var sightings: [DetectedSighting] = []
        for burst in bursts {
            let pairing = burst.best
            guard let deviceToENU = timeline.interpolatedAttitude(at: pairing.flash.onsetTime),
                  let observer = timeline.observerFix(at: pairing.flash.onsetTime)?.value else {
                continue
            }
            let imagePoint = ImagePoint(
                u: pairing.flash.centroid.x * intrinsics.width,
                v: pairing.flash.centroid.y * intrinsics.height
            )
            let sighting = BurstSolver.Sighting(
                observer: observer.coordinate,
                imagePoint: imagePoint,
                intrinsics: intrinsics,
                cameraToDevice: cameraToDevice,
                deviceToENU: deviceToENU,
                deltaT: pairing.deltaT
            )
            sightings.append(DetectedSighting(
                sighting: sighting,
                pairingConfidence: pairing.pairingConfidence,
                flashConfidence: pairing.flash.visualConfidence,
                audioConfidence: pairing.audio.transientConfidence,
                echoProbability: pairing.audio.echoProbability,
                flashSeconds: pairing.flash.onsetTime.seconds,
                bloomAngle: pairing.flash.bloomAngle,
                location: observer,
                headingAccuracyDegrees: timeline.nearestHeading(at: pairing.flash.onsetTime)?.sample.accuracyDegrees,
                flashIsManual: pairing.flash.isManual,
                bangIsManual: pairing.audio.isManual,
                alternatives: burst.alternatives
            ))
        }
        return sightings
    }
}
