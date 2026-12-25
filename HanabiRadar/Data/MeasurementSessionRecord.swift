import Foundation
import SwiftData
import HanabiCore

/// A persisted summary of one measurement session — enough for the history screen
/// (§16.4) without storing the full per-burst graph. The estimation-core version is kept
/// so a record can be reconciled when the algorithms change (§17 `calculationVersion`).
@Model
final class MeasurementSessionRecord {
    var id: UUID
    var startedAt: Date
    var endedAt: Date
    /// Observer location summary (a single representative fix for the session).
    var latitude: Double
    var longitude: Double
    var deviceModel: String
    var appVersion: String
    var calculationVersion: String
    var burstCount: Int
    var usedBurstCount: Int
    /// Robust representative distance / altitude across the session's used bursts.
    var representativeDistanceMeters: Double?
    var representativeAltitudeMeters: Double?
    var launchClusterCount: Int
    /// 95% radius of the most-populous launch-area cluster, if any.
    var largestClusterRadiusMeters: Double?
    /// The session's bursts as JSON. Optional so records saved before it existed still load
    /// (SwiftData adds the column by itself).
    var burstsData: Data?
    /// The name the user gave the session, e.g. the festival. Optional for the same reason.
    var title: String?
    /// The estimated launch sites as JSON. Optional for the same reason.
    var launchSitesData: Data?
    /// Where the fireworks really went up from, as pointed out by the user. What was measured
    /// stays untouched, so this can be taken back.
    var knownSiteLatitude: Double?
    var knownSiteLongitude: Double?
    /// Pictures of the bursts (`PictureAlbum`). In a file of its own, deleted along with the record.
    @Attribute(.externalStorage) var picturesData: Data?

    // swiftlint:disable:next function_parameter_count
    init(
        id: UUID = UUID(),
        startedAt: Date,
        endedAt: Date,
        latitude: Double,
        longitude: Double,
        deviceModel: String,
        appVersion: String,
        calculationVersion: String,
        burstCount: Int,
        usedBurstCount: Int,
        representativeDistanceMeters: Double?,
        representativeAltitudeMeters: Double?,
        launchClusterCount: Int,
        largestClusterRadiusMeters: Double?,
        burstsData: Data? = nil,
        title: String? = nil,
        launchSitesData: Data? = nil
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.latitude = latitude
        self.longitude = longitude
        self.deviceModel = deviceModel
        self.appVersion = appVersion
        self.calculationVersion = calculationVersion
        self.burstCount = burstCount
        self.usedBurstCount = usedBurstCount
        self.representativeDistanceMeters = representativeDistanceMeters
        self.representativeAltitudeMeters = representativeAltitudeMeters
        self.launchClusterCount = launchClusterCount
        self.largestClusterRadiusMeters = largestClusterRadiusMeters
        self.burstsData = burstsData
        self.title = title
        self.launchSitesData = launchSitesData
    }
}

extension MeasurementSessionRecord {

    /// The individual bursts, their direction put right if the launch site is known. Empty for
    /// records saved by versions that didn't keep them.
    var bursts: [BurstSummary] {
        let measured = measuredBursts
        guard let check = siteCheck(of: measured) else { return measured }
        return measured.map { check.corrected($0) }
    }

    /// Where the fireworks went up from, put right in the same way.
    var launchSites: [LaunchSite] {
        let sites = measuredLaunchSites
        guard !sites.isEmpty, knownSite != nil else { return sites }
        let bursts = measuredBursts
        guard let check = siteCheck(of: bursts) else { return sites }
        return sites.map { check.corrected($0, bursts: bursts) }
    }

    /// By the number of the burst. Reads a large file, so not for lists.
    var pictures: [Int: FireworkPicture] { PictureAlbum.decode(picturesData) }

    var knownSite: GeodeticCoordinate? {
        get {
            guard let knownSiteLatitude, let knownSiteLongitude else { return nil }
            return GeodeticCoordinate(latitude: knownSiteLatitude, longitude: knownSiteLongitude)
        }
        set {
            knownSiteLatitude = newValue?.latitude
            knownSiteLongitude = newValue?.longitude
        }
    }

    var observer: GeodeticCoordinate { GeodeticCoordinate(latitude: latitude, longitude: longitude) }

    /// The measurement against the known launch site, or nil when none was chosen.
    var siteCheck: SiteCheck? { siteCheck(of: measuredBursts) }

    private func siteCheck(of bursts: [BurstSummary]) -> SiteCheck? {
        knownSite.flatMap {
            SiteCheck(site: $0, observer: observer, bursts: bursts, sites: measuredLaunchSites)
        }
    }

    /// The bursts exactly as they were measured.
    var measuredBursts: [BurstSummary] {
        guard let burstsData else { return [] }
        return (try? JSONDecoder().decode([BurstSummary].self, from: burstsData)) ?? []
    }

    /// The launch sites exactly as they were measured; empty for records saved by versions that didn't
    /// keep them.
    var measuredLaunchSites: [LaunchSite] {
        guard let launchSitesData else { return [] }
        return (try? JSONDecoder().decode([LaunchSite].self, from: launchSitesData)) ?? []
    }

    /// Sets the name; blank input removes it.
    func rename(to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        title = trimmed.isEmpty ? nil : trimmed
    }

    /// Builds a persistable summary from an aggregated session and its metadata. Keeps
    /// persistence decoupled from the pure core (`SessionSummary` stays framework-free).
    /// `hasAltitude` is false when the user's height above the sea is unknown, and so the burst's.
    static func from(
        summary: SessionSummary,
        observer: GeodeticCoordinate,
        startedAt: Date,
        endedAt: Date,
        deviceModel: String,
        appVersion: String,
        bursts: [BurstSummary] = [],
        launchSites: [LaunchSite] = [],
        hasAltitude: Bool = true
    ) -> MeasurementSessionRecord {
        MeasurementSessionRecord(
            startedAt: startedAt,
            endedAt: endedAt,
            latitude: observer.latitude,
            longitude: observer.longitude,
            deviceModel: deviceModel,
            appVersion: appVersion,
            calculationVersion: CoreInfo.calculationVersion,
            burstCount: summary.burstCount,
            usedBurstCount: summary.usedBurstCount,
            representativeDistanceMeters: summary.representativeDistance,
            representativeAltitudeMeters: hasAltitude ? summary.representativeAltitude : nil,
            launchClusterCount: summary.clusters.count,
            largestClusterRadiusMeters: launchSites.first?.radiusMeters ?? summary.clusters.first?.confidenceRadiusMeters,
            burstsData: bursts.isEmpty ? nil : try? JSONEncoder().encode(bursts),
            launchSitesData: launchSites.isEmpty ? nil : try? JSONEncoder().encode(launchSites)
        )
    }
}
