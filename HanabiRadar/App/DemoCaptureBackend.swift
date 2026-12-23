import Foundation
import HanabiCore
import HanabiCapture

/// Plays a short scripted fireworks show through the real detectors, so the whole measuring
/// flow (live distance, analysis, saving) works without a camera or fireworks. Used by the
/// practice mode and by UI tests (`-uitest -demo-capture`).
final class DemoCaptureBackend: UnifiedCaptureBackend, @unchecked Sendable {
    /// (flash time, delay until its bang), in seconds.
    static let show: [(flash: Double, delay: Double)] = [(3, 3.2), (8, 3.35), (13, 3.1)]
    /// The camera's line of sight during the show.
    static let azimuthDegrees = 45.0
    static let elevationDegrees = 32.0

    private let lock = NSLock()
    private var task: Task<Void, Never>?

    func start(_ onEvent: @escaping @Sendable (UnifiedEvent) -> Void) async throws {
        replaceTask(with: Task.detached {
            var frame = 0
            while !Task.isCancelled {
                Self.emit(frame: frame, to: onEvent)
                frame += 1
                try? await Task.sleep(for: .milliseconds(33))
            }
        })
    }

    func stop() async {
        replaceTask(with: nil)
    }

    func residualResources() async -> Set<CaptureResource> { [] }

    private func replaceTask(with new: Task<Void, Never>?) {
        lock.lock()
        defer { lock.unlock() }
        task?.cancel()
        task = new
    }

    /// One 30 fps video frame and the two audio windows that go with it.
    private static func emit(frame: Int, to onEvent: @Sendable (UnifiedEvent) -> Void) {
        let seconds = Double(frame) / 30
        let isLit = show.contains { seconds >= $0.flash && seconds < $0.flash + 0.2 }
        let time = CaptureTimestamp(seconds: seconds)
        onEvent(.sample(UnifiedSample(time: time, payload: .video(
            FrameLuminanceSample(
                time: time, meanLuminance: isLit ? 0.08 : 0.05, peakLuminance: isLit ? 0.95 : 0.2,
                brightArea: isLit ? 0.05 : 0, brightCentroid: NormalizedPoint(x: 0.5, y: 0.5)
            ),
            metadata: FrameMetadata(
                intrinsics: CameraIntrinsics(fx: 1600, fy: 1600, cx: 960, cy: 540, width: 1920, height: 1080),
                lensIdentifier: "demo", frameRate: 30
            )
        ))))
        for window in 0..<2 {
            let audioSeconds = seconds + Double(window) / 60
            let isLoud = show.contains {
                audioSeconds >= $0.flash + $0.delay && audioSeconds < $0.flash + $0.delay + 0.1
            }
            let audioTime = CaptureTimestamp(seconds: audioSeconds)
            onEvent(.sample(UnifiedSample(time: audioTime, payload: .audio(AudioFeatureFrame(
                time: audioTime, energy: isLoud ? 0.5 : 0.01,
                spectralFlux: isLoud ? 0.6 : 0.01, lowBandEnergy: isLoud ? 0.35 : 0.004
            )))))
        }
    }
}
