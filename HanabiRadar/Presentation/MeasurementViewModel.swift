import Foundation
import AVFoundation
import SwiftData
import HanabiCore
import HanabiCapture

/// Drives the measurement screen. Camera + audio are captured by one AVCaptureSession
/// (the unified controller, async start/stop); motion + location run through the
/// coordinator. Everything is released on `stop`.
@MainActor
final class MeasurementViewModel: ObservableObject {
    @Published private(set) var stage: CaptureStage = .preparing
    @Published private(set) var videoFrames = 0
    @Published private(set) var audioSamples = 0
    /// Peak luminance (0...1) of the most recent video frame, extracted live. A visible
    /// signal that real luminance features are flowing (the flash detector reads the same).
    @Published private(set) var latestPeakLuminance = 0.0
    /// Short-time energy of the most recent audio window, extracted live — a visible signal
    /// that real audio features are flowing (the bang detector reads the same).
    @Published private(set) var latestAudioEnergy = 0.0
    /// Matched flash/bang pairs so far, and the flash still waiting for its bang.
    @Published private(set) var live = LiveMeasurements()
    /// Wall-clock time of the pending flash, for the on-screen count-up.
    @Published private(set) var pendingFlashDate: Date?
    /// Where in the camera picture that flash was.
    private(set) var pendingFlashPoint = NormalizedPoint(x: 0.5, y: 0.5)
    /// True after a flash whose bang never came, until the next flash: worth explaining.
    @Published private(set) var missedBang = false
    @Published private(set) var attitudeCount = 0
    @Published private(set) var locationCount = 0
    /// Where the camera points right now. Not published here: it changes constantly.
    let aimModel = AimModel()
    /// The best measurement mode the current permissions allow (§21); drives the banner.
    @Published private(set) var capability: MeasurementCapability = .full
    /// The live capture session for on-screen preview, or `nil` on the Simulator / mock
    /// backend (no camera), where the view draws a placeholder instead.
    @Published private(set) var previewSession: AVCaptureSession?

    /// Flashes detected so far this session, and a token that ticks on each new one so the
    /// view can pulse a live indicator.
    @Published private(set) var flashCount = 0
    @Published private(set) var flashEventID = 0
    /// Bangs (audio transients) detected so far, with the same live-pulse token.
    @Published private(set) var bangCount = 0
    @Published private(set) var bangEventID = 0

    /// The analysis result for the result sheet, `nil` when not showing one.
    @Published private(set) var analysis: SessionAnalyzer.Result?
    /// The inputs of the last analysis as a replayable recording (exported from the result screen).
    @Published private(set) var recording: RecordingFile?
    /// True while the Monte Carlo analysis runs.
    @Published private(set) var analyzing = false
    /// Why the analysis gave no result; settable so the alert can clear it.
    @Published var analysisIssue: AnalysisIssue?

    /// True while something else, e.g. a phone call, holds the camera or the microphone.
    @Published private(set) var isInterrupted = false
    /// The sound comes from earphones or another device, which delay it by an unknown time.
    @Published private(set) var usesExternalMicrophone = false
    /// The compass is disturbed or needs calibrating.
    @Published private(set) var compassIsPoor = false

    enum AnalysisIssue {
        /// No usable flash/bang pair.
        case noBurst
        /// There is no fix for where the user stands.
        case noLocation
        /// The phone's orientation is unknown.
        case noAttitude
    }
    /// True once any result has been shown (a session worth an ad break has ended).
    private(set) var hasShownResult = false
    /// True once the current result has been saved to history (disables the save button).
    @Published private(set) var saved = false
    /// Drives a "couldn't save" alert; settable so the alert can dismiss it.
    @Published var saveError = false
    /// Location is not allowed, so the user has to say where they stand. Kept apart from `capability`,
    /// which names only the gravest denial.
    @Published private(set) var needsManualLocation = false
    /// True once a manual observer location has been set (location-denied mode, §21).
    @Published private(set) var manualLocationSet = false

    private var controller: UnifiedCaptureController?
    private var coordinator: CaptureCoordinator?
    // Streaming detectors + the candidates/intrinsics accumulated for end-of-session
    // pairing and estimation (wired in the next increment). Recreated each `start`.
    private var flashDetector = FlashDetector()
    private var audioDetector = AudioTransientDetector()
    private var flashes: [FlashCandidate] = []
    private var transients: [AudioTransientCandidate] = []
    private var latestIntrinsics: CameraIntrinsics?
    private var latestCaptureTime: CaptureTimestamp?
    private(set) var manualObserver: GeodeticCoordinate?
    /// False when the user didn't say how high the place chosen by hand is.
    private(set) var manualAltitudeIsKnown = false
    /// What is measured is written to disk as it comes in, but not more often than this.
    private static let draftIntervalSeconds = 30.0
    private var draftIsDue = false
    private var lastDraftAt: Double?
    /// Live values accumulate here and are published a few times a second; publishing every
    /// video frame and audio window would re-render the whole screen dozens of times a second.
    private var telemetry = Telemetry()
    private var lastTelemetryAt: Double?
    private var lastAimAt: Double?
    /// A firework grew since the live figures were last worked out.
    private var sizeChanged = false

    private struct Telemetry {
        var videoFrames = 0
        var audioSamples = 0
        var peakLuminance = 0.0
        var audioEnergy = 0.0
    }
    private var sessionStartedAt = Date()
    /// Made before the show; tells where to look until the first firework goes off.
    private var plan: ViewingPlan?
    /// Flashes (by onset) the user took out of the session.
    private var excludedFlashes: Set<Double> = []
    /// Bangs (by onset) the user assigned to flashes (by onset).
    private var chosenBangs: [Double: Double] = [:]
    /// Pictures of the fireworks, by the onset of their flash.
    private var pictures: [Double: FireworkPicture] = [:]
    /// Where in the sky each flash (by onset) was seen.
    private var flashDirections: [Double: Vector3] = [:]
    /// A scripted show instead of the camera, to try the app without fireworks. Uses no sensors,
    /// permissions or network, and nothing from it can be saved.
    let practice: Bool
    /// The history record of the current result once saved, so it can be given a name.
    private(set) var savedRecord: MeasurementSessionRecord?
    private let logger: StructuredLogging = AppLogger()
    private let permissions: PermissionsReading
    private let purchaseService: PurchaseService

    init(
        practice: Bool = false,
        permissions: PermissionsReading? = nil,
        purchaseService: PurchaseService = PurchaseServices.shared
    ) {
        self.practice = practice
        self.permissions = permissions ?? CaptureFactory.makePermissionsService(practice: practice)
        self.purchaseService = purchaseService
    }

    private var usesMockSensors: Bool { practice || AppLaunch.useMockSensors }

    /// What the user should do now; drives the guidance panel.
    var phase: MeasurementPhase {
        .resolve(
            stage: stage, capability: capability,
            measuredCount: live.measured.count, awaitingSound: live.pendingFlashSeconds != nil,
            analyzing: analyzing
        )
    }

    /// True when leaving now would lose measured bursts.
    var hasUnsavedMeasurements: Bool { !practice && !live.measured.isEmpty && !saved }

    /// Reads current sensor authorization and updates `capability`. Called when the app returns
    /// to the foreground, so a change made in Settings is reflected. A changed permission needs
    /// a restart: the sensors were started for the old one.
    func assessPermissions() async {
        // While starting up, answering each prompt also reactivates the app; `bringUp` reads the
        // final answers itself.
        guard stage != .preparing, !analyzing, analysis == nil else { return }
        let current = await permissions.current()
        guard current.capability != capability || needsManualLocation == current.location.isUsable,
              stage != .preparing else { return }
        apply(current)
        retry()
    }

    private func apply(_ current: SensorPermissions) {
        capability = current.capability
        needsManualLocation = !current.location.isUsable
    }

    /// Asks for any undecided permission, then starts the sensors. Permissions come first:
    /// location must be decided before Core Motion can deliver a true-north attitude.
    func start() {
        guard controller == nil else { return }
        resetDetection()
        sessionStartedAt = Date()
        plan = practice ? nil : ViewingPlanStore.load()
        stage = .preparing
        let coordinator = CaptureFactory.makeMotionLocationCoordinator(logger: logger, practice: practice)
        self.coordinator = coordinator
        let backend = CaptureFactory.makeUnifiedBackend(practice: practice)
        let controller = UnifiedCaptureController(backend: backend)
        self.controller = controller
        Task { @MainActor [weak self] in
            await self?.bringUp(controller: controller, backend: backend, coordinator: coordinator)
        }
    }

    private func bringUp(
        controller: UnifiedCaptureController, backend: UnifiedCaptureBackend, coordinator: CaptureCoordinator
    ) async {
        await permissions.requestIfNeeded()
        apply(await permissions.current())
        // The screen may have been left while a prompt was up.
        guard self.controller === controller else { return }

        coordinator.start()
        if usesMockSensors {
            seedMockMotionLocation(coordinator)
        }
        // A manual observer set in a previous appearance survives coordinator recreation.
        ingestManualLocation()
        refreshMotionLocation()

        guard capability != .unavailable else {
            stage = .failed
            return
        }
        previewSession = (backend as? CameraPreviewSource)?.previewSession
        do {
            try await controller.start { [weak self] event in
                Task { @MainActor in self?.handle(event) }
            }
            if self.controller === controller {
                stage = .running
            } else {
                await controller.stop()
            }
        } catch {
            if self.controller === controller { stage = .failed }
        }
    }

    func stop() {
        coordinator?.stop()
        coordinator = nil
        let controller = self.controller
        self.controller = nil
        previewSession = nil
        isInterrupted = false
        stage = .preparing
        Task { await controller?.stop() }
        refreshMotionLocation()
    }

    /// Tears the sensors down and starts again after a failure.
    func retry() {
        stop()
        start()
    }

    /// Forgets what was detected so far and keeps measuring.
    func restartDetection() {
        resetDetection()
        sessionStartedAt = Date()
    }

    private func handle(_ event: UnifiedEvent) {
        switch event {
        case .sample(let sample): handle(sample)
        case .routeChange(let change, _): usesExternalMicrophone = change.route.warrantsWarning
        case .interruption(let began): interruption(began: began)
        case .picture(let onset, let jpeg): keep(jpeg, of: onset)
        }
    }

    private func keep(_ jpeg: Data, of onset: CaptureTimestamp) {
        guard let flash = flashes.last(where: { abs($0.onsetTime.seconds - onset.seconds) < 0.001 }) else { return }
        let key = flash.onsetTime.seconds
        guard !excludedFlashes.contains(key) else { return }
        let attitude = coordinator?.timeline.interpolatedAttitude(at: onset)
        pictures[key] = FireworkPicture(
            jpeg: jpeg, orientation: attitude.map(DeviceFrames.pictureOrientation) ?? .right
        )
        guard pictures.count > PictureAlbum.limit else { return }
        let sizes = Dictionary(
            flashes.map { ($0.onsetTime.seconds, $0.bloomAngle ?? 0) }, uniquingKeysWith: { first, _ in first }
        )
        let unwanted = PictureAlbum.leastWanted(
            of: Array(pictures.keys), measured: Set(live.measured.map(\.flashSeconds)), sizes: sizes, now: key
        )
        if let unwanted { pictures[unwanted] = nil }
    }

    /// Nothing is seen or heard meanwhile, so flashes still waiting for their bang won't get it, and
    /// must not claim a later one.
    private func interruption(began: Bool) {
        isInterrupted = began
        guard began else { return }
        flashDetector = FlashDetector()
        audioDetector = AudioTransientDetector()
        let lastMatched = live.measured.last?.flashSeconds ?? -Double.infinity
        flashes.removeAll { $0.onsetTime.seconds > lastMatched && !excludedFlashes.contains($0.onsetTime.seconds) }
        flashCount = flashes.count
        refreshLive()
    }

    private func handle(_ sample: UnifiedSample) {
        latestCaptureTime = sample.time
        switch sample.payload {
        case .video(let luminance, let metadata):
            telemetry.videoFrames += 1
            telemetry.peakLuminance = luminance.peakLuminance
            latestIntrinsics = metadata.intrinsics
            if let bloom = luminance.bloom { follow(bloom, at: sample.time) }
            if let flash = flashDetector.process(luminance), !isTurning(at: flash.onsetTime) {
                HandMark.add(flash, to: &flashes)
                missedBang = false
                rememberDirection(of: flash)
                flashCount = flashes.count
                flashEventID += 1
                refreshLive()
            }
        case .audio(let features):
            telemetry.audioSamples += 1
            telemetry.audioEnergy = features.energy
            if let transient = audioDetector.process(features) {
                HandMark.add(transient, to: &transients)
                bangCount = transients.count
                bangEventID += 1
                refreshLive()
            }
        }
        publishTelemetryIfDue(at: sample.time.seconds)
        refreshAimIfDue(at: sample.time.seconds)
    }

    /// Re-pairs what was detected and restarts the count-up when a different flash is pending.
    private func refreshLive() {
        guard let now = latestCaptureTime?.seconds else { return }
        let updated = LiveMeasurements.resolve(
            flashes: flashes, transients: transients, nowSeconds: now, excludedFlashes: excludedFlashes,
            chosenBangs: chosenBangs
        )
        if updated.pendingFlashSeconds != live.pendingFlashSeconds {
            // The detector reports a flash a moment after its onset; count from the onset.
            pendingFlashDate = updated.pendingFlashSeconds.map { Date().addingTimeInterval($0 - now) }
            if let flash = flashes.first(where: { $0.onsetTime.seconds == updated.pendingFlashSeconds }) {
                pendingFlashPoint = flash.centroid
            }
        }
        if updated != live {
            if updated.measured != live.measured { draftIsDue = true }
            live = updated
            saveDraftIfDue()
        }
        aimModel.show(
            markers: live.measured.compactMap { burst in
                flashDirections[burst.flashSeconds].map {
                    SkyMarker(id: burst.id, direction: $0, distanceMeters: burst.distanceMeters)
                }
            },
            pending: live.pendingFlashSeconds.flatMap { flashDirections[$0] }
        )
    }

    private func saveDraftIfDue() {
        guard let now = latestCaptureTime?.seconds else { return }
        if let last = lastDraftAt, abs(now - last) < Self.draftIntervalSeconds { return }
        saveDraft()
    }

    /// Keeps the measurement on disk in case the app gets closed before it is saved. Also called
    /// when the app leaves the screen, the likeliest moment for that.
    func saveDraft() {
        guard draftIsDue, !practice, !saved, let coordinator, let intrinsics = usableIntrinsics,
              coordinator.timeline.location.count > 0, coordinator.timeline.attitude.count > 0 else { return }
        draftIsDue = false
        lastDraftAt = latestCaptureTime?.seconds
        guard !live.measured.isEmpty else {
            MeasurementDraftStore.shared.clear()
            return
        }
        let flashes = flashes, transients = transients, timeline = coordinator.timeline
        let startedAt = sessionStartedAt, excluded = Array(excludedFlashes), minimumHeading = minimumHeadingDegrees
        let chosenBangs = chosenBangs
        MeasurementDraftStore.shared.save {
            MeasurementDraft(
                startedAt: startedAt, savedAt: Date(), excludedFlashes: excluded,
                chosenBangs: chosenBangs.isEmpty ? nil : chosenBangs,
                recording: .capture(
                    flashes: flashes, transients: transients, timeline: timeline, intrinsics: intrinsics,
                    cameraToDevice: DeviceFrames.backCameraToDevice, temperatureCelsius: 20,
                    minimumHeadingDegrees: minimumHeading, compact: true
                )
            )
        }
    }

    /// The user is done with this measurement: it is saved, or they don't want it.
    func discardDraft() {
        draftIsDue = false
        lastDraftAt = nil
        if !practice { MeasurementDraftStore.shared.clear() }
    }

    /// Without location only magnetic north is available, off by the local declination.
    private var minimumHeadingDegrees: Double { needsManualLocation ? 15 : CompassAccuracy.bestSigma }

    /// Lights sweep through the picture while the phone is swung around; none of them is a flash.
    private func isTurning(at time: CaptureTimestamp) -> Bool {
        let before = CaptureTimestamp(seconds: time.seconds - 0.2)
        return (coordinator?.timeline.turnDegrees(from: before, to: time) ?? 0) > Self.maxTurnDegrees
    }

    /// How far the phone may turn within 0.2 s of a flash, or while a firework opens.
    private static let maxTurnDegrees = 3.0

    /// Keeps the size of a firework while it opens. It counts only if the phone was held still.
    private func follow(_ bloom: Bloom, at time: CaptureTimestamp) {
        guard let index = flashes.lastIndex(where: { abs($0.onsetTime.seconds - bloom.onset.seconds) < 0.001 }),
              let intrinsics = usableIntrinsics,
              (coordinator?.timeline.turnDegrees(from: bloom.onset, to: time) ?? 0) <= Self.maxTurnDegrees
        else { return }
        let angle = bloom.angle(at: flashes[index].centroid, intrinsics: intrinsics)
        guard angle != flashes[index].bloomAngle else { return }
        flashes[index].bloomAngle = angle
        sizeChanged = true
    }

    private func rememberDirection(of flash: FlashCandidate) {
        guard let intrinsics = usableIntrinsics,
              let attitude = coordinator?.timeline.interpolatedAttitude(at: flash.onsetTime) else { return }
        flashDirections[flash.onsetTime.seconds] = SkyProjection.direction(
            of: flash.centroid, intrinsics: intrinsics, deviceToENU: attitude
        )
    }

    private var usableIntrinsics: CameraIntrinsics? {
        latestIntrinsics.flatMap { $0.fx > 0 && $0.fy > 0 ? $0 : nil }
    }

    /// The user saw a firework the camera didn't notice.
    func markFlash() {
        guard stage == .running, let now = latestCaptureTime,
              let flash = HandMark.addFlash(tappedAt: now, to: &flashes) else { return }
        missedBang = false
        rememberDirection(of: flash)
        flashCount = flashes.count
        flashEventID += 1
        refreshLive()
    }

    /// The user heard the bang of the firework being timed. Too soon after its flash it can't be.
    func markBang() {
        guard stage == .running, let now = latestCaptureTime, let pending = live.pendingFlashSeconds,
              now.seconds - HandMark.bangReaction - pending >= Self.shortestDelaySeconds,
              HandMark.addBang(tappedAt: now, to: &transients) != nil else { return }
        bangCount = transients.count
        bangEventID += 1
        refreshLive()
    }

    private static let shortestDelaySeconds = PairingConfig().minDeltaT

    /// The light being timed wasn't a firework. Forgotten altogether, so it can't claim the bang
    /// of a real one.
    func skipPendingFlash() {
        guard let pending = live.pendingFlashSeconds else { return }
        flashes.removeAll { $0.onsetTime.seconds == pending }
        pictures[pending] = nil
        flashCount = flashes.count
        refreshLive()
    }

    /// Takes a measured burst out, e.g. when a car horn passed for its bang.
    func exclude(_ burst: LiveMeasurement) {
        excludedFlashes.insert(burst.flashSeconds)
        pictures[burst.flashSeconds] = nil
        refreshLive()
    }

    private func publishTelemetryIfDue(at seconds: Double) {
        if let last = lastTelemetryAt, abs(seconds - last) < 0.25 { return }
        lastTelemetryAt = seconds
        videoFrames = telemetry.videoFrames
        audioSamples = telemetry.audioSamples
        latestPeakLuminance = telemetry.peakLuminance
        latestAudioEnergy = telemetry.audioEnergy
        if sizeChanged {
            sizeChanged = false
            refreshLive()
        }
        if let pending = live.pendingFlashSeconds, seconds - pending > live.waitSeconds {
            refreshLive()      // that bang is not coming any more
            missedBang = true
        }
        if draftIsDue { saveDraftIfDue() }
        refreshMotionLocation()
    }

    /// Pairs the accumulated candidates into sightings and estimates the most confident
    /// burst (§ detection → estimation → result). Presents the result sheet, or raises the
    /// "couldn't detect a burst" alert when nothing pairs.
    func analyze() async {
        guard let coordinator, let intrinsics = usableIntrinsics else {
            analysisIssue = .noBurst
            return
        }
        guard coordinator.timeline.location.count > 0 else {
            analysisIssue = .noLocation
            return
        }
        guard coordinator.timeline.attitude.count > 0 else {
            analysisIssue = .noAttitude
            return
        }
        analyzing = true
        saved = false
        // Size the position error bars from the session's ACTUAL GPS fixes (median of the
        // recorded accuracies); fall back to typical hand-held values when no fix was logged
        // (e.g. the location permission was denied and no manual point was set).
        let accuracy = coordinator.timeline.locationAccuracySummary()
        let conditions = SessionAnalyzer.Conditions(
            weather: WeatherConditions(temperatureCelsius: 20),
            horizontalAccuracy: accuracy?.horizontal ?? 10,
            verticalAccuracy: accuracy?.vertical ?? 15,
            headingAccuracyDegrees: 6,
            frameRate: 30,
            minimumHeadingDegrees: minimumHeadingDegrees
        )
        let result = await SessionAnalyzer().analyze(
            flashes: flashes, transients: transients,
            timeline: coordinator.timeline, intrinsics: intrinsics, conditions: conditions,
            cameraToDevice: DeviceFrames.backCameraToDevice,
            elevationProvider: practice ? nil : ElevationProviderFactory.makeDefault(),
            weatherProvider: usesMockSensors ? nil : WeatherKitProvider(),
            excludedFlashes: excludedFlashes, chosenBangs: chosenBangs
        )
        analyzing = false
        if var result {
            for index in result.bursts.indices {
                result.bursts[index].picture = pictures[result.bursts[index].flashSeconds]
            }
            recording = RecordingFile(
                RecordedMeasurement.capture(
                    flashes: flashes, transients: transients, timeline: coordinator.timeline,
                    intrinsics: intrinsics, cameraToDevice: DeviceFrames.backCameraToDevice,
                    temperatureCelsius: conditions.weather.temperatureCelsius,
                    minimumHeadingDegrees: conditions.minimumHeadingDegrees,
                    note: "Live session \(ISO8601DateFormatter().string(from: sessionStartedAt))"
                ),
                fileName: "hanabi-radar-recording-\(Int(sessionStartedAt.timeIntervalSince1970)).json"
            )
            analysis = result
            hasShownResult = !practice
        } else {
            analysisIssue = .noBurst
        }
    }

    /// Takes a wrongly detected burst out of the result and out of the running measurement.
    func exclude(burstID: Int) {
        guard !saved, let result = analysis, result.bursts.count > 1,
              let burst = result.bursts.first(where: { $0.id == burstID }) else { return }
        excludedFlashes.insert(burst.flashSeconds)
        pictures[burst.flashSeconds] = nil
        analysis = result.removing(burstID: burstID)
        refreshLive()
    }

    /// Another sound was the bang of this burst. Works everything out again: the usual delay, and
    /// with it other pairs, may change.
    func chooseBang(_ choice: SessionAnalyzer.BangChoice, burstID: Int) async {
        guard !saved, !analyzing, let burst = analysis?.bursts.first(where: { $0.id == burstID }) else { return }
        chosenBangs = chosenBangs.assigning(bang: choice.bangSeconds, to: burst.flashSeconds)
        refreshLive()
        draftIsDue = true
        saveDraftIfDue()
        await analyze()
    }

    /// Closes the result and goes on measuring. What was measured stays, so nothing is lost by
    /// looking at a result early; after saving, a new session begins instead of saving it twice.
    func dismissResult() {
        analysis = nil
        if saved { restartDetection() }
    }

    /// Sets the observer location by hand (location-denied mode, §21) and feeds it into the
    /// capture timeline as the observer fix, so the estimator can still produce absolute
    /// positions. A manual-grade accuracy keeps the error bars honest.
    func setManualLocation(_ coordinate: GeodeticCoordinate, altitudeIsKnown: Bool) {
        manualObserver = coordinate
        manualAltitudeIsKnown = altitudeIsKnown
        manualLocationSet = true
        ingestManualLocation()
    }

    private func ingestManualLocation() {
        guard let manualObserver, let coordinator else { return }
        coordinator.ingest(location: Timed(
            time: latestCaptureTime ?? CaptureTimestamp(seconds: 0),
            value: LocationSample(
                coordinate: manualObserver, horizontalAccuracy: 50, verticalAccuracy: manualAltitudeIsKnown ? 50 : -1
            )
        ))
        refreshMotionLocation()
    }

    /// Persists the current result's session summary to history (§16.4). Retention follows
    /// the tier: premium is unlimited, free keeps the most recent few (§18). Idempotent per
    /// result (the button disables once saved).
    func save(context: ModelContext) async {
        guard let result = analysis, !saved, !practice else { return }
        do {
            savedRecord = try await SessionSaving.save(
                result, startedAt: sessionStartedAt, endedAt: Date(), context: context, purchaseService: purchaseService
            )
            saved = true
            discardDraft()
        } catch {
            saveError = true
        }
    }

    /// Fresh detectors and empty accumulators for a new measurement session.
    private func resetDetection() {
        flashDetector = FlashDetector()
        audioDetector = AudioTransientDetector()
        flashes.removeAll()
        transients.removeAll()
        excludedFlashes.removeAll()
        chosenBangs.removeAll()
        pictures.removeAll()
        flashDirections.removeAll()
        aimModel.show(markers: [], pending: nil)
        missedBang = false
        savedRecord = nil
        latestIntrinsics = nil
        flashCount = 0
        bangCount = 0
        live = LiveMeasurements()
        pendingFlashDate = nil
        telemetry = Telemetry()
        lastTelemetryAt = nil
        lastAimAt = nil
        sizeChanged = false
        saved = false
        discardDraft()
    }

    private func seedMockMotionLocation(_ coordinator: CaptureCoordinator) {
        coordinator.ingest(attitude: Timed(
            time: CaptureTimestamp(seconds: 0), value: DemoCaptureBackend.deviceToENU
        ))
        coordinator.ingest(location: Timed(
            time: CaptureTimestamp(seconds: 0),
            value: LocationSample(
                coordinate: GeodeticCoordinate(latitude: 35.681, longitude: 139.767, altitude: 30),
                horizontalAccuracy: 8,
                verticalAccuracy: 12
            )
        ))
    }

    private func refreshMotionLocation() {
        let attitudes = coordinator?.timeline.attitude.count ?? 0
        let locations = coordinator?.timeline.location.count ?? 0
        if attitudeCount != attitudes { attitudeCount = attitudes }
        if locationCount != locations { locationCount = locations }
        let observer = coordinator?.timeline.location.newest?.value.coordinate
        aimModel.show(planned: observer.flatMap { plan?.direction(from: $0) })
        let compass = coordinator?.timeline.heading.newest?.value.accuracyDegrees
        let isPoor = compass.map(CompassAccuracy.isPoor) ?? false
        if compassIsPoor != isPoor { compassIsPoor = isPoor }
        refreshAim()
    }

    /// As often as the picture changes, so the sky markers stay on it, unlike the other readings.
    private func refreshAimIfDue(at seconds: Double) {
        if let last = lastAimAt, abs(seconds - last) < 0.03 { return }
        lastAimAt = seconds
        refreshAim()
    }

    private func refreshAim() {
        let attitude = coordinator?.timeline.attitude.newest?.value
        aimModel.update(
            attitude.map { attitude in
                let angles = DeviceFrames.aim(deviceToENU: attitude)
                return AimModel.Aim(azimuthDegrees: angles.azimuthDegrees, elevationDegrees: angles.elevationDegrees)
            },
            pose: attitude.flatMap { attitude in
                usableIntrinsics.map { AimModel.Pose(deviceToENU: attitude, intrinsics: $0) }
            }
        )
    }
}
