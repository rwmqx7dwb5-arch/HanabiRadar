import SwiftUI
import MapKit
import HanabiCore

/// The kind of point plotted on the result map (§16.3).
enum BurstMapPointKind: String, Sendable, Equatable {
    case observer     // 観測地点
    case burst        // 爆発地点（推定・空中）
    case subpoint     // 爆発地点の直下（推定）
    case knownSite    // ユーザーが選んだ打ち上げ場所
}

struct BurstMapPoint: Identifiable, Equatable {
    let id: String
    let kind: BurstMapPointKind
    let latitude: Double
    let longitude: Double

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

/// An estimated launch site: only ever an area, never a point.
struct BurstMapSite: Identifiable, Equatable {
    let id: Int
    let latitude: Double
    let longitude: Double
    let radiusMeters: Double

    var center: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

/// Pure, testable derivation of what the result map should show: the observer, the burst,
/// its subpoint, and the horizontal 95% circle. Keeping this out of the view means the
/// map's content is unit-tested rather than trusted to SwiftUI.
struct BurstMapModel: Equatable {
    private(set) var points: [BurstMapPoint]
    let circleCenterLatitude: Double
    let circleCenterLongitude: Double
    let circleRadiusMeters: Double
    /// True when the position is too uncertain to pin a point: only the circle is drawn (§14).
    var isAreaOnly = false
    private(set) var launchSites: [BurstMapSite] = []

    var observer: BurstMapPoint? { points.first { $0.kind == .observer } }
    var subpoint: BurstMapPoint? { points.first { $0.kind == .subpoint } }
    var knownSite: BurstMapPoint? { points.first { $0.kind == .knownSite } }

    var circleCenter: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: circleCenterLatitude, longitude: circleCenterLongitude)
    }

    static func build(
        observer: GeodeticCoordinate,
        estimate: BurstEstimate,
        uncertainty: UncertaintyResult
    ) -> BurstMapModel {
        BurstMapModel(
            points: [
                BurstMapPoint(id: "observer", kind: .observer, latitude: observer.latitude, longitude: observer.longitude),
                BurstMapPoint(id: "burst", kind: .burst, latitude: estimate.burst.latitude, longitude: estimate.burst.longitude),
                BurstMapPoint(id: "subpoint", kind: .subpoint, latitude: estimate.subpoint.latitude, longitude: estimate.subpoint.longitude)
            ],
            circleCenterLatitude: uncertainty.centerLatitude,
            circleCenterLongitude: uncertainty.centerLongitude,
            circleRadiusMeters: uncertainty.horizontalEllipse.semiMajorMeters,
            isAreaOnly: EstimateReporter.report(estimate: estimate, uncertainty: uncertainty)
                .horizontalPrecision == .areaOnly
        )
    }

    /// The map of a saved burst. History keeps no burst coordinates, but direction and distance
    /// from where the user stood give them back.
    static func build(observer: GeodeticCoordinate, summary: BurstSummary) -> BurstMapModel {
        let below = Geodesy.point(
            from: observer, azimuthDegrees: summary.azimuthDegrees, distanceMeters: summary.horizontalMeters
        )
        let radius = summary.radius95Meters ?? summary.horizontalMeters * fallbackRadiusFraction
        return BurstMapModel(
            points: [
                BurstMapPoint(id: "observer", kind: .observer, latitude: observer.latitude, longitude: observer.longitude),
                BurstMapPoint(id: "subpoint", kind: .subpoint, latitude: below.latitude, longitude: below.longitude)
            ],
            circleCenterLatitude: below.latitude,
            circleCenterLongitude: below.longitude,
            circleRadiusMeters: radius,
            isAreaOnly: summary.confidenceCategory == .low
                || radius > EstimateReporter.Thresholds().coarseMaxMeters
        )
    }

    /// Adds the session's launch sites, leaving out those too vague to say anything on a map.
    mutating func add(_ sites: [LaunchSite], observer: GeodeticCoordinate) {
        launchSites += sites.filter { $0.radiusMeters <= EstimateReporter.Thresholds().coarseMaxMeters }.map { site in
            let center = site.coordinate(from: observer)
            return BurstMapSite(
                id: site.id, latitude: center.latitude, longitude: center.longitude, radiusMeters: site.radiusMeters
            )
        }
    }

    /// Adds the launch site the user pointed out.
    mutating func add(knownSite: GeodeticCoordinate) {
        points.append(BurstMapPoint(
            id: "knownSite", kind: .knownSite, latitude: knownSite.latitude, longitude: knownSite.longitude
        ))
    }

    /// For sessions saved without a radius: what a typical compass error of 6 degrees amounts to.
    private static let fallbackRadiusFraction = 0.25

    /// A region that comfortably contains every point and the whole 95% circle (with padding
    /// and a sane minimum).
    var region: MKCoordinateRegion {
        var lats = points.map(\.latitude), lons = points.map(\.longitude)
        let circles = [(circleCenterLatitude, circleCenterLongitude, circleRadiusMeters)]
            + launchSites.map { ($0.latitude, $0.longitude, $0.radiusMeters) }
        for (latitude, longitude, radius) in circles {
            let circleLat = radius / 111_320
            let circleLon = circleLat / Swift.max(cos(latitude * .pi / 180), 0.01)
            lats += [latitude - circleLat, latitude + circleLat]
            lons += [longitude - circleLon, longitude + circleLon]
        }
        let minLat = lats.min() ?? 0, maxLat = lats.max() ?? 0
        let minLon = lons.min() ?? 0, maxLon = lons.max() ?? 0
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
        let span = MKCoordinateSpan(
            latitudeDelta: Swift.max((maxLat - minLat) * 1.6, 0.01),
            longitudeDelta: Swift.max((maxLon - minLon) * 1.6, 0.01)
        )
        return MKCoordinateRegion(center: center, span: span)
    }
}

/// The marks shared by the full map and the preview on the result screen. The burst and its
/// subpoint share a latitude/longitude, so only the subpoint gets a marker; two stacked pins
/// would hide each other.
struct BurstMapContent: MapContent {
    let model: BurstMapModel

    var body: some MapContent {
        MapCircle(center: model.circleCenter, radius: model.circleRadiusMeters)
            .foregroundStyle(Color.orange.opacity(0.22))
            .stroke(Color.orange, lineWidth: 2)
        ForEach(model.launchSites) { site in
            MapCircle(center: site.center, radius: site.radiusMeters)
                .foregroundStyle(Color.clear)
                .stroke(Color.white, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
        }
        if let observer = model.observer {
            MapPolyline(coordinates: [observer.coordinate, model.circleCenter])
                .stroke(Color.white.opacity(0.8), lineWidth: 2)
            Marker("観測地点", systemImage: "figure.stand", coordinate: observer.coordinate)
                .tint(Color.blue)
        }
        if let subpoint = model.subpoint, !model.isAreaOnly {
            Marker("直下（推定）", systemImage: "sparkles", coordinate: subpoint.coordinate)
                .tint(Color.orange)
        }
        if let site = model.knownSite {
            Marker("打ち上げ場所", systemImage: "flag.fill", coordinate: site.coordinate)
                .tint(Color.green)
        }
    }
}

/// Full-screen map over `BurstMapModel`. The 95% circle conveys the honest horizontal
/// uncertainty rather than a sharp point (§4, §14).
struct BurstMapView: View {
    let model: BurstMapModel

    @State private var camera: MapCameraPosition
    @State private var satellite = false

    init(model: BurstMapModel) {
        self.model = model
        _camera = State(initialValue: .region(model.region))
    }

    var body: some View {
        Map(position: $camera) {
            BurstMapContent(model: model)
        }
        .mapStyle(satellite ? MapStyle.hybrid : MapStyle.standard)
        .mapControls {
            MapCompass()
            MapScaleView()
        }
        .accessibilityIdentifier("map-view")
        .safeAreaInset(edge: .bottom) { legend }
        .navigationTitle("地図")
        .navigationBarTitleDisplayMode(.inline)
        .focusedScreen()
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    satellite.toggle()
                } label: {
                    Label("航空写真", systemImage: satellite ? "globe.asia.australia.fill" : "globe.asia.australia")
                }
                .accessibilityValue(satellite ? Text("オン") : Text("オフ"))
                Button {
                    withAnimation { camera = .region(model.region) }
                } label: {
                    Label("全体を表示", systemImage: "arrow.up.left.and.down.right.magnifyingglass")
                }
            }
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label {
                Text("オレンジの円の中に、95%の確率で爆発地点の直下があります。")
            } icon: {
                Image(systemName: "circle.fill").foregroundStyle(.orange)
            }
            if !model.launchSites.isEmpty {
                Label {
                    Text("白い破線の円は、打ち上げ場所の推定範囲です。")
                } icon: {
                    Image(systemName: "circle.dashed").foregroundStyle(.white)
                }
            }
            if model.isAreaOnly {
                Text("誤差が大きいため、地点ではなく範囲だけを表示しています。")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.footnote)
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial)
    }
}

#Preview {
    let sample = DemoEstimate.sample()
    NavigationStack {
        BurstMapView(model: BurstMapModel.build(
            observer: sample.observer, estimate: sample.estimate, uncertainty: sample.uncertainty
        ))
    }
}
