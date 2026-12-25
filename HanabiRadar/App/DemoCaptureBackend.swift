import UIKit
import HanabiCore
import HanabiCapture

/// Plays a short scripted fireworks show through the real detectors, so the whole measuring
/// flow (live distance, analysis, saving) works without a camera or fireworks. Used by the
/// practice mode and by UI tests (`-uitest -demo-capture`).
final class DemoCaptureBackend: UnifiedCaptureBackend, @unchecked Sendable {
    /// Flash time, delay until its bang (both in seconds), where in the picture it opens, and how
    /// wide (as a fraction of the picture's width).
    static let show: [(flash: Double, delay: Double, at: NormalizedPoint, width: Double)] = AppLaunch.quietSky ? [] : AppLaunch.strayLight ? [
        (3, .infinity, NormalizedPoint(x: 0.5, y: 0.5), 0.21),       // not a firework: no bang ever comes
        (20, 3.35, NormalizedPoint(x: 0.44, y: 0.36), 0.24),
        (25, 3.1, NormalizedPoint(x: 0.47, y: 0.62), 0.13),
    ] : [
        (3, 3.2, NormalizedPoint(x: 0.5, y: 0.5), 0.21),
        (8, 3.35, NormalizedPoint(x: 0.44, y: 0.36), 0.24),
        (13, 3.1, NormalizedPoint(x: 0.47, y: 0.62), 0.13),
    ]

    /// The phone held upright, looking northeast and up at the show.
    static let deviceToENU: Quaternion = {
        let azimuth = 45.0 * Double.pi / 180
        let elevation = 13.0 * Double.pi / 180
        let ray = Vector3(cos(elevation) * sin(azimuth), cos(elevation) * cos(azimuth), sin(elevation))
        let right = Vector3(cos(azimuth), -sin(azimuth), 0)
        let towardUser = ray * -1          // the back camera looks along the device's -z axis
        return Quaternion(rotationMatrix: Matrix3.columns(right, towardUser.cross(right), towardUser))
    }()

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

    /// A drawn firework, lying on its side as the camera of an upright phone delivers it: the sky is
    /// at the left edge.
    private static func picture(at place: NormalizedPoint, width: Double) -> Data {
        let size = CGSize(width: 1280, height: 720)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.8) { renderer in
            let context = renderer.cgContext
            let colors = [
                CGColor(red: 0.01, green: 0.02, blue: 0.08, alpha: 1), CGColor(red: 0.10, green: 0.10, blue: 0.24, alpha: 1),
            ]
            if let sky = CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil) {
                context.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 1280, y: 0), options: [])
            }
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill([CGRect(x: 1210, y: 0, width: 70, height: 720)])      // the ground
            let centerX = place.x * 1280, centerY = place.y * 720
            for ring in 1...9 {
                let radius = width * 640 * Double(ring) / 9
                let glow = Double(ring) / 9
                context.setFillColor(CGColor(red: 1, green: 0.62 + 0.27 * glow, blue: 0.25, alpha: 0.35 + 0.63 * glow))
                for ray in 0..<40 {
                    let angle = Double(ray) / 40 * 2 * Double.pi
                    let dot = 1.5 + 3 * glow
                    let x = centerX + radius * cos(angle), y = centerY + radius * sin(angle)
                    context.fillEllipse(in: CGRect(x: x - dot, y: y - dot, width: dot * 2, height: dot * 2))
                }
            }
        }
    }

    /// One 30 fps video frame and the two audio windows that go with it.
    private static func emit(frame: Int, to onEvent: @Sendable (UnifiedEvent) -> Void) {
        let seconds = Double(frame) / 30
        let lit = show.first { seconds >= $0.flash && seconds < $0.flash + 0.2 }
        let isLit = lit != nil
        let time = CaptureTimestamp(seconds: seconds)
        let bloom = show.first { seconds >= $0.flash && seconds < $0.flash + 1.5 }.map {
            Bloom(onset: CaptureTimestamp(seconds: $0.flash), width: $0.width)
        }
        onEvent(.sample(UnifiedSample(time: time, payload: .video(
            FrameLuminanceSample(
                time: time, meanLuminance: isLit ? 0.08 : 0.05, peakLuminance: isLit ? 0.95 : 0.2,
                brightArea: isLit ? 0.05 : 0, brightCentroid: lit?.at ?? NormalizedPoint(x: 0.5, y: 0.5), bloom: bloom
            ),
            metadata: FrameMetadata(
                intrinsics: CameraIntrinsics(fx: 1600, fy: 1600, cx: 960, cy: 540, width: 1920, height: 1080),
                lensIdentifier: "demo", frameRate: 30
            )
        ))))
        if let open = show.first(where: { Int(($0.flash + 0.6) * 30) == frame }), FireworkPicture.isWanted {
            onEvent(.picture(onset: CaptureTimestamp(seconds: open.flash), jpeg: picture(at: open.at, width: open.width)))
        }
        for window in 0..<2 {
            let audioSeconds = seconds + Double(window) / 60
            let isLoud = !AppLaunch.forceMicrophoneDenied && show.contains {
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
