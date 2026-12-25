import SwiftUI
import MapKit
import CoreLocation
import HanabiCore

/// Builds the planner only once it is opened, so that it reads the kept plan and the location then.
struct ViewingPlanScreen: View {
    let metric: Bool
    let lastObserver: GeodeticCoordinate?

    var body: some View { ViewingPlanView(metric: metric, lastObserver: lastObserver) }
}

/// Before the show: choose where the fireworks go up and where to watch from, and see at once how
/// high, how large and how delayed they will be.
struct ViewingPlanView: View {
    /// What the crosshair in the middle of the map sets.
    enum Target: Hashable {
        case site, spot
    }

    let metric: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var target = Target.site
    @State private var camera: MapCameraPosition
    @State private var site: CLLocationCoordinate2D
    @State private var spot: CLLocationCoordinate2D
    /// The map's scale, kept when the crosshair jumps to the other place.
    @State private var span: MKCoordinateSpan
    /// Until the launch site has been chosen, the figures are only an example and nothing is kept.
    @State private var siteIsChosen: Bool
    @State private var shell = PlannedShell.medium
    @State private var query = ""
    @State private var searching = false
    @State private var foundNothing = false
    /// Where the map is on its way to since the crosshair changed over. Until it arrives, its middle
    /// is not a choice.
    @State private var heading: (place: CLLocationCoordinate2D, since: Date)?
    private let here: CLLocationCoordinate2D?
    private let firstSite: CLLocationCoordinate2D

    /// `lastObserver` is where the latest measurement took place, a likely place to begin.
    init(metric: Bool, lastObserver: GeodeticCoordinate?) {
        self.metric = metric
        let here = Self.currentLocation()
        self.here = here
        let kept = ViewingPlanStore.load()
        let tokyoStation = CLLocationCoordinate2D(latitude: 35.681, longitude: 139.767)
        let spot = kept.map { Self.coordinate($0.spot) } ?? here ?? lastObserver.map(Self.coordinate) ?? tokyoStation
        let site = kept.map { Self.coordinate($0.site) } ?? Self.coordinate(Geodesy.point(
            from: GeodeticCoordinate(latitude: spot.latitude, longitude: spot.longitude),
            azimuthDegrees: 0, distanceMeters: 1000
        ))
        firstSite = site
        // Wide enough that both places are in the picture whichever is in the middle.
        let span = MKCoordinateSpan(
            latitudeDelta: max(abs(site.latitude - spot.latitude) * 2.8, 0.02),
            longitudeDelta: max(abs(site.longitude - spot.longitude) * 2.8, 0.02)
        )
        _spot = State(initialValue: spot)
        _site = State(initialValue: site)
        _span = State(initialValue: span)
        _siteIsChosen = State(initialValue: kept != nil)
        _camera = State(initialValue: .region(MKCoordinateRegion(center: site, span: span)))
    }

    private var plan: ViewingPlan {
        ViewingPlan(
            site: GeodeticCoordinate(latitude: site.latitude, longitude: site.longitude),
            spot: GeodeticCoordinate(latitude: spot.latitude, longitude: spot.longitude)
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            map
            ScrollView { controls }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 400)
        }
        .background(Theme.horizon)
        .focusedScreen()
        .navigationTitle("下見")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            if siteIsChosen {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        siteIsChosen = false
                        ViewingPlanStore.save(nil)
                        dismiss()
                    } label: {
                        Label("下見を消す", systemImage: "trash")
                    }
                    .accessibilityIdentifier("delete-plan")
                }
            }
        }
        .onChange(of: plan) { _, plan in
            if siteIsChosen { ViewingPlanStore.save(plan) }
        }
        .alert("場所が見つかりませんでした", isPresented: $foundNothing) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("別の言葉で探すか、地図を動かして選んでください。")
        }
    }

    // MARK: - Map

    private var map: some View {
        Map(position: $camera) {
            // The other one is under the crosshair.
            if target == .site {
                Marker("見る場所", systemImage: "figure.stand", coordinate: spot).tint(Color.blue)
            } else {
                Marker("打ち上げ場所", systemImage: "sparkles", coordinate: site).tint(Color.orange)
            }
            MapPolyline(coordinates: [spot, site])
                .stroke(Color.white, lineWidth: 2)
        }
        .onMapCameraChange(frequency: .continuous) { context in moved(to: context.region) }
        .overlay {
            Image(systemName: "plus.viewfinder")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(target == .site ? Theme.ember : Theme.sky)
                .shadow(color: .black, radius: 3)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .overlay(alignment: .top) { searchBar }
        .accessibilityIdentifier("plan-map")
    }

    private func moved(to region: MKCoordinateRegion) {
        span = region.span
        if let heading {
            let isThere = abs(region.center.latitude - heading.place.latitude)
                + abs(region.center.longitude - heading.place.longitude) < 1e-5
            let isLate = Date().timeIntervalSince(heading.since) > 1
            if isThere || isLate { self.heading = nil }
            guard isLate, !isThere else { return }
        }
        switch target {
        case .site:
            site = region.center
            // The map settles by itself when it opens; that is not a choice.
            if abs(site.latitude - firstSite.latitude) + abs(site.longitude - firstSite.longitude) > 1e-4 {
                siteIsChosen = true
            }
        case .spot:
            spot = region.center
        }
    }

    private func look(at place: CLLocationCoordinate2D) {
        camera = .region(MKCoordinateRegion(center: place, span: span))
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                if searching {
                    ProgressView()
                } else {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                TextField("場所を探す", text: $query)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .onSubmit { Task { await search() } }
                    .accessibilityIdentifier("plan-search")
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(.black.opacity(0.7), in: Capsule())
            if let here, target == .spot {
                Button {
                    look(at: here)
                } label: {
                    Image(systemName: "location.fill")
                        .frame(width: 44, height: 44)
                        .background(.black.opacity(0.7), in: Circle())
                }
                .accessibilityLabel(Text("現在地"))
            }
        }
        .padding(12)
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !searching else { return }
        searching = true
        defer { searching = false }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.region = MKCoordinateRegion(center: target == .site ? site : spot, span: span)
        guard let found = try? await MKLocalSearch(request: request).start().mapItems.first else {
            foundNothing = true
            return
        }
        look(at: found.placemark.coordinate)
    }

    // MARK: - Figures

    private var controls: some View {
        let outlook = plan.outlook(shell)
        return VStack(spacing: 12) {
            Picker("十字で選ぶ場所", selection: $target) {
                Text("打ち上げ場所").tag(Target.site)
                Text("見る場所").tag(Target.spot)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("plan-target")
            .onChange(of: target) { _, target in
                let place = target == .site ? site : spot
                heading = (place, Date())
                look(at: place)
            }
            if !siteIsChosen {
                note("地図を動かして、花火が上がる場所に十字を合わせてください。")
            }
            OutlookSketch(outlook: outlook, shell: shell)
                .frame(height: 110)
            Picker("花火の大きさ", selection: $shell) {
                ForEach(PlannedShell.allCases) { shell in
                    Text("\(shell.rawValue)号玉").tag(shell)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("plan-shell")
            VStack(spacing: 8) {
                ValueRow("打ち上げ場所まで", Formatting.distance(meters: outlook.distanceMeters, metric: metric))
                ValueRow("見る方位", Formatting.azimuth(outlook.azimuthDegrees))
                ValueRow("見上げる角度", String(format: "%.0f°", outlook.elevationDegrees))
                ValueRow("音の遅れ", String(localized: "約 \(Formatting.seconds(outlook.soundDelaySeconds))"))
                ValueRow("見える大きさ", String(localized: "腕を伸ばしたこぶし約 \(String(format: "%.1f", outlook.fists)) 個分"))
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("plan-figures")
            if outlook.elevationDegrees < 6 {
                note("低い位置に見えます。建物や木に隠れないか、現地で確かめてください。")
            } else if outlook.elevationDegrees > 50 {
                note("ほぼ真上に見えます。立ち入りが制限される場所でないか、主催者の案内を確かめてください。")
            }
            note("一般的な花火の高さと大きさによる目安です。土地の高低差と建物は考えていません。測定をはじめると、花火が上がるまで打ち上げ場所の方向を画面に示します。")
        }
        .padding()
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Places

    /// Only where location is allowed already: planning at home is no reason to ask for it.
    private static func currentLocation() -> CLLocationCoordinate2D? {
        guard !AppLaunch.useMockSensors else { return nil }
        let manager = CLLocationManager()
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: return manager.location?.coordinate
        default: return nil
        }
    }

    private static func coordinate(_ place: GeodeticCoordinate) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
    }
}

/// The firework from the side, to scale: how far, how high and how large.
private struct OutlookSketch: View {
    let outlook: ViewingPlan.Outlook
    let shell: PlannedShell

    var body: some View {
        Canvas { context, size in
            let ground = Double(size.height) - 8
            let top = shell.heightMeters + shell.widthMeters / 2
            let across = max(outlook.distanceMeters + shell.widthMeters / 2, 1)
            let scale = min((Double(size.width) - 40) / across, (ground - 4) / top)
            // In the middle when the height decides the scale.
            let left = (Double(size.width) - across * scale) / 2
            let user = CGPoint(x: left, y: ground)
            let below = CGPoint(x: left + outlook.distanceMeters * scale, y: ground)
            let burst = CGPoint(x: Double(below.x), y: ground - shell.heightMeters * scale)

            stroke([CGPoint(x: 0, y: ground), CGPoint(x: Double(size.width), y: ground)], .white.opacity(0.3), in: context)
            stroke([below, burst], .white.opacity(0.4), dash: [4, 4], in: context)
            stroke([user, burst], Theme.ember.opacity(0.8), in: context)
            FireworkShell(center: burst, reach: max(shell.widthMeters / 2 * scale, 5), rays: 40, color: Theme.ember)
                .draw(progress: 0.5, in: context)
            context.draw(
                Text(Image(systemName: "figure.stand")).font(.system(size: 20)).foregroundStyle(Theme.sky),
                at: user, anchor: .bottom
            )
        }
        .accessibilityHidden(true)      // the figures below say it in words
    }

    private func stroke(_ points: [CGPoint], _ color: Color, dash: [CGFloat] = [], in context: GraphicsContext) {
        var path = Path()
        path.addLines(points)
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: dash))
    }
}

#Preview {
    NavigationStack {
        ViewingPlanView(metric: true, lastObserver: nil)
    }
    .preferredColorScheme(.dark)
}
