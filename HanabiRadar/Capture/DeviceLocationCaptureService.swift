import Foundation
import CoreLocation
import HanabiCore
import HanabiCapture

/// Core Location source for observer position and true heading. Timestamps are
/// normalized from wall-clock onto the common uptime axis.
final class DeviceLocationCaptureService: NSObject, LocationCaptureService, CLLocationManagerDelegate {
    weak var sink: CaptureSink?
    private(set) var isRunning = false

    private let manager = CLLocationManager()
    private var normalizer = TimelineNormalizer()
    private var lastHeading: (date: Date, accuracy: Double)?

    /// Reported when the compass is disturbed: the direction could be anything.
    private static let unknownHeadingAccuracy = 180.0
    /// The first fix is often one remembered from somewhere else.
    private static let maxFixAgeSeconds = 60.0

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    func start() throws {
        normalizer = UptimeClock.wallClockNormalizer()
        manager.startUpdatingLocation()
        if CLLocationManager.headingAvailable() {
            manager.startUpdatingHeading()
        }
        isRunning = true
    }

    func stop() {
        manager.stopUpdatingLocation()
        manager.stopUpdatingHeading()
        isRunning = false
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last, location.horizontalAccuracy >= 0,
              abs(location.timestamp.timeIntervalSinceNow) <= Self.maxFixAgeSeconds else { return }
        let coordinate = GeodeticCoordinate(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            altitude: location.altitude
        )
        let sample = LocationSample(
            coordinate: coordinate,
            horizontalAccuracy: location.horizontalAccuracy,
            verticalAccuracy: location.verticalAccuracy
        )
        let time = normalizer.normalize(sourceSeconds: location.timestamp.timeIntervalSinceReferenceDate)
        DispatchQueue.main.async {
            self.sink?.ingest(location: Timed(time: time, value: sample))
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let accuracy = newHeading.headingAccuracy >= 0 ? newHeading.headingAccuracy : Self.unknownHeadingAccuracy
        // Only the accuracy is used, the direction comes from Core Motion. Once a second is plenty,
        // and makes the history last for a whole show.
        if let last = lastHeading, last.accuracy == accuracy,
           newHeading.timestamp.timeIntervalSince(last.date) < 1 { return }
        lastHeading = (newHeading.timestamp, accuracy)
        let sample = HeadingSample(trueHeadingDegrees: newHeading.trueHeading, accuracyDegrees: accuracy)
        let time = normalizer.normalize(sourceSeconds: newHeading.timestamp.timeIntervalSinceReferenceDate)
        DispatchQueue.main.async {
            self.sink?.ingest(heading: Timed(time: time, value: sample))
        }
    }
}
