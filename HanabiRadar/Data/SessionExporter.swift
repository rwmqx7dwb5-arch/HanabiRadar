import Foundation
import HanabiCore

/// Serializes saved sessions to CSV / JSON / GeoJSON (§18, premium export). Pure and
/// deterministic (fixed field order, UTC ISO-8601 dates, sorted JSON keys), so the output
/// is unit-tested. Reads only the record's stored properties, so it needs no ModelContext.
enum SessionExporter {

    // MARK: CSV

    private static let csvColumns = [
        "id", "startedAt", "endedAt", "latitude", "longitude",
        "burstCount", "usedBurstCount", "representativeDistanceMeters",
        "representativeAltitudeMeters", "launchClusterCount",
        "largestClusterRadiusMeters", "calculationVersion", "title"
    ]

    static func csv(_ records: [MeasurementSessionRecord]) -> String {
        var lines = [csvColumns.joined(separator: ",")]
        for record in records {
            let fields: [String] = [
                record.id.uuidString,
                iso(record.startedAt),
                iso(record.endedAt),
                String(format: "%.6f", record.latitude),
                String(format: "%.6f", record.longitude),
                String(record.burstCount),
                String(record.usedBurstCount),
                optNumber(record.representativeDistanceMeters),
                optNumber(record.representativeAltitudeMeters),
                String(record.launchClusterCount),
                optNumber(record.largestClusterRadiusMeters),
                record.calculationVersion,
                record.title ?? ""
            ]
            lines.append(fields.map(csvEscape).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: JSON / GeoJSON

    static func json(_ records: [MeasurementSessionRecord]) throws -> String {
        try encode(records.map(SessionDTO.init(record:)))
    }

    /// One point per session (where the user stood), followed by its bursts and launch sites.
    static func geoJSON(_ records: [MeasurementSessionRecord]) throws -> String {
        try encode(GeoFeatureCollection(features: records.flatMap(features)))
    }

    private static func features(of record: MeasurementSessionRecord) -> [GeoFeature] {
        let observer = GeodeticCoordinate(latitude: record.latitude, longitude: record.longitude)
        let sessionID = record.id.uuidString
        let session = GeoFeature(at: observer, .session(SessionDTO(record: record)))
        let bursts = record.bursts.map { burst in
            GeoFeature(
                at: Geodesy.point(
                    from: observer, azimuthDegrees: burst.azimuthDegrees, distanceMeters: burst.horizontalMeters
                ),
                .burst(burst, sessionID: sessionID)
            )
        }
        let sites = record.launchSites.map { site in
            GeoFeature(at: site.coordinate(from: observer), .launchSite(site, sessionID: sessionID))
        }
        return [session] + bursts + sites
    }

    // MARK: - Helpers

    private static let isoFormatter = ISO8601DateFormatter()

    private static func iso(_ date: Date) -> String { isoFormatter.string(from: date) }

    private static func optNumber(_ value: Double?) -> String {
        value.map { String(format: "%.2f", $0) } ?? ""
    }

    private static func csvEscape(_ field: String) -> String {
        guard field.contains(",") || field.contains("\"") || field.contains("\n") || field.contains("\r") else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func encode<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(value)
        return String(bytes: data, encoding: .utf8) ?? ""
    }
}

/// A flat, Codable projection of a session record for JSON/GeoJSON export.
private struct SessionDTO: Encodable {
    let id: String
    let startedAt: String
    let endedAt: String
    let latitude: Double
    let longitude: Double
    let burstCount: Int
    let usedBurstCount: Int
    let representativeDistanceMeters: Double?
    let representativeAltitudeMeters: Double?
    let launchClusterCount: Int
    let largestClusterRadiusMeters: Double?
    let calculationVersion: String
    /// Every firework of the session; empty for sessions saved before they were kept.
    let bursts: [BurstSummary]
    /// The name the user gave the session.
    let title: String?
    let launchSites: [LaunchSite]

    init(record: MeasurementSessionRecord) {
        let iso = ISO8601DateFormatter()
        self.id = record.id.uuidString
        self.startedAt = iso.string(from: record.startedAt)
        self.endedAt = iso.string(from: record.endedAt)
        self.latitude = record.latitude
        self.longitude = record.longitude
        self.burstCount = record.burstCount
        self.usedBurstCount = record.usedBurstCount
        self.representativeDistanceMeters = record.representativeDistanceMeters
        self.representativeAltitudeMeters = record.representativeAltitudeMeters
        self.launchClusterCount = record.launchClusterCount
        self.largestClusterRadiusMeters = record.largestClusterRadiusMeters
        self.calculationVersion = record.calculationVersion
        self.bursts = record.bursts
        self.title = record.title
        self.launchSites = record.launchSites
    }
}

private struct GeoFeatureCollection: Encodable {
    let type = "FeatureCollection"
    let features: [GeoFeature]
}

private struct GeoFeature: Encodable {
    let type = "Feature"
    let geometry: GeoPoint
    let properties: GeoProperties

    init(at place: GeodeticCoordinate, _ properties: GeoProperties) {
        geometry = GeoPoint(coordinates: [place.longitude, place.latitude])   // GeoJSON = [lon, lat]
        self.properties = properties
    }
}

/// The figures of what a point stands for, with `kind` to tell the points apart.
private enum GeoProperties: Encodable {
    case session(SessionDTO)
    case burst(BurstSummary, sessionID: String)
    case launchSite(LaunchSite, sessionID: String)

    private enum CodingKeys: String, CodingKey { case kind, sessionID }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .session(let session):
            try session.encode(to: encoder)
            try container.encode("session", forKey: .kind)
        case .burst(let burst, let sessionID):
            try burst.encode(to: encoder)
            try container.encode("burst", forKey: .kind)
            try container.encode(sessionID, forKey: .sessionID)
        case .launchSite(let site, let sessionID):
            try site.encode(to: encoder)
            try container.encode("launchSite", forKey: .kind)
            try container.encode(sessionID, forKey: .sessionID)
        }
    }
}

private struct GeoPoint: Encodable {
    let type = "Point"
    let coordinates: [Double]
}
