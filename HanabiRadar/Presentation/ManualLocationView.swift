import SwiftUI
import MapKit
import HanabiCore

/// Lets the user set the observer location by hand when Core Location is denied (§21). The
/// map needs no location permission to pan, so this works precisely when GPS does not: the
/// user lines a fixed crosshair up with where they are standing and confirms. The chosen
/// point (with an optional altitude) is fed into the capture timeline as the observer fix so
/// the estimator can still produce absolute positions — with a manual-grade accuracy so the
/// error bars stay honest.
struct ManualLocationView: View {
    /// The place, and whether the user said how high it is.
    var onConfirm: (GeodeticCoordinate, _ altitudeIsKnown: Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var cameraPosition: MapCameraPosition
    @State private var centerCoordinate: CLLocationCoordinate2D
    @State private var altitudeText: String

    /// Reopens on the previously chosen point; the first time it starts at Tokyo Station.
    init(
        initialObserver: GeodeticCoordinate? = nil, altitudeIsKnown: Bool = false,
        onConfirm: @escaping (GeodeticCoordinate, _ altitudeIsKnown: Bool) -> Void
    ) {
        let start = initialObserver ?? GeodeticCoordinate(latitude: 35.681, longitude: 139.767)
        let initialCoordinate = CLLocationCoordinate2D(latitude: start.latitude, longitude: start.longitude)
        self.onConfirm = onConfirm
        _altitudeText = State(initialValue: altitudeIsKnown ? String(format: "%.0f", start.altitude) : "")
        let region = MKCoordinateRegion(
            center: initialCoordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
        )
        _cameraPosition = State(initialValue: .region(region))
        _centerCoordinate = State(initialValue: initialCoordinate)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Map(position: $cameraPosition)
                    .onMapCameraChange(frequency: .continuous) { context in
                        centerCoordinate = context.region.center
                    }
                    .ignoresSafeArea(edges: .bottom)
                Image(systemName: "plus.viewfinder")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(Theme.ember)
                    .shadow(color: .black, radius: 3)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .safeAreaInset(edge: .bottom) { controls }
            .navigationTitle("観測地点を選ぶ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
            }
            .accessibilityIdentifier("manual-location-view")
        }
    }

    /// Nobody has to know how high they stand. Only the height above the sea is lost without it.
    private var hasAltitude: Bool { !altitudeText.trimmingCharacters(in: .whitespaces).isEmpty }

    /// The typed altitude, or nil when it isn't a number; 0 stands in for an empty field.
    private var altitude: Double? {
        guard hasAltitude else { return 0 }
        let value = Double(altitudeText.trimmingCharacters(in: .whitespaces))
        return value.flatMap { $0.isFinite ? $0 : nil }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            Text("地図を動かして、立っている場所に十字を合わせてください。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Text(verbatim: String(format: "%.5f, %.5f", centerCoordinate.latitude, centerCoordinate.longitude))
                .font(.footnote.monospaced())
            HStack {
                Text("標高 (m)")
                TextField("任意", text: $altitudeText)
                    .keyboardType(.numbersAndPunctuation)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 90)
                    .accessibilityIdentifier("manual-altitude-field")
            }
            if altitude == nil {
                Text("標高は数字で入力してください。")
                    .font(.footnote)
                    .foregroundStyle(Theme.rose)
            }
            Button("この位置を使う") {
                guard let altitude else { return }
                onConfirm(GeodeticCoordinate(
                    latitude: centerCoordinate.latitude,
                    longitude: centerCoordinate.longitude,
                    altitude: altitude
                ), hasAltitude)
                dismiss()
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(altitude == nil)
            .accessibilityIdentifier("confirm-manual-location")
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial)
    }
}
