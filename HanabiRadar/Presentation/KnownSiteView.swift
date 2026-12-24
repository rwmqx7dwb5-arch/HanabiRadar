import SwiftUI
import MapKit
import HanabiCore

/// Lets the user point out where the fireworks really went up from. The comparison with the
/// measurement follows along while the map moves.
struct KnownSiteView: View {
    let observer: GeodeticCoordinate
    /// As measured, without any earlier correction.
    let bursts: [BurstSummary]
    let sites: [LaunchSite]
    let metric: Bool
    let onConfirm: (GeodeticCoordinate) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var camera: MapCameraPosition
    @State private var center: CLLocationCoordinate2D
    @State private var satellite = false
    /// Where the measurement puts it: one place for each launch site it found.
    private let measured: [GeodeticCoordinate]

    init(
        observer: GeodeticCoordinate, bursts: [BurstSummary], sites: [LaunchSite], chosen: GeodeticCoordinate?,
        metric: Bool, onConfirm: @escaping (GeodeticCoordinate) -> Void
    ) {
        self.observer = observer
        self.bursts = bursts
        self.sites = sites
        self.metric = metric
        self.onConfirm = onConfirm
        var places = sites.map { (azimuth: $0.azimuthDegrees, distance: $0.distanceMeters) }
        if places.isEmpty, let middle = SiteCheck.measuredPlace(towards: 0, bursts: bursts, sites: []) {
            places = [middle]
        }
        let measured = places.map {
            Geodesy.point(from: observer, azimuthDegrees: $0.azimuth, distanceMeters: $0.distance)
        }
        self.measured = measured
        let start = chosen ?? measured.first ?? observer
        let middle = CLLocationCoordinate2D(latitude: start.latitude, longitude: start.longitude)
        // Wide enough that the user's own place is in the picture, too.
        let reach = max((places.first?.distance ?? 0) * 2.6, 1200)
        _center = State(initialValue: middle)
        _camera = State(initialValue: .region(MKCoordinateRegion(
            center: middle, latitudinalMeters: reach, longitudinalMeters: reach
        )))
    }

    private var chosen: GeodeticCoordinate { GeodeticCoordinate(latitude: center.latitude, longitude: center.longitude) }

    var body: some View {
        NavigationStack {
            // Side by side with the controls instead of below them, so that the middle of the map
            // is the middle of what can be seen of it.
            VStack(spacing: 0) {
                map
                controls
            }
            .background(Theme.horizon)
            .navigationTitle("打ち上げ場所を選ぶ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        satellite.toggle()
                    } label: {
                        Label("航空写真", systemImage: satellite ? "globe.asia.australia.fill" : "globe.asia.australia")
                    }
                    .accessibilityValue(satellite ? Text("オン") : Text("オフ"))
                }
            }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled()       // dragging the map down must not close it
    }

    private var map: some View {
        Map(position: $camera) {
            Marker("観測地点", systemImage: "figure.stand", coordinate: coordinate(observer))
                .tint(Color.blue)
            ForEach(measured.indices, id: \.self) { index in
                MapPolyline(coordinates: [coordinate(observer), coordinate(measured[index])])
                    .stroke(Color.orange, style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
            }
            MapPolyline(coordinates: [coordinate(observer), center])
                .stroke(Color.white, lineWidth: 2)
        }
        .mapStyle(satellite ? MapStyle.hybrid : MapStyle.standard)
        .onMapCameraChange(frequency: .continuous) { context in center = context.region.center }
        .overlay {
            Image(systemName: "plus.viewfinder")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(Theme.ember)
                .shadow(color: .black, radius: 3)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .accessibilityIdentifier("known-site-map")
    }

    private var controls: some View {
        let check = SiteCheck(site: chosen, observer: observer, bursts: bursts, sites: sites)
        return VStack(spacing: 12) {
            Text("地図を動かして、花火が打ち上げられた場所に十字を合わせてください。オレンジの破線は、測った方向です。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let check {
                SiteCheckFigures(check: check, metric: metric)
                if check.isDoubtful {
                    warning("測定と大きく違います。場所が合っているか確かめてください。")
                }
            } else {
                warning("観測地点に近すぎるため、比べられません。")
            }
            Button("この場所に合わせる") {
                onConfirm(chosen)
                dismiss()
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(check == nil)
            .accessibilityIdentifier("confirm-known-site")
        }
        .padding()
    }

    private func warning(_ text: LocalizedStringKey) -> some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.rose)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func coordinate(_ place: GeodeticCoordinate) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
    }
}

#Preview {
    KnownSiteView(
        observer: DemoEstimate.observer, bursts: DemoEstimate.session.bursts.map(\.summary),
        sites: DemoEstimate.session.launchSites, chosen: nil, metric: true, onConfirm: { _ in }
    )
}
