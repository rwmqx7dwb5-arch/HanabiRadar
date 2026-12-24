import Foundation
import CoreLocation
import CoreMotion
import HanabiCore
import HanabiCapture

/// Core Motion device-attitude source. Delivers the device -> East-North-Up rotation
/// (converted from Core Motion's true-north / vertical reference frame) timed by the sample's own
/// uptime timestamp. Requires a physical device; on the Simulator it compiles but
/// produces no updates.
final class DeviceMotionCaptureService: MotionCaptureService {
    weak var sink: CaptureSink?
    private(set) var isRunning = false

    private let manager = CMMotionManager()
    private let queue = OperationQueue()

    func start() throws {
        guard manager.isDeviceMotionAvailable else {
            throw CaptureError.unavailable("device motion")
        }
        queue.name = "app.hanabiradar.motion"
        queue.maxConcurrentOperationCount = 1
        // Interpolated in between; see the attitude capacity in `CaptureFactory`.
        manager.deviceMotionUpdateInterval = 1.0 / 50.0
        // True north needs a location fix; without permission it never delivers an attitude, so
        // fall back to magnetic north (the analysis widens the heading error to match).
        let status = CLLocationManager().authorizationStatus
        let hasLocation = status == .authorizedWhenInUse || status == .authorizedAlways
        let frame: CMAttitudeReferenceFrame = hasLocation ? .xTrueNorthZVertical : .xMagneticNorthZVertical
        manager.startDeviceMotionUpdates(using: frame, to: queue) { [weak self] motion, _ in
            guard let self, let motion else { return }
            let q = motion.attitude.quaternion
            let attitude = DeviceFrames.deviceToENU(
                trueNorthAttitude: Quaternion(w: q.w, x: q.x, y: q.y, z: q.z)
            )
            let time = CaptureTimestamp(seconds: motion.timestamp)
            DispatchQueue.main.async {
                self.sink?.ingest(attitude: Timed(time: time, value: attitude))
            }
        }
        isRunning = true
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
        isRunning = false
    }
}
