import SwiftUI
import HanabiCore

/// The measurement held against the real launch site, which the user pointed out on the map. The
/// compass is the weakest sensor, and off by the same angle for every burst of a session, so one
/// known direction puts them all right. The distance is only compared, never changed: it comes
/// from the sound and shows how well the measurement did. Pure, so it is unit-tested.
struct SiteCheck: Equatable {
    let site: GeodeticCoordinate
    /// Along the ground from where the user stood, on the map and as measured.
    let mapDistanceMeters: Double
    let measuredDistanceMeters: Double
    /// How far everything has to be turned clockwise to point at the site; -180...180.
    let turnDegrees: Double

    /// Nearer than this, the direction depends too much on where exactly the user stood.
    static let shortestMeters = 100.0
    /// Fireworks open anywhere above a launch area about this large (one sigma).
    private static let siteSigmaMeters = 75.0
    /// How well the position of the user is known (one sigma).
    private static let observerSigmaMeters = 10.0
    /// From one sigma to the radius that holds a point on a plane with 95% probability.
    private static let radius95 = 5.991.squareRoot()

    /// `bursts` and `sites` as they were measured. Nil when there is nothing to compare, or when the
    /// place is too near.
    init?(site: GeodeticCoordinate, observer: GeodeticCoordinate, bursts: [BurstSummary], sites: [LaunchSite]) {
        let offset = Geodesy.enuOffset(
            of: GeodeticCoordinate(latitude: site.latitude, longitude: site.longitude, altitude: observer.altitude),
            from: observer
        )
        let distance = hypot(offset.x, offset.y)
        guard distance >= Self.shortestMeters else { return nil }
        let azimuth = atan2(offset.x, offset.y) * 180 / .pi
        guard let measured = Self.measuredPlace(towards: azimuth, bursts: bursts, sites: sites) else { return nil }
        self.site = site
        mapDistanceMeters = distance
        measuredDistanceMeters = measured.distance
        turnDegrees = (azimuth - measured.azimuth).remainder(dividingBy: 360)
    }

    /// Of several launch sites the one that lies most nearly in this direction, else the middle of
    /// all bursts.
    static func measuredPlace(
        towards azimuth: Double, bursts: [BurstSummary], sites: [LaunchSite]
    ) -> (azimuth: Double, distance: Double)? {
        func turn(_ site: LaunchSite) -> Double {
            abs((site.azimuthDegrees - azimuth).remainder(dividingBy: 360))
        }
        if let nearest = sites.min(by: { turn($0) < turn($1) }) {
            return (nearest.azimuthDegrees, nearest.distanceMeters)
        }
        guard !bursts.isEmpty else { return nil }
        let places = bursts.map { burst -> (east: Double, north: Double) in
            let angle = burst.azimuthDegrees * .pi / 180
            return (sin(angle) * burst.horizontalMeters, cos(angle) * burst.horizontalMeters)
        }
        let east = Statistics.median(places.map(\.east)), north = Statistics.median(places.map(\.north))
        return (atan2(east, north) * 180 / .pi, hypot(east, north))
    }

    /// Positive when the measurement came out too far.
    var differenceMeters: Double { measuredDistanceMeters - mapDistanceMeters }
    var differencePercent: Double { abs(differenceMeters) / mapDistanceMeters * 100 }

    /// So far apart that the chosen place is more likely wrong than the measurement.
    var isDoubtful: Bool { abs(turnDegrees) > 45 || differencePercent > 40 }

    // MARK: - Putting the direction right

    func corrected(_ burst: BurstSummary) -> BurstSummary {
        var copy = burst
        copy.azimuthDegrees = turned(burst.azimuthDegrees)
        copy.radius95Meters = burst.radius95Meters.map {
            min($0, radius(
                at: burst.horizontalMeters, distanceError: (burst.distanceHigh95 - burst.distanceLow95) / 2
            ))
        }
        return copy
    }

    func corrected(_ site: LaunchSite, bursts: [BurstSummary]) -> LaunchSite {
        var copy = site
        copy.azimuthDegrees = turned(site.azimuthDegrees)
        let errors = bursts.map { ($0.distanceHigh95 - $0.distanceLow95) / 2 }
        copy.radiusMeters = min(site.radiusMeters, radius(
            at: site.distanceMeters, distanceError: errors.isEmpty ? site.radiusMeters : Statistics.median(errors)
        ))
        return copy
    }

    private func turned(_ azimuth: Double) -> Double {
        let turned = (azimuth + turnDegrees).truncatingRemainder(dividingBy: 360)
        return turned < 0 ? turned + 360 : turned
    }

    /// What is left of the error once the compass no longer matters: the site is an area, and the
    /// further beyond it a burst is, the more that shifts it.
    private func radius(at distance: Double, distanceError: Double) -> Double {
        let sideways = Self.siteSigmaMeters * distance / mapDistanceMeters
        let across = Self.radius95 * hypot(sideways, Self.observerSigmaMeters)
        return max(across, distanceError)
    }
}

/// Offers the check, or shows how it came out.
struct SiteCheckCard: View {
    let check: SiteCheck?
    let metric: Bool
    let onChoose: () -> Void
    let onUndo: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                CardTitle("地図で答え合わせ")
            } icon: {
                Image(systemName: "scope").foregroundStyle(Theme.ember)
            }
            if let check {
                SiteCheckFigures(check: check, metric: metric)
                note("方位は、選んだ場所に合わせて直してあります。距離は音から測ったままです。")
                HStack(spacing: 12) {
                    Button("元に戻す", action: onUndo)
                        .accessibilityIdentifier("undo-site-check")
                    Button("選び直す", action: onChoose)
                        .accessibilityIdentifier("check-site")
                }
                .buttonStyle(SecondaryButtonStyle())
            } else {
                note("打ち上げ場所を知っていれば、測った距離がどれだけ合っていたかを確かめ、コンパスのずれを直せます。")
                Button("打ち上げ場所を選ぶ", action: onChoose)
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("check-site")
            }
        }
        .cardStyle()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("site-check")
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The comparison itself, in the card and while the place is being chosen.
struct SiteCheckFigures: View {
    let check: SiteCheck
    let metric: Bool

    var body: some View {
        VStack(spacing: 8) {
            ValueRow("地図での距離", length(check.mapDistanceMeters))
            ValueRow("測った距離（真下まで）", length(check.measuredDistanceMeters))
            ValueRow("距離の差", "\(length(abs(check.differenceMeters))) (\(Int(check.differencePercent.rounded()))%)")
            ValueRow("方位の補正", Formatting.turn(degrees: check.turnDegrees))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("site-check-figures")
    }

    private func length(_ meters: Double) -> String {
        Formatting.distance(meters: meters, metric: metric)
    }
}
