import Foundation
import HanabiCore

/// The shells a plan can be looked at with. How high they open and how wide are the usual figures
/// for Japanese fireworks; real ones differ.
enum PlannedShell: Int, CaseIterable, Identifiable {
    case small = 3, medium = 5, large = 10

    var id: Int { rawValue }

    var heightMeters: Double {
        switch self {
        case .small: return 120
        case .medium: return 190
        case .large: return 330
        }
    }

    var widthMeters: Double {
        switch self {
        case .small: return 60
        case .medium: return 170
        case .large: return 320
        }
    }
}

/// Where fireworks will go up and where they will be watched from, chosen before the show. Pure,
/// so it is unit-tested. Assumes level ground: neither hills nor buildings are considered.
struct ViewingPlan: Codable, Equatable {
    var siteLatitude: Double
    var siteLongitude: Double
    var spotLatitude: Double
    var spotLongitude: Double

    init(site: GeodeticCoordinate, spot: GeodeticCoordinate) {
        siteLatitude = site.latitude
        siteLongitude = site.longitude
        spotLatitude = spot.latitude
        spotLongitude = spot.longitude
    }

    var site: GeodeticCoordinate { GeodeticCoordinate(latitude: siteLatitude, longitude: siteLongitude) }
    var spot: GeodeticCoordinate { GeodeticCoordinate(latitude: spotLatitude, longitude: spotLongitude) }

    /// How a shell will look from the spot.
    struct Outlook: Equatable {
        /// Along the ground.
        var distanceMeters: Double
        var azimuthDegrees: Double
        var elevationDegrees: Double
        var soundDelaySeconds: Double
        /// The angle the open firework fills.
        var widthDegrees: Double

        /// Fists at arm's length, each about 10° wide.
        var fists: Double { widthDegrees / 10 }
    }

    func outlook(_ shell: PlannedShell) -> Outlook {
        let ground = Self.ground(from: spot, to: site)
        let slant = hypot(ground.distance, shell.heightMeters)
        return Outlook(
            distanceMeters: ground.distance, azimuthDegrees: ground.azimuth,
            elevationDegrees: atan2(shell.heightMeters, ground.distance) * 180 / .pi,
            soundDelaySeconds: slant / LiveMeasurements.soundSpeed,
            widthDegrees: 2 * atan(shell.widthMeters / 2 / slant) * 180 / .pi
        )
    }

    /// Within this of the user (m), the plan is taken to be about the show they are at.
    private static let nearestMeters = 100.0, farthestMeters = 15_000.0

    /// The launch site, if it can be the one seen from here.
    func site(seenFrom observer: GeodeticCoordinate) -> GeodeticCoordinate? {
        (Self.nearestMeters...Self.farthestMeters).contains(Self.ground(from: observer, to: site).distance) ? site : nil
    }

    /// Where to look for the first firework: a unit vector (east, north, up).
    func direction(from observer: GeodeticCoordinate) -> Vector3? {
        guard let site = site(seenFrom: observer) else { return nil }
        let ground = Self.ground(from: observer, to: site)
        let azimuth = ground.azimuth * .pi / 180
        return Vector3(
            sin(azimuth) * ground.distance, cos(azimuth) * ground.distance, PlannedShell.medium.heightMeters
        ).normalized()
    }

    private static func ground(
        from: GeodeticCoordinate, to: GeodeticCoordinate
    ) -> (distance: Double, azimuth: Double) {
        let offset = Geodesy.enuOffset(
            of: GeodeticCoordinate(latitude: to.latitude, longitude: to.longitude),
            from: GeodeticCoordinate(latitude: from.latitude, longitude: from.longitude)
        )
        let azimuth = atan2(offset.x, offset.y) * 180 / .pi
        return (hypot(offset.x, offset.y), azimuth < 0 ? azimuth + 360 : azimuth)
    }
}

/// Keeps the plan on this device until the user takes it back.
enum ViewingPlanStore {
    private static let key = "viewing.plan"

    static func load(from defaults: UserDefaults = .standard) -> ViewingPlan? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(ViewingPlan.self, from: $0) }
    }

    static func save(_ plan: ViewingPlan?, to defaults: UserDefaults = .standard) {
        guard let plan, let data = try? JSONEncoder().encode(plan) else { return defaults.removeObject(forKey: key) }
        defaults.set(data, forKey: key)
    }
}
