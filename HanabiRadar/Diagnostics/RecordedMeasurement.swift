import Foundation
import HanabiCore
import HanabiCapture
import CoreTransferable
import UniformTypeIdentifiers

/// A self-contained, serializable recording of what the estimator needs to reproduce a
/// measurement: the detected flash/bang candidates, the camera intrinsics, and the attitude
/// and location samples (§23 regression replay). All fields are plain numbers so the file
/// format is stable and human-inspectable; times are on the capture (uptime) axis in seconds.
struct RecordedMeasurement: Codable, Equatable {
    static let currentVersion = 1

    struct Attitude: Codable, Equatable { var t, w, x, y, z: Double }
    struct Rotation: Codable, Equatable { var w, x, y, z: Double }
    struct Location: Codable, Equatable { var t, latitude, longitude, altitude, horizontalAccuracy, verticalAccuracy: Double }
    struct Flash: Codable, Equatable {
        var onset, peak, centroidX, centroidY, peakLuminance, brightArea, visualConfidence: Double
        var atFrameEdge: Bool
        /// Missing in older files.
        var bloomAngle: Double?
        /// Only there when the user marked it by hand.
        var isManual: Bool?
    }
    struct Transient: Codable, Equatable {
        var onset, peak, peakEnergy, transientConfidence, echoProbability: Double
        var clippingDetected: Bool
        var isManual: Bool?
    }
    /// How far off (degrees) the compass said it might be at a flash.
    struct Heading: Codable, Equatable { var t, accuracy: Double }
    struct Intrinsics: Codable, Equatable { var fx, fy, cx, cy, width, height: Double }

    var version = RecordedMeasurement.currentVersion
    var note: String?
    var temperatureCelsius = 20.0
    var intrinsics: Intrinsics
    /// Camera -> device rotation; absent means the attitudes already describe the camera.
    var cameraToDevice: Rotation?
    var attitudes: [Attitude]
    var locations: [Location]
    var flashes: [Flash]
    var transients: [Transient]
    /// Missing in older files, like the next one.
    var headings: [Heading]?
    /// The least error (degrees, one sigma) to assume for the direction, when it is more than usual.
    var minimumHeadingDegrees: Double?

    enum LoadError: Error, Equatable {
        case unsupportedVersion(Int)
        case empty
    }

    // MARK: Decode

    static func decode(_ data: Data) throws -> RecordedMeasurement {
        let measurement = try JSONDecoder().decode(RecordedMeasurement.self, from: data)
        guard measurement.version == currentVersion else { throw LoadError.unsupportedVersion(measurement.version) }
        guard measurement.flashes.isEmpty == false, measurement.transients.isEmpty == false,
              measurement.locations.isEmpty == false, measurement.attitudes.isEmpty == false else {
            throw LoadError.empty
        }
        return measurement
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    // MARK: Convert to engine types

    func timeline() -> SynchronizedTimeline {
        var timeline = SynchronizedTimeline(capacity: Swift.max(200, attitudes.count + locations.count + (headings?.count ?? 0) + 16))
        for a in attitudes {
            timeline.recordAttitude(Quaternion(w: a.w, x: a.x, y: a.y, z: a.z), at: CaptureTimestamp(seconds: a.t))
        }
        for l in locations {
            timeline.recordLocation(
                LocationSample(
                    coordinate: GeodeticCoordinate(latitude: l.latitude, longitude: l.longitude, altitude: l.altitude),
                    horizontalAccuracy: l.horizontalAccuracy, verticalAccuracy: l.verticalAccuracy
                ),
                at: CaptureTimestamp(seconds: l.t)
            )
        }
        for h in headings ?? [] {
            timeline.recordHeading(
                HeadingSample(trueHeadingDegrees: 0, accuracyDegrees: h.accuracy), at: CaptureTimestamp(seconds: h.t)
            )
        }
        return timeline
    }

    func flashCandidates() -> [FlashCandidate] {
        flashes.map {
            FlashCandidate(
                onsetTime: CaptureTimestamp(seconds: $0.onset), peakTime: CaptureTimestamp(seconds: $0.peak),
                centroid: NormalizedPoint(x: $0.centroidX, y: $0.centroidY),
                peakLuminance: $0.peakLuminance, brightArea: $0.brightArea,
                visualConfidence: $0.visualConfidence, atFrameEdge: $0.atFrameEdge,
                bloomAngle: $0.bloomAngle, isManual: $0.isManual ?? false
            )
        }
    }

    func transientCandidates() -> [AudioTransientCandidate] {
        transients.map {
            AudioTransientCandidate(
                onsetTime: CaptureTimestamp(seconds: $0.onset), peakTime: CaptureTimestamp(seconds: $0.peak),
                peakEnergy: $0.peakEnergy, transientConfidence: $0.transientConfidence,
                echoProbability: $0.echoProbability, clippingDetected: $0.clippingDetected,
                isManual: $0.isManual ?? false
            )
        }
    }

    func cameraIntrinsics() -> CameraIntrinsics {
        CameraIntrinsics(
            fx: intrinsics.fx, fy: intrinsics.fy, cx: intrinsics.cx, cy: intrinsics.cy,
            width: intrinsics.width, height: intrinsics.height
        )
    }

    /// Re-runs the production analysis (pairing → estimate → Monte Carlo) on the recording,
    /// without network providers unless given, so the replay is deterministic.
    func replay(
        elevationProvider: ElevationProviding? = nil, weatherProvider: WeatherConditionsProviding? = nil,
        excludedFlashes: Set<Double> = [], chosenBangs: [Double: Double] = [:]
    ) async -> SessionAnalyzer.Result? {
        let timeline = self.timeline()
        let accuracy = timeline.locationAccuracySummary()
        let conditions = SessionAnalyzer.Conditions(
            weather: WeatherConditions(temperatureCelsius: temperatureCelsius),
            horizontalAccuracy: accuracy?.horizontal ?? 10,
            verticalAccuracy: accuracy?.vertical ?? 15,
            headingAccuracyDegrees: 6,
            frameRate: 30,
            minimumHeadingDegrees: minimumHeadingDegrees ?? CompassAccuracy.bestSigma
        )
        return await SessionAnalyzer().analyze(
            flashes: flashCandidates(), transients: transientCandidates(),
            timeline: timeline, intrinsics: cameraIntrinsics(), conditions: conditions,
            cameraToDevice: cameraToDevice.map { Quaternion(w: $0.w, x: $0.x, y: $0.y, z: $0.z) } ?? .identity,
            elevationProvider: elevationProvider, weatherProvider: weatherProvider,
            excludedFlashes: excludedFlashes, chosenBangs: chosenBangs
        )
    }

    // MARK: Live recording

    /// Snapshots a live session (the exact inputs `SessionAnalyzer` consumed) so it can be
    /// exported and replayed later for regression. Of the compass only its accuracy is kept: the
    /// estimator derives the direction from the attitude quaternion. `compact` keeps just what the
    /// estimate needs, for the draft that is written again and again while measuring.
    static func capture(
        flashes: [FlashCandidate],
        transients: [AudioTransientCandidate],
        timeline: SynchronizedTimeline,
        intrinsics: CameraIntrinsics,
        cameraToDevice: Quaternion? = nil,
        temperatureCelsius: Double,
        minimumHeadingDegrees: Double? = nil,
        compact: Bool = false,
        note: String? = nil
    ) -> RecordedMeasurement {
        // Only attitudes around a flash matter; a full session holds over 100,000 of them.
        let allAttitudes = timeline.attitude.orderedItems
        // Both are in time order, so one pass is enough.
        let onsets = flashes.map(\.onsetTime.seconds).sorted()
        let reach = compact ? 0.06 : 0.5
        var next = 0
        let nearFlashes = allAttitudes.filter { sample in
            while next < onsets.count, onsets[next] + reach < sample.time.seconds { next += 1 }
            return next < onsets.count && onsets[next] - reach <= sample.time.seconds
        }
        let attitudes = nearFlashes.isEmpty ? allAttitudes : nearFlashes
        var locations = timeline.location.orderedItems
        if compact {
            let used = Set(onsets.compactMap { timeline.observerFix(at: CaptureTimestamp(seconds: $0))?.time.seconds })
            locations.removeAll { !used.contains($0.time.seconds) }
        }
        let headings = onsets.compactMap { onset in
            timeline.nearestHeading(at: CaptureTimestamp(seconds: onset)).map {
                Heading(t: onset, accuracy: $0.sample.accuracyDegrees)
            }
        }
        return RecordedMeasurement(
            note: note,
            temperatureCelsius: temperatureCelsius,
            intrinsics: Intrinsics(
                fx: intrinsics.fx, fy: intrinsics.fy, cx: intrinsics.cx, cy: intrinsics.cy,
                width: intrinsics.width, height: intrinsics.height
            ),
            cameraToDevice: cameraToDevice.map { Rotation(w: $0.w, x: $0.x, y: $0.y, z: $0.z) },
            attitudes: attitudes.map {
                Attitude(t: $0.time.seconds, w: $0.value.w, x: $0.value.x, y: $0.value.y, z: $0.value.z)
            },
            locations: locations.map {
                Location(
                    t: $0.time.seconds, latitude: $0.value.coordinate.latitude,
                    longitude: $0.value.coordinate.longitude, altitude: $0.value.coordinate.altitude,
                    horizontalAccuracy: $0.value.horizontalAccuracy, verticalAccuracy: $0.value.verticalAccuracy
                )
            },
            flashes: flashes.map {
                Flash(
                    onset: $0.onsetTime.seconds, peak: $0.peakTime.seconds,
                    centroidX: $0.centroid.x, centroidY: $0.centroid.y,
                    peakLuminance: $0.peakLuminance, brightArea: $0.brightArea,
                    visualConfidence: $0.visualConfidence, atFrameEdge: $0.atFrameEdge,
                    bloomAngle: $0.bloomAngle, isManual: $0.isManual ? true : nil
                )
            },
            transients: transients.map {
                Transient(
                    onset: $0.onsetTime.seconds, peak: $0.peakTime.seconds, peakEnergy: $0.peakEnergy,
                    transientConfidence: $0.transientConfidence, echoProbability: $0.echoProbability,
                    clippingDetected: $0.clippingDetected, isManual: $0.isManual ? true : nil
                )
            },
            headings: headings.isEmpty ? nil : headings,
            minimumHeadingDegrees: minimumHeadingDegrees
        )
    }

    // MARK: Sample recording

    /// The self-test scenario as a recording, so the file format can be exported, inspected
    /// and re-imported on a device without any real fireworks.
    static func syntheticSample() -> RecordedMeasurement {
        let azimuth = 60.0 * .pi / 180
        let elevation = 42.0 * .pi / 180
        let distance = 1800.0
        let ray = Vector3(cos(elevation) * sin(azimuth), cos(elevation) * cos(azimuth), sin(elevation))
        let q = Quaternion(from: Vector3(0, 0, 1), to: ray)
        let flashOnset = 100.0
        let deltaT = distance / SoundSpeedModel().drySpeed(temperatureCelsius: 20)
        return RecordedMeasurement(
            note: "Synthetic known-truth scenario (distance 1800 m, azimuth 60°, elevation 42°).",
            intrinsics: Intrinsics(fx: 1600, fy: 1600, cx: 960, cy: 540, width: 1920, height: 1080),
            attitudes: [
                Attitude(t: flashOnset - 0.1, w: q.w, x: q.x, y: q.y, z: q.z),
                Attitude(t: flashOnset + 0.1, w: q.w, x: q.x, y: q.y, z: q.z)
            ],
            locations: [
                Location(
                    t: flashOnset, latitude: 35.681, longitude: 139.767, altitude: 30,
                    horizontalAccuracy: 5, verticalAccuracy: 8
                )
            ],
            flashes: [
                Flash(
                    onset: flashOnset, peak: flashOnset + 0.01, centroidX: 0.5, centroidY: 0.5,
                    peakLuminance: 0.9, brightArea: 0.05, visualConfidence: 0.9, atFrameEdge: false
                )
            ],
            transients: [
                Transient(
                    onset: flashOnset + deltaT, peak: flashOnset + deltaT + 0.01, peakEnergy: 0.7,
                    transientConfidence: 0.8, echoProbability: 0, clippingDetected: false
                )
            ]
        )
    }
}

/// A shareable JSON recording file (the synthetic sample, or a live session's recording).
struct RecordingFile: Transferable {
    let fileName: String
    let data: Data

    init?(_ measurement: RecordedMeasurement, fileName: String) {
        guard let encoded = try? measurement.encoded() else { return nil }
        self.fileName = fileName
        self.data = encoded
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { file in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(file.fileName)
            try file.data.write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}
