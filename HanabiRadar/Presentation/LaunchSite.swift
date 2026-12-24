import SwiftUI
import HanabiCore

/// Where several fireworks went up from, as far as one phone can tell: the middle of the place
/// above which they opened. Like `BurstSummary` it holds no coordinates.
struct LaunchSite: Codable, Equatable, Identifiable {
    /// 1-based, most-used first.
    var id: Int
    /// Along the ground from where the user stood.
    var distanceMeters: Double
    var azimuthDegrees: Double
    /// Radius that holds the site with about 95% probability.
    var radiusMeters: Double
    var burstCount: Int

    static func sites(in summary: SessionSummary, bursts: [BurstSummary], observer: GeodeticCoordinate) -> [LaunchSite] {
        summary.clusters.enumerated().map { index, cluster in
            let offset = Geodesy.enuOffset(of: cluster.center, from: observer)
            let azimuth = atan2(offset.x, offset.y) * 180 / .pi
            let members = Set(cluster.memberIDs)
            let radii = bursts.filter { members.contains("\($0.id)") }.compactMap(\.radius95Meters)
            return LaunchSite(
                id: index + 1,
                distanceMeters: (offset.x * offset.x + offset.y * offset.y).squareRoot(),
                azimuthDegrees: azimuth < 0 ? azimuth + 360 : azimuth,
                // The compass is off by the same amount for every burst, so many bursts that agree
                // don't make the site any surer than a single one of them.
                radiusMeters: max(cluster.confidenceRadiusMeters, radii.isEmpty ? 0 : Statistics.median(radii)),
                burstCount: cluster.eventCount
            )
        }
    }

    func coordinate(from observer: GeodeticCoordinate) -> GeodeticCoordinate {
        Geodesy.point(from: observer, azimuthDegrees: azimuthDegrees, distanceMeters: distanceMeters)
    }
}

extension Geodesy {
    /// The point this far along the ground in this direction.
    static func point(
        from origin: GeodeticCoordinate, azimuthDegrees: Double, distanceMeters: Double
    ) -> GeodeticCoordinate {
        let azimuth = azimuthDegrees * .pi / 180
        return coordinate(
            from: origin, enuOffset: Vector3(sin(azimuth) * distanceMeters, cos(azimuth) * distanceMeters, 0)
        )
    }
}

/// The sites of a session, for the result and for saved sessions.
struct LaunchSiteCard: View {
    let sites: [LaunchSite]
    let metric: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label {
                CardTitle("打ち上げ場所（推定）")
            } icon: {
                Image(systemName: "mappin.and.ellipse").foregroundStyle(Theme.ember)
            }
            ForEach(sites.prefix(3)) { site in
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: "\(length(site.distanceMeters)) · \(Formatting.azimuth(site.azimuthDegrees))")
                        .font(.system(.title2, design: .rounded).weight(.semibold))
                    Text("\(site.burstCount) 発がこの上空に集まっています（誤差 半径約 \(length(site.radiusMeters))）")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .cardStyle()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("launch-site")
    }

    private func length(_ meters: Double) -> String {
        Formatting.roughDistance(meters: meters, metric: metric)
    }
}
